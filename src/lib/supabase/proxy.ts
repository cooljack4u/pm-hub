// No `server-only` and no `next/headers` here (ADR 0017, D14): imported by src/proxy.ts.
import { createServerClient } from "@supabase/ssr";
import type { SupabaseClient } from "@supabase/supabase-js";
import { NextResponse, type NextRequest } from "next/server";
import { env } from "@/lib/env";
import { AUTH_COOKIE_RE } from "@/lib/auth/routes";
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

const ALLOWED_ALGS = new Set(["RS256", "ES256", "HS256"]);

function decodeBase64Url(input: string): string | null {
  try {
    const b64 = input.replace(/-/g, "+").replace(/_/g, "/");
    const bin = atob(b64 + "=".repeat((4 - (b64.length % 4)) % 4));
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    return null;
  }
}

function parseJson(text: string | null): unknown {
  if (text === null) return undefined;
  try {
    return JSON.parse(text);
  } catch {
    return undefined;
  }
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

/** True if the (reassembled) session cookie's access-token header is unusable. */
function sessionCookieFaulty(rawValue: string): boolean {
  let value = rawValue;
  try {
    value = decodeURIComponent(rawValue);
  } catch {
    // keep raw
  }
  const json = value.startsWith("base64-")
    ? decodeBase64Url(value.slice("base64-".length))
    : value;
  const session = parseJson(json);
  if (!isRecord(session) || typeof session.access_token !== "string") return true;
  const parts = session.access_token.split(".");
  if (parts.length !== 3) return true;
  const header = parseJson(decodeBase64Url(parts[0]));
  // Header only: used to decide whether to drop cookies, never for identity.
  return !isRecord(header) || typeof header.alg !== "string" || !ALLOWED_ALGS.has(header.alg);
}

/**
 * True when the auth cookie itself is at fault: the access token cannot be
 * decoded, or its header `alg` is not RS256/ES256/HS256. Never used for
 * identity. A throw from getClaims with a well-formed token (e.g. a bad JWKS
 * upstream) is NOT the token's fault, so cookies must be kept.
 */
export function authCookieTokenFaulty(request: NextRequest): boolean {
  // Mirror supabase-ssr's combineChunks: a non-empty unchunked cookie wins
  // outright; otherwise join `.0..n` in order and stop at the first missing or
  // empty chunk (truthiness, not presence).
  const bases = new Map<string, Map<number, string>>();
  for (const { name, value } of request.cookies.getAll()) {
    const m = AUTH_COOKIE_RE.exec(name);
    if (!m) continue;
    const base = name.replace(/\.\d+$/, "");
    const parts = bases.get(base) ?? new Map<number, string>();
    parts.set(m[1] ? Number(m[1].slice(1)) : -1, value);
    bases.set(base, parts);
  }
  for (const parts of bases.values()) {
    let value = parts.get(-1);
    if (!value) {
      const chunks: string[] = [];
      for (let i = 0; ; i++) {
        const chunk = parts.get(i);
        if (!chunk) break;
        chunks.push(chunk);
      }
      value = chunks.join("");
    }
    if (sessionCookieFaulty(value)) return true;
  }
  return false;
}

/**
 * Expires every `sb-*-auth-token*` cookie on `res` (Max-Age=0, same path as
 * authCookieOptions) with no-store headers, and drops them from the request so
 * the render that follows sees an anonymous caller. Used when the session
 * cookie itself is at fault (see authCookieTokenFaulty).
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
