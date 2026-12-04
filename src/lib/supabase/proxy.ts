// No `server-only` and no `next/headers` here (ADR 0017, D14): imported by src/proxy.ts.
import { createServerClient } from "@supabase/ssr";
import type { SupabaseClient } from "@supabase/supabase-js";
import { NextResponse, type NextRequest } from "next/server";
import { env } from "@/lib/env";
import { authCookieOptions } from "./cookie-options";

type PendingCookie = {
  name: string;
  value: string;
  options?: Parameters<NextResponse["cookies"]["set"]>[2];
};

const CACHE_HEADERS = ["cache-control", "expires", "pragma"] as const;

/**
 * One Supabase client per request, wired to the request/response cookies.
 * `response()` returns the latest pass-through response, which setAll
 * re-creates so refreshed cookies reach both the render and the browser.
 * Call it only after the auth call you care about has settled.
 */
export function createProxySession(request: NextRequest): {
  supabase: SupabaseClient;
  response: () => NextResponse;
} {
  let res = NextResponse.next({ request });
  const written: PendingCookie[] = [];
  let cacheHeaders: Record<string, string> = {};

  const supabase = createServerClient(
    env.NEXT_PUBLIC_SUPABASE_URL,
    env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
    {
      cookieOptions: authCookieOptions,
      cookies: {
        getAll: () => request.cookies.getAll(),
        setAll: (toSet, headers) => {
          toSet.forEach(({ name, value }) => request.cookies.set(name, value));
          written.push(...toSet);
          cacheHeaders = { ...cacheHeaders, ...headers };
          res = NextResponse.next({ request });
          written.forEach(({ name, value, options }) =>
            res.cookies.set(name, value, options),
          );
          Object.entries(cacheHeaders).forEach(([k, v]) =>
            res.headers.set(k, v),
          );
        },
      },
    },
  );

  return { supabase, response: () => res };
}

/**
 * Copies every Set-Cookie plus Cache-Control / Expires / Pragma from `from`
 * onto `to` (e.g. a redirect), so cookie writes and their no-store headers
 * survive when the proxy returns a different response.
 */
export function carrySessionCookies(
  from: NextResponse,
  to: NextResponse,
): NextResponse {
  from.headers
    .getSetCookie()
    .forEach((c) => to.headers.append("set-cookie", c));
  CACHE_HEADERS.forEach((name) => {
    const value = from.headers.get(name);
    if (value !== null) to.headers.set(name, value);
  });
  return to;
}

const AUTH_COOKIE_RE = /^sb-[^.]+-auth-token(\.\d+)?$/;

/**
 * Expires every `sb-*-auth-token*` cookie on `res` (Max-Age=0, same path as
 * authCookieOptions) with no-store headers, and drops them from the request so
 * the render that follows sees an anonymous caller. Used when the session
 * cookie cannot be verified at all (getClaims threw).
 */
export function clearAuthCookies(
  request: NextRequest,
  makeResponse: () => NextResponse,
): NextResponse {
  const names = request.cookies
    .getAll()
    .map((c) => c.name)
    .filter((n) => AUTH_COOKIE_RE.test(n));
  // Delete before building the response so a pass-through forwards the cleaned request.
  names.forEach((n) => request.cookies.delete(n));
  const res = makeResponse();
  names.forEach((name) => {
    res.cookies.set(name, "", { ...authCookieOptions, maxAge: 0 });
  });
  res.headers.set(
    "cache-control",
    "private, no-cache, no-store, must-revalidate, max-age=0",
  );
  res.headers.set("expires", "0");
  res.headers.set("pragma", "no-cache");
  return res;
}
