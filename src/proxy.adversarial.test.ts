import { describe, expect, it, vi, beforeEach } from "vitest";
import { NextRequest, type NextResponse } from "next/server";
import { getRedirectUrl } from "next/experimental/testing/server";
import { proxy } from "@/proxy";
import {
  authCookieName,
  createAuthStub,
  makeSession,
  makeAuthCookie,
  type AuthStub,
} from "@/test/auth-stub";

const ORIGIN = "http://localhost:3000";
const COOKIE = authCookieName();
let stub: AuthStub;

beforeEach(() => {
  stub = createAuthStub();
  vi.stubGlobal("fetch", stub.fetch);
});

function req(
  path: string,
  init: { cookie?: string; headers?: Record<string, string>; method?: string } = {},
): NextRequest {
  const headers: Record<string, string> = { ...init.headers };
  if (init.cookie) headers.cookie = init.cookie;
  return new NextRequest(`${ORIGIN}${path}`, { method: init.method, headers });
}

const setCookies = (res: NextResponse) => res.headers.getSetCookie();

/** Session whose cookie value is large enough that supabase-ssr splits it into chunks. */
function chunkedCookieHeader(session: ReturnType<typeof makeSession>): string {
  const big = {
    ...session,
    user: { ...session.user, user_metadata: { pad: "x".repeat(6000) } },
  };
  const { value } = makeAuthCookie(big);
  const size = 3000;
  const parts: string[] = [];
  for (let i = 0, n = 0; i < value.length; i += size, n++) {
    parts.push(`${COOKIE}.${n}=${value.slice(i, i + size)}`);
  }
  expect(parts.length).toBeGreaterThan(1);
  return parts.join("; ");
}

describe("redirect hardening at the proxy", () => {
  it.each([
    "/%2F%2Fevil.com",
    "/%5Cevil.com",
    "//evil.com/x",
    "/%09/evil.com",
    "/%0A/evil.com",
    "/%E2%81%84evil.com", // fraction slash
    "/%EF%BC%8Fevil.com", // fullwidth solidus
    "/w/../../evil.com",
  ])("anonymous %s redirects same-origin to sign-in", async (path) => {
    const res = await proxy(req(path));
    expect(res.status).toBe(307);
    const loc = new URL(getRedirectUrl(res)!);
    expect(loc.origin).toBe(ORIGIN);
    expect(loc.pathname).toBe("/sign-in");
    const next = loc.searchParams.get("next");
    if (next !== null) {
      expect(next.startsWith("/")).toBe(true);
      expect(next.startsWith("//")).toBe(false);
      expect(next).not.toMatch(/[\\\x00-\x1f]/);
    }
  });

  it("/sign-in?next=//evil.com is not redirected and makes no Supabase call", async () => {
    const res = await proxy(req("/sign-in?next=//evil.com"));
    expect(getRedirectUrl(res)).toBeNull();
    expect(res.status).toBeLessThan(300);
    expect(stub.calls).toHaveLength(0);
  });

  it("redirect from a protected path never nests another sign-in next", async () => {
    const res = await proxy(req("/sign-in/x"));
    const loc = new URL(getRedirectUrl(res)!);
    expect(loc.pathname).toBe("/sign-in");
    expect(loc.searchParams.get("next")).toBe("/sign-in/x");
  });
});

describe("request shapes", () => {
  it.each(["POST", "PUT", "DELETE", "PATCH"])(
    "anonymous %s to a protected path is redirected to sign-in",
    async (method) => {
      const res = await proxy(req("/w/acme/issues", { method }));
      expect(res.status).toBe(307);
      expect(new URL(getRedirectUrl(res)!).pathname).toBe("/sign-in");
      expect(stub.calls).toHaveLength(0);
    },
  );

  it("Server Action style POST with Next-Action header is redirected when anonymous", async () => {
    const res = await proxy(
      req("/w/acme", { method: "POST", headers: { "next-action": "abc" } }),
    );
    expect(res.status).toBe(307);
  });

  it("_next/data style path is treated as protected, not public", async () => {
    const res = await proxy(req("/w/acme.json"));
    expect(res.status).toBe(307);
  });

  it.each(["HEAD", "OPTIONS"])("%s on /api and /mcp is not redirected", async (method) => {
    for (const p of ["/api/v1/x", "/mcp"]) {
      const res = await proxy(req(p, { method }));
      expect(getRedirectUrl(res)).toBeNull();
      expect(res.headers.get("x-middleware-next")).toBe("1");
    }
  });
});

