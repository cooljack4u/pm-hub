import { beforeEach, describe, expect, it, vi } from "vitest";
import { NextRequest } from "next/server";
import { getRedirectUrl } from "next/experimental/testing/server";

// getClaims() can THROW (crafted JWT, or a malformed-but-valid-JSON JWKS from
// upstream). The proxy treats that as anonymous and never 500s. It clears the
// auth cookies ONLY when the token's own header is at fault (undecodable, or alg
// not RS256/ES256/HS256); a well-formed token plus a throw keeps its cookies.
const getClaims = vi.fn();

vi.mock("@/lib/supabase/proxy", async (orig) => {
  const actual = await orig<typeof import("@/lib/supabase/proxy")>();
  return {
    ...actual,
    createProxySession: (request: NextRequest) => {
      const real = actual.createProxySession(request);
      return {
        supabase: { auth: { getClaims } } as unknown as typeof real.supabase,
        response: real.response,
      };
    },
  };
});

import { proxy } from "@/proxy";

const ORIGIN = "http://localhost:3000";
const NAME = "sb-localhost-auth-token";

const b64 = (v: unknown) =>
  Buffer.from(typeof v === "string" ? v : JSON.stringify(v)).toString("base64url");

function jwt(alg: string): string {
  return `${b64({ alg, typ: "JWT", kid: "k1" })}.${b64({ sub: "u1", exp: 9999999999 })}.sig`;
}

function cookieFor(alg: string, name = NAME): string {
  return `${name}=base64-${b64({ access_token: jwt(alg), refresh_token: "r" })}`;
}

function req(path: string, cookie: string): NextRequest {
  return new NextRequest(`${ORIGIN}${path}`, { headers: { cookie } });
}

function cleared(res: Response, name: string): boolean {
  return res.headers
    .getSetCookie()
    .some((c) => c.startsWith(`${name}=;`) && /max-age=0/i.test(c));
}

beforeEach(() => {
  getClaims.mockReset();
  getClaims.mockRejectedValue(new TypeError("Invalid alg claim"));
});

describe("proxy with a throwing getClaims and an undecodable cookie", () => {
  it("redirects protected paths to sign-in and clears chunked auth cookies", async () => {
    const res = await proxy(
      req("/w/acme", `${NAME}.0=a; ${NAME}.1=b; other=keep`),
    );
    expect(getRedirectUrl(res)).toContain("/sign-in?next=%2Fw%2Facme");
    expect(cleared(res, `${NAME}.0`)).toBe(true);
    expect(cleared(res, `${NAME}.1`)).toBe(true);
    expect(cleared(res, "other")).toBe(false);
    expect(res.headers.get("cache-control") ?? "").toContain("no-store");
  });

  it("lets /sign-in render (no 500) and clears the cookie", async () => {
    const res = await proxy(req("/sign-in", `${NAME}=x`));
    expect(getRedirectUrl(res)).toBeNull();
    expect(res.headers.get("x-middleware-next")).toBe("1");
    expect(cleared(res, NAME)).toBe(true);
    expect(res.headers.get("cache-control") ?? "").toContain("no-store");
  });

  it("continues on /api without redirecting and clears the cookie", async () => {
    const res = await proxy(req("/api/x", `${NAME}=x`));
    expect(getRedirectUrl(res)).toBeNull();
    expect(res.headers.get("x-middleware-next")).toBe("1");
    expect(cleared(res, NAME)).toBe(true);
  });
});

describe("proxy with a throwing getClaims: token header at fault", () => {
  it("clears a crafted alg:none cookie and redirects protected paths", async () => {
    const res = await proxy(req("/w/acme", cookieFor("none")));
    expect(res.status).toBe(307);
    expect(cleared(res, NAME)).toBe(true);
  });

  it.each(["none", "HS512", "PS256", "EdDSA", ""])(
    "clears the cookie for alg %j without a 500",
    async (alg) => {
      const res = await proxy(req("/sign-in", cookieFor(alg)));
      expect(res.status).toBeLessThan(400);
      expect(cleared(res, NAME)).toBe(true);
    },
  );

  it("clears when the session JSON has no access_token", async () => {
    const res = await proxy(
      req("/sign-in", `${NAME}=base64-${b64({ refresh_token: "r" })}`),
    );
    expect(cleared(res, NAME)).toBe(true);
  });

  it("reassembles chunked cookies before decoding", async () => {
    const value = `base64-${b64({ access_token: jwt("none"), refresh_token: "r" })}`;
    const mid = Math.floor(value.length / 2);
    const res = await proxy(
      req("/sign-in", `${NAME}.0=${value.slice(0, mid)}; ${NAME}.1=${value.slice(mid)}`),
    );
    expect(cleared(res, `${NAME}.0`)).toBe(true);
    expect(cleared(res, `${NAME}.1`)).toBe(true);
  });
});

describe("proxy with a throwing getClaims: token is well-formed (bad JWKS)", () => {
  it.each(["ES256", "RS256", "HS256"])(
    "%s: protected path redirects to sign-in and KEEPS cookies",
    async (alg) => {
      const res = await proxy(req("/w/acme", cookieFor(alg)));
      expect(res.status).toBe(307);
      expect(getRedirectUrl(res)).toContain("/sign-in?next=%2Fw%2Facme");
      expect(res.headers.getSetCookie().some((c) => c.startsWith(`${NAME}=`))).toBe(false);
    },
  );

  it("public path continues (no 500) and keeps cookies", async () => {
    const res = await proxy(req("/sign-in", cookieFor("ES256")));
    expect(getRedirectUrl(res)).toBeNull();
    expect(res.headers.get("x-middleware-next")).toBe("1");
    expect(res.headers.getSetCookie().some((c) => c.startsWith(`${NAME}=`))).toBe(false);
  });

  it.each(["/api/x", "/mcp/x"])(
    "%s passes through to the JSON 401 handler and keeps cookies",
    async (path) => {
      const res = await proxy(req(path, cookieFor("ES256")));
      expect(getRedirectUrl(res)).toBeNull();
      expect(res.headers.get("x-middleware-next")).toBe("1");
      expect(res.headers.getSetCookie().some((c) => c.startsWith(`${NAME}=`))).toBe(false);
    },
  );

  it("an empty unchunked cookie falls through to valid chunks and keeps them", async () => {
    const value = `base64-${b64({ access_token: jwt("ES256"), refresh_token: "r" })}`;
    const mid = Math.floor(value.length / 2);
    const res = await proxy(
      req("/w/acme", `${NAME}=; ${NAME}.0=${value.slice(0, mid)}; ${NAME}.1=${value.slice(mid)}`),
    );
    expect(res.status).toBe(307);
    expect(res.headers.getSetCookie().some((c) => c.startsWith(`${NAME}`))).toBe(false);
  });

  it("an empty chunk ends reassembly (later chunks are ignored)", async () => {
    const value = `base64-${b64({ access_token: jwt("ES256"), refresh_token: "r" })}`;
    const res = await proxy(
      req("/w/acme", `${NAME}.0=${value}; ${NAME}.1=; ${NAME}.2=zzz`),
    );
    expect(res.status).toBe(307);
    expect(res.headers.getSetCookie().some((c) => c.startsWith(`${NAME}`))).toBe(false);
  });
});
