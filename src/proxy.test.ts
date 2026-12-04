import { readdirSync } from "node:fs";
import path from "node:path";
import { describe, expect, it, vi, beforeEach } from "vitest";

import { NextRequest, type NextResponse } from "next/server";
import {
  getRedirectUrl,
  unstable_doesMiddlewareMatch,
} from "next/experimental/testing/server";
import { proxy, config } from "@/proxy";
import {
  authCookieName,
  makeAuthCookie,
  createAuthStub,
  makeCookieHeader,
  makeSession,
  readSessionFromSetCookie,
  type AuthStub,
} from "@/test/auth-stub";

// Lets a test make getClaims throw AFTER the real one ran (so a refresh already
// wrote cookies), as importKey/getAlgorithm do in auth-js.
const throwAfterClaims = vi.hoisted(() => ({ on: false }));
vi.mock("@/lib/supabase/proxy", async (importActual) => {
  const actual = await importActual<typeof import("@/lib/supabase/proxy")>();
  return {
    ...actual,
    createProxySession: (request: Parameters<typeof actual.createProxySession>[0]) => {
      const session = actual.createProxySession(request);
      if (throwAfterClaims.on) {
        const real = session.supabase.auth.getClaims.bind(session.supabase.auth);
        session.supabase.auth.getClaims = (async (...args: Parameters<typeof real>) => {
          await real(...args);
          throw new TypeError("importKey failed");
        }) as typeof real;
      }
      return session;
    },
  };
});

const ORIGIN = "http://localhost:3000";
const COOKIE = authCookieName();

let stub: AuthStub;

