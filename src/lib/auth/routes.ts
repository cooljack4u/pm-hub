// Pure route classification for the request-auth boundary (ADR 0017).
// Protected by default: anything not listed here requires a session.

export type RouteKind = "public" | "bearer" | "protected";

export const PUBLIC_PATHS = ["/", "/sign-in", "/sign-up"] as const;
export const PUBLIC_PREFIXES = ["/.well-known/"] as const;
export const BEARER_PREFIXES = ["/api", "/mcp"] as const;

/** Supabase auth cookie names: `sb-<ref>-auth-token` and its `.N` chunks. */
export const AUTH_COOKIE_RE = /^sb-[^.]+-auth-token(\.\d+)?$/;
const BEARER_RE = /^Bearer\s+\S+$/i;

export function classifyPath(pathname: string): RouteKind {
  if ((PUBLIC_PATHS as readonly string[]).includes(pathname)) return "public";
  if (PUBLIC_PREFIXES.some((p) => pathname.startsWith(p))) return "public";
  if (
    BEARER_PREFIXES.some((p) => pathname === p || pathname.startsWith(`${p}/`))
  ) {
    return "bearer";
  }
  return "protected";
}

export function isBearerRequest(request: {
  headers: { get(name: string): string | null };
}): boolean {
  const value = request.headers.get("authorization");
  return value !== null && BEARER_RE.test(value.trim());
}

export function hasAuthCookie(request: {
  cookies: { getAll(): { name: string }[] };
}): boolean {
  return request.cookies.getAll().some((c) => AUTH_COOKIE_RE.test(c.name));
}
