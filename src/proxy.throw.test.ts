import { beforeEach, describe, expect, it, vi } from "vitest";
import { NextRequest } from "next/server";
import { getRedirectUrl } from "next/experimental/testing/server";

// A crafted JWT (real kid, alg "none"/"RS256") makes auth.getClaims() THROW a
// non-AuthError. The proxy must treat that as anonymous and clear the cookies.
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

describe("proxy with a throwing getClaims", () => {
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