beforeEach(() => {
  throwAfterClaims.on = false;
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

function setCookies(res: NextResponse): string[] {
  return res.headers.getSetCookie();
}

function authSetCookie(res: NextResponse): string | undefined {
  return setCookies(res).find((c) => c.startsWith(`${COOKIE}=`));
}

function expiredWithValidRefresh(userId = "user-a") {
  const expired = makeSession({ userId, expired: true, tag: "old" });
  const fresh = stub.allowRefresh(expired.refresh_token, userId);
  return { expired, fresh, cookie: makeCookieHeader(expired) };
}

describe("proxy session refresh", () => {
  it("valid session passes without refresh", async () => {
    const session = makeSession({ userId: "user-a" });
    const res = await proxy(
      req("/w/acme", { cookie: makeCookieHeader(session) }),
    );

    expect(getRedirectUrl(res)).toBeNull();
    expect(res.headers.get("x-middleware-next")).toBe("1");
    expect(stub.refreshCalls()).toHaveLength(0);
    expect(setCookies(res)).toHaveLength(0);
  });

  it("refreshes an expired session and writes cookies", async () => {
    const { expired, fresh, cookie } = expiredWithValidRefresh();
    const res = await proxy(req("/w/acme", { cookie }));

    expect(getRedirectUrl(res)).toBeNull();
    expect(stub.refreshCalls()).toHaveLength(1);
    expect(stub.refreshCalls()[0].body).toMatchObject({
      refresh_token: expired.refresh_token,
    });

    const written = authSetCookie(res);
    expect(written).toBeDefined();
    expect(readSessionFromSetCookie(written!)?.access_token).toBe(
      fresh.access_token,
    );
    const cacheControl = res.headers.get("cache-control") ?? "";
    expect(cacheControl).toContain("private");
    expect(cacheControl).toContain("no-store");
  });

  it("forwards refreshed cookies to the request", async () => {
    const { fresh, cookie } = expiredWithValidRefresh();
    const res = await proxy(req("/w/acme", { cookie }));

    const forwarded = res.headers.get("x-middleware-request-cookie") ?? "";
    const value = forwarded
      .split(/;\s*/)
      .find((c) => c.startsWith(`${COOKIE}=`));
    expect(value).toBeDefined();
    const encoded = value!.slice(`${COOKIE}=base64-`.length);
    const session = JSON.parse(Buffer.from(encoded, "base64url").toString());
    expect(session.access_token).toBe(fresh.access_token);
    expect(session.user.id).toBe("user-a");
  });

  it("refreshes on public pages too", async () => {
    const { fresh, cookie } = expiredWithValidRefresh();
    const res = await proxy(req("/", { cookie }));

    expect(getRedirectUrl(res)).toBeNull();
    expect(stub.refreshCalls()).toHaveLength(1);
    expect(
      readSessionFromSetCookie(authSetCookie(res)!)?.access_token,
    ).toBe(fresh.access_token);
  });

  it("revoked refresh clears cookies and redirects", async () => {
    const expired = makeSession({ userId: "user-a", expired: true });
    stub.revokeRefresh(expired.refresh_token);
    const res = await proxy(
      req("/w/acme", { cookie: makeCookieHeader(expired) }),
    );

    expect(res.status).toBe(307);
    expect(getRedirectUrl(res)).toBe(
      `${ORIGIN}/sign-in?next=${encodeURIComponent("/w/acme")}`,
    );
    const cleared = authSetCookie(res);
    expect(cleared).toBeDefined();
    expect(cleared).toMatch(/Max-Age=0/i);
    const cacheControl = res.headers.get("cache-control") ?? "";
    expect(cacheControl).toContain("no-store");
  });
});

describe("proxy throw after refresh keeps rotated cookies", () => {
  it.each([
    ["/w/acme", true],
    ["/", false],
  ])("%s keeps the new refresh token", async (path, redirects) => {
    const { fresh, cookie } = expiredWithValidRefresh();
    throwAfterClaims.on = true;
    const res = await proxy(req(path, { cookie }));

    expect(stub.refreshCalls()).toHaveLength(1);
    expect(res.status === 307).toBe(redirects);
    if (redirects) {
      expect(getRedirectUrl(res)).toBe(
        `${ORIGIN}/sign-in?next=${encodeURIComponent(path)}`,
      );
    } else {
      expect(res.headers.get("x-middleware-next")).toBe("1");
      const forwarded = res.headers.get("x-middleware-request-cookie") ?? "";
      expect(forwarded).toContain(`${COOKIE}=`);
      expect(forwarded).toContain(
        Buffer.from(JSON.stringify(fresh)).toString("base64url"),
      );
    }
    const written = readSessionFromSetCookie(authSetCookie(res)!);
    expect(written?.refresh_token).toBe(fresh.refresh_token);
    expect(res.headers.get("cache-control") ?? "").toContain("no-store");
  });
});

describe("proxy faulty-token cookie reassembly", () => {
  const faulty = () => {
    const bad = makeSession({ userId: "user-a" });
    bad.access_token = "not-a-jwt";
    return makeAuthCookie(bad);
  };
  const good = () => makeAuthCookie(makeSession({ userId: "user-a" }));

  it("uses only the unchunked cookie when stale chunks linger", async () => {
    const g = good();
    const cookie = `${g.name}=${g.value}; ${g.name}.0=garbage; ${g.name}.1=more`;
    throwAfterClaims.on = true; // token is fine, so cookies must be kept
    const res = await proxy(req("/", { cookie }));
    expect(setCookies(res).filter((c) => /Max-Age=0/i.test(c))).toHaveLength(0);
  });

  it("stops at the first gap in the chunk sequence", async () => {
    // Chunks .0 and .2 (gap at .1): only .0 counts. Join of just .0 is a
    // truncated cookie, so the token is faulty and cookies are cleared.
    const f = faulty();
    const half = Math.floor(f.value.length / 2);
    const cookie = `${f.name}.0=${f.value.slice(0, half)}; ${f.name}.2=${f.value.slice(half)}`;
    throwAfterClaims.on = true;
    const res = await proxy(req("/", { cookie }));
    const cleared = setCookies(res).filter((c) => c.startsWith(COOKIE));
    expect(cleared.length).toBeGreaterThan(0);
    cleared.forEach((c) => expect(c).toMatch(/Max-Age=0/i));
  });

  it("does not treat chunks after a gap as part of a valid session", async () => {
    const g = good();
    const half = Math.floor(g.value.length / 2);
    // .0 + .2 would reassemble to a valid cookie if the gap were skipped.
    const cookie = `${g.name}.0=${g.value.slice(0, half)}; ${g.name}.2=${g.value.slice(half)}`;
    throwAfterClaims.on = true;
    const res = await proxy(req("/", { cookie }));
    const cleared = setCookies(res).filter((c) => c.startsWith(COOKIE));
    expect(cleared.length).toBeGreaterThan(0);
    cleared.forEach((c) => expect(c).toMatch(/Max-Age=0/i));
  });
});

describe("proxy redirects", () => {
  it("redirects anonymous visitors to sign-in with next", async () => {
    const res = await proxy(req("/w/acme/issues?view=board"));

    expect(res.status).toBe(307);
    expect(getRedirectUrl(res)).toBe(
      `${ORIGIN}/sign-in?next=%2Fw%2Facme%2Fissues%3Fview%3Dboard`,
    );
    expect(stub.calls).toHaveLength(0);
  });

  it("strips _rsc from next", async () => {
    const res = await proxy(req("/w/acme?_rsc=abc123"));
    const location = new URL(getRedirectUrl(res)!);

    expect(location.searchParams.get("next")).toBe("/w/acme");
    expect(location.toString()).not.toContain("_rsc");
  });

  it("redirect Location is always same-origin", async () => {
    const res = await proxy(req("//evil.com"));
    const location = new URL(getRedirectUrl(res)!);

    expect(location.origin).toBe(ORIGIN);
    expect(location.pathname).toBe("/sign-in");
    expect(location.searchParams.get("next")).toBeNull();
  });

  it.each([
    ["/sign-in", "revoked"],
    ["/sign-up", "revoked"],
    ["/sign-in", "none"],
    ["/sign-up", "none"],
    ["/sign-in", "valid"],
    ["/sign-up", "valid"],
  ])("sign-in is never redirected: %s with %s cookies", async (path, state) => {
    let cookie: string | undefined;
    if (state === "revoked") {
      const expired = makeSession({ userId: "user-a", expired: true });
      stub.revokeRefresh(expired.refresh_token);
      cookie = makeCookieHeader(expired);
    } else if (state === "valid") {
      cookie = makeCookieHeader(makeSession({ userId: "user-a" }));
    }

    const res = await proxy(req(path, { cookie }));

    expect(res.status).toBeLessThan(300);
    expect(getRedirectUrl(res)).toBeNull();
    const cleared = authSetCookie(res);
    if (state === "revoked") {
      expect(cleared).toMatch(/Max-Age=0/i);
      expect(res.headers.get("cache-control") ?? "").toContain("no-store");
    } else {
      expect(cleared).toBeUndefined();
    }
  });

  it("public paths pass with no Supabase call without an auth cookie", async () => {
    for (const path of ["/", "/sign-in", "/sign-up", "/.well-known/x"]) {
      const res = await proxy(req(path));
      expect(getRedirectUrl(res)).toBeNull();
      expect(res.headers.get("x-middleware-next")).toBe("1");
    }
    expect(stub.calls).toHaveLength(0);
  });
});

describe("proxy bearer-capable prefixes", () => {
  it("bearer requests to API/MCP pass through untouched", async () => {
    const cases: [string, string][] = [
      ["/api/v1/issues", "GET"],
      ["/mcp", "POST"],
    ];
    for (const [path, method] of cases) {
      const res = await proxy(
        req(path, { method, headers: { authorization: "Bearer abc" } }),
      );
      expect(getRedirectUrl(res)).toBeNull();
      expect(res.headers.get("x-middleware-next")).toBe("1");
      expect(setCookies(res)).toHaveLength(0);
    }
    expect(stub.calls).toHaveLength(0);
  });

  it("anonymous API/MCP requests are not redirected", async () => {
    for (const path of ["/api/x", "/mcp"]) {
      const res = await proxy(req(path));
      expect(getRedirectUrl(res)).toBeNull();
      expect(res.headers.get("x-middleware-next")).toBe("1");
      expect(setCookies(res)).toHaveLength(0);
    }
    expect(stub.calls).toHaveLength(0);
  });
});

describe("proxy matcher", () => {
  const matches = (url: string) => unstable_doesMiddlewareMatch({ config, url });

  it("matcher excludes static assets and auth callbacks", () => {
    for (const url of [
      "/_next/static/x.js",
      "/_next/image?url=x",
      "/favicon.ico",
      "/next.svg",
      "/robots.txt",
      "/sitemap.xml",
      "/auth/callback",
      "/auth/confirm",
    ]) {
      expect(matches(url), url).toBe(false);
    }
    for (const url of [
      "/",
      "/sign-in",
      "/w/acme",
      "/authors",
      "/api/x",
      "/mcp",
      "/.well-known/x",
    ]) {
      expect(matches(url), url).toBe(true);
    }
  });

  it("matches dotted dynamic paths under /w, /api and /mcp", () => {
    for (const url of [
      "/w/acme/report.txt",
      "/w/acme/x.js",
      "/w/acme.css",
      "/w/acme/logo.png",
      "/api/x.js",
      "/api/export.csv",
      "/api/a.svg",
      "/mcp/x.json",
      "/mcp/tool.js",
      "/something.css",
      "/next.svg/extra",
    ]) {
      expect(matches(url), url).toBe(true);
    }
  });

  it("excludes every real file in /public and the _next asset tree", () => {
    const files = readdirSync(path.resolve(__dirname, "../public"));
    expect(files.length).toBeGreaterThan(0);
    for (const f of files) expect(matches(`/${f}`), f).toBe(false);
    for (const url of ["/_next/static/chunks/a.js", "/_next/static/media/f.woff2"]) {
      expect(matches(url), url).toBe(false);
    }
  });

  it("anchors the __nextjs_ exclusion (/__nextjsx is matched)", () => {
    expect(matches("/__nextjsx")).toBe(true);
    expect(matches("/__nextjs")).toBe(true);
    expect(matches("/__nextjs_original-stack-frames")).toBe(false);
  });

  it("does not export a runtime", async () => {
    const mod = await import("@/proxy");
    expect("runtime" in mod).toBe(false);
  });
});