describe("Authorization schemes at the proxy", () => {
  it("Basic credentials with a valid-looking auth cookie still go through the cookie path (refresh happens)", async () => {
    const expired = makeSession({ userId: "user-a", expired: true });
    stub.allowRefresh(expired.refresh_token, "user-a");
    const { name, value } = makeAuthCookie(expired);
    const res = await proxy(
      req("/api/v1/x", {
        cookie: `${name}=${value}`,
        headers: { authorization: "Basic dTpw" },
      }),
    );
    expect(getRedirectUrl(res)).toBeNull();
    expect(stub.refreshCalls()).toHaveLength(1);
  });

  it("Bearer with a cookie never refreshes (header is authoritative)", async () => {
    const expired = makeSession({ userId: "user-a", expired: true });
    stub.allowRefresh(expired.refresh_token, "user-a");
    const { name, value } = makeAuthCookie(expired);
    const res = await proxy(
      req("/api/v1/x", {
        cookie: `${name}=${value}`,
        headers: { authorization: "Bearer abc" },
      }),
    );
    expect(stub.calls).toHaveLength(0);
    expect(setCookies(res)).toHaveLength(0);
  });

  it("empty bearer on /api with no cookie passes through without redirect", async () => {
    const res = await proxy(req("/api/x", { headers: { authorization: "Bearer " } }));
    expect(getRedirectUrl(res)).toBeNull();
    expect(stub.calls).toHaveLength(0);
  });

  it("Bearer on a protected (non-API) path does NOT bypass the sign-in redirect", async () => {
    const res = await proxy(
      req("/w/acme", { headers: { authorization: "Bearer abc" } }),
    );
    expect(res.status).toBe(307);
    expect(stub.calls).toHaveLength(0);
  });

  it("Bearer on a lookalike prefix (/apiary) does not bypass", async () => {
    const res = await proxy(
      req("/apiary", { headers: { authorization: "Bearer abc" } }),
    );
    expect(res.status).toBe(307);
  });
});

describe("chunked auth cookies", () => {
  it("revoked refresh clears every chunk and redirects", async () => {
    const expired = makeSession({ userId: "user-a", expired: true });
    stub.revokeRefresh(expired.refresh_token);
    const header = chunkedCookieHeader(expired);
    const chunkNames = header.split("; ").map((c) => c.split("=")[0]);

    const res = await proxy(req("/w/acme", { cookie: header }));

    expect(res.status).toBe(307);
    const cleared = setCookies(res).filter((c) => /Max-Age=0/i.test(c));
    for (const name of chunkNames) {
      expect(
        cleared.some((c) => c.startsWith(`${name}=`)),
        `chunk ${name} cleared`,
      ).toBe(true);
    }
    expect(res.headers.get("cache-control") ?? "").toContain("no-store");
  });

  it("anonymous request with only a chunked cookie that is revoked on a public page clears chunks, no redirect", async () => {
    const expired = makeSession({ userId: "user-a", expired: true });
    stub.revokeRefresh(expired.refresh_token);
    const header = chunkedCookieHeader(expired);
    const res = await proxy(req("/sign-in", { cookie: header }));
    expect(getRedirectUrl(res)).toBeNull();
    expect(setCookies(res).filter((c) => /Max-Age=0/i.test(c)).length).toBeGreaterThan(0);
  });
});
