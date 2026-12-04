import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  createAuthStub,
  makeAuthCookie,
  makeCookieHeader,
  makeSession,
} from "@/test/auth-stub";

type Cookie = { name: string; value: string };
let jar: Cookie[] = [];

vi.mock("next/headers", () => ({
  cookies: async () => ({
    getAll: () => jar,
    set: () => {},
  }),
}));

/** Simulates a fresh request for the given user: new cookie store, new stub. */
function asRequestFrom(userId: string, opts: { expired?: boolean } = {}) {
  const session = makeSession({ userId, expired: opts.expired, tag: userId });
  jar = [makeAuthCookie(session)];
  const stub = createAuthStub();
  vi.stubGlobal("fetch", stub.fetch);
  return { session, stub };
}

describe("server DAL", () => {
  beforeEach(() => {
    jar = [];
  });

  it("server DAL resolves the user from cookies the proxy refreshed", async () => {
    const { getSessionClaims, getCurrentUserId } = await import(
      "@/lib/auth/session"
    );
    const { proxy } = await import("@/proxy");
    const stub = createAuthStub();
    vi.stubGlobal("fetch", stub.fetch);
    const expired = makeSession({ userId: "user-r", expired: true, tag: "old" });
    const fresh = stub.allowRefresh(expired.refresh_token, "user-r");
    const cookie = makeCookieHeader(expired);

    // 1. proxy refreshes the expired session and forwards new cookies.
    const res = await proxy(
      new NextRequest("http://localhost:3000/w/acme", { headers: { cookie } }),
    );
    expect(stub.refreshCalls()).toHaveLength(1);
    const forwarded = res.headers.get("x-middleware-request-cookie") ?? "";
    expect(forwarded).not.toBe("");

    // 2. the render sees those cookies; the DAL must not refresh again.
    jar = forwarded.split(/;\s*/).map((pair) => {
      const i = pair.indexOf("=");
      return { name: pair.slice(0, i), value: pair.slice(i + 1) };
    });
    stub.calls.length = 0;
    const claims = await getSessionClaims();
    expect(claims?.sub).toBe("user-r");
    expect(await getCurrentUserId()).toBe("user-r");
    expect(stub.refreshCalls()).toHaveLength(0);
    // The session the DAL used carries the NEW access token, not the expired one.
    expect(stub.calls.length).toBeGreaterThan(0);
    const sent = stub.calls.map((c) => c.authorization ?? "").join(" ");
    expect(sent).not.toContain(expired.access_token);
    const loaded = JSON.parse(
      Buffer.from(jar[0].value.replace(/^base64-/, ""), "base64url").toString(),
    );
    expect(loaded.access_token).toBe(fresh.access_token);
  });

  it("returns null when there is no valid session", async () => {
    const { getSessionClaims, getCurrentUserId } = await import(
      "@/lib/auth/session"
    );
    vi.stubGlobal("fetch", createAuthStub().fetch);
    jar = [];
    expect(await getSessionClaims()).toBeNull();
    expect(await getCurrentUserId()).toBeNull();
  });

  it("treats a throwing getClaims (crafted JWT) as anonymous", async () => {
    vi.resetModules();
    vi.doMock("@/lib/supabase/server", () => ({
      createClient: async () => ({
        auth: {
          getClaims: async () => {
            throw new TypeError("Invalid alg claim");
          },
        },
      }),
    }));
    try {
      const { getSessionClaims, getCurrentUserId } = await import(
        "@/lib/auth/session"
      );
      await expect(getSessionClaims()).resolves.toBeNull();
      await expect(getCurrentUserId()).resolves.toBeNull();
    } finally {
      vi.doUnmock("@/lib/supabase/server");
      vi.resetModules();
    }
  });

  it("two users never share a client or claims", async () => {
    const { getSessionClaims } = await import("@/lib/auth/session");
    const { createClient } = await import("@/lib/supabase/server");

    const a = asRequestFrom("user-a");
    const clientA = await createClient();
    const claimsA = await getSessionClaims();

    const b = asRequestFrom("user-b");
    const clientB = await createClient();
    const claimsB = await getSessionClaims();

    expect(claimsA?.sub).toBe("user-a");
    expect(claimsB?.sub).toBe("user-b");
    expect(clientA).not.toBe(clientB);

    const tokensSeenByA = a.stub.userCalls().map((c) => c.authorization);
    const tokensSeenByB = b.stub.userCalls().map((c) => c.authorization);
    expect(tokensSeenByA).toContain(`Bearer ${a.session.access_token}`);
    expect(tokensSeenByA).not.toContain(`Bearer ${b.session.access_token}`);
    expect(tokensSeenByB).toContain(`Bearer ${b.session.access_token}`);
    expect(tokensSeenByB).not.toContain(`Bearer ${a.session.access_token}`);
  });

  it("createClient is per call", async () => {
    const { createClient } = await import("@/lib/supabase/server");
    asRequestFrom("user-a");
    const first = await createClient();
    const second = await createClient();
    expect(first).not.toBe(second);
  });

  it("api principal reflects the cookie session", async () => {
    const { resolveApiPrincipal } = await import("@/lib/api/principal");
    asRequestFrom("user-a");
    const request = new NextRequest("http://localhost:3000/api/x", {
      headers: { cookie: `${jar[0].name}=${jar[0].value}` },
    });
    expect(await resolveApiPrincipal(request)).toEqual({
      kind: "user",
      userId: "user-a",
      via: "web",
    });
  });
});
