import { beforeEach, describe, expect, it, vi } from "vitest";
import { NextRequest, NextResponse } from "next/server";
import { createBrowserClient, createServerClient } from "@supabase/ssr";
import { env } from "@/lib/env";
import {
  createAuthStub,
  makeCookieHeader,
  makeSession,
  readSessionFromSetCookie,
} from "@/test/auth-stub";
import { authCookieOptions } from "./cookie-options";
import { createClient as createBrowser } from "./client";
import { createClient as createServer } from "./server";
import { carrySessionCookies, createProxySession } from "./proxy";

vi.mock("@supabase/ssr", async (importOriginal) => {
  const real = await importOriginal<typeof import("@supabase/ssr")>();
  return {
    ...real,
    createServerClient: vi.fn(real.createServerClient),
    createBrowserClient: vi.fn(real.createBrowserClient),
  };
});

type Store = {
  getAll: () => { name: string; value: string }[];
  set: ReturnType<typeof vi.fn>;
};
const holder: { store: Store } = vi.hoisted(() => ({
  store: undefined as unknown as Store,
}));
vi.mock("next/headers", () => ({ cookies: async () => holder.store }));

function makeStore(cookieHeader = ""): Store {
  const all = cookieHeader
    ? cookieHeader.split("; ").map((p) => {
        const i = p.indexOf("=");
        return { name: p.slice(0, i), value: p.slice(i + 1) };
      })
    : [];
  return { getAll: () => all, set: vi.fn() };
}

const requestWith = (cookie: string) =>
  new NextRequest("http://localhost:3000/w/acme", { headers: { cookie } });

beforeEach(() => {
  holder.store = makeStore();
});

describe("authCookieOptions", () => {
  it("uses lax, path=/, readable cookies and Secure only in production", async () => {
    expect(authCookieOptions).toMatchObject({
      path: "/",
      sameSite: "lax",
      httpOnly: false,
      secure: false,
    });
    vi.stubEnv("NODE_ENV", "production");
    vi.resetModules();
    const prod = await import("./cookie-options");
    expect(prod.authCookieOptions.secure).toBe(true);
  });
});

describe("browser client", () => {
  it("browser client uses validated env and shared cookie options", () => {
    createBrowser();
    expect(createBrowserClient).toHaveBeenCalledWith(
      env.NEXT_PUBLIC_SUPABASE_URL,
      env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
      { cookieOptions: authCookieOptions },
    );
    holder.store = makeStore();
    return createServer().then(() => {
      const opts = vi.mocked(createServerClient).mock.calls.at(-1)?.[2];
      expect(opts?.cookieOptions).toBe(authCookieOptions);
    });
  });
});

describe("server client", () => {
  it("creates a new client on every call", async () => {
    const [a, b] = [await createServer(), await createServer()];
    expect(a).not.toBe(b);
  });

  it("setAll writes cookies to the store and swallows read-only errors", async () => {
    await createServer();
    const opts = vi.mocked(createServerClient).mock.calls.at(-1)![2];
    const setAll = (opts.cookies as { setAll: (c: unknown[], h: Record<string, string>) => void }).setAll;
    setAll([{ name: "a", value: "1", options: { path: "/" } }], {});
    expect(holder.store.set).toHaveBeenCalledWith("a", "1", { path: "/" });

    holder.store.set.mockImplementation(() => {
      throw new Error("Cookies can only be modified in a Server Action");
    });
    expect(() => setAll([{ name: "a", value: "1", options: {} }], {})).not.toThrow();
  });

  it("reads the caller's session from the cookie store", async () => {
    const stub = createAuthStub();
    vi.stubGlobal("fetch", stub.fetch);
    const session = makeSession({ userId: "user-a" });
    holder.store = makeStore(makeCookieHeader(session));
    const supabase = await createServer();
    const { data, error } = await supabase.auth.getClaims();
    expect(error).toBeNull();
    expect(data?.claims.sub).toBe("user-a");
    expect(stub.userCalls()[0].authorization).toBe(`Bearer ${session.access_token}`);
  });
});

describe("proxy session client (auth stub)", () => {
  it("valid session: no refresh, no Set-Cookie", async () => {
    const stub = createAuthStub();
    vi.stubGlobal("fetch", stub.fetch);
    const session = makeSession({ userId: "user-a" });
    const { supabase, response } = createProxySession(
      requestWith(makeCookieHeader(session)),
    );
    const { data } = await supabase.auth.getClaims();
    expect(data?.claims.sub).toBe("user-a");
    expect(stub.refreshCalls()).toHaveLength(0);
    expect(response().headers.getSetCookie()).toEqual([]);
  });

  it("expired access + valid refresh: refreshes once and writes no-store cookies", async () => {
    const stub = createAuthStub();
    vi.stubGlobal("fetch", stub.fetch);
    const expired = makeSession({ userId: "user-a", expired: true });
    const fresh = stub.allowRefresh(expired.refresh_token, "user-a");
    const request = requestWith(makeCookieHeader(expired));
    const { supabase, response } = createProxySession(request);

    const { data } = await supabase.auth.getClaims();

    expect(data?.claims.sub).toBe("user-a");
    expect(stub.refreshCalls()).toHaveLength(1);
    expect(stub.refreshCalls()[0].body).toMatchObject({
      refresh_token: expired.refresh_token,
    });
    const res = response();
    const written = res.headers
      .getSetCookie()
      .map((c) => readSessionFromSetCookie(c))
      .find(Boolean);
    expect(written?.access_token).toBe(fresh.access_token);
    expect(res.headers.get("cache-control")).toMatch(/private.*no-store/);
    expect(res.headers.get("x-middleware-request-cookie")).toContain(
      "base64-",
    );
    expect(request.cookies.get(makeAuthName())?.value).toContain("base64-");
  });

  it("revoked refresh (invalid_grant): clears the cookie with Max-Age=0", async () => {
    const stub = createAuthStub();
    vi.stubGlobal("fetch", stub.fetch);
    const expired = makeSession({ userId: "user-a", expired: true });
    stub.revokeRefresh(expired.refresh_token, "invalid_grant");
    const { supabase, response } = createProxySession(
      requestWith(makeCookieHeader(expired)),
    );

    const { data } = await supabase.auth.getClaims();

    expect(data?.claims ?? null).toBeNull();
    const setCookies = response().headers.getSetCookie();
    expect(setCookies.length).toBeGreaterThan(0);
    expect(setCookies.join("\n")).toMatch(/Max-Age=0/i);
    expect(response().headers.get("cache-control")).toContain("no-store");
  });

  it("carrySessionCookies copies Set-Cookie and cache headers onto a redirect", async () => {
    const stub = createAuthStub();
    vi.stubGlobal("fetch", stub.fetch);
    const expired = makeSession({ userId: "user-a", expired: true });
    stub.revokeRefresh(expired.refresh_token);
    const { supabase, response } = createProxySession(
      requestWith(makeCookieHeader(expired)),
    );
    await supabase.auth.getClaims();

    const redirect = carrySessionCookies(
      response(),
      NextResponse.redirect("http://localhost:3000/sign-in"),
    );

    expect(redirect.status).toBe(307);
    expect(redirect.headers.getSetCookie().join("\n")).toMatch(/Max-Age=0/i);
    expect(redirect.headers.get("cache-control")).toContain("no-store");
    expect(redirect.headers.get("pragma")).toBe("no-cache");
  });
});

function makeAuthName(): string {
  return makeCookieHeader(makeSession({ userId: "x" })).split("=")[0];
}
