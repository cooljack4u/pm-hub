// Pure open-redirect defence for the `next` parameter (ADR 0017, AC3).
// The sign-in page MUST read `next` only through safeNextPath.

const MAX_LENGTH = 2048;
const PLACEHOLDER_ORIGIN = "http://n.invalid";
const CONTROL_RE = /[\x00-\x1F\x7F]/;

const DOT_SEGMENT_RE = /^(?:\.|%2e)(?:\.|%2e)?$/i;

/**
 * Returns a same-origin relative path, or null. The result is only safe while
 * it stays encoded: callers must NEVER percent-decode it (e.g. `/%2f%2fevil.com`
 * is same-origin as returned but decodes to `//evil.com`).
 */
export function safeNextPath(raw: unknown): string | null {
  if (typeof raw !== "string" || raw.length === 0) return null;
  if (raw.length > MAX_LENGTH) return null;
  if (!raw.startsWith("/") || raw.startsWith("//")) return null;
  if (raw.includes("\\") || CONTROL_RE.test(raw)) return null;

  // Reject "." / ".." path segments, including percent-encoded forms: the URL
  // parser would collapse them and can surface a hidden "//" (e.g. "/.//evil.com").
  const rawPath = raw.split(/[?#]/, 1)[0];
  if (rawPath.split("/").some((seg) => DOT_SEGMENT_RE.test(seg))) return null;

  let parsed: URL;
  try {
    parsed = new URL(raw, PLACEHOLDER_ORIGIN);
  } catch {
    return null;
  }
  if (parsed.origin !== PLACEHOLDER_ORIGIN) return null;

  const { pathname } = parsed;
  if (
    pathname === "/sign-in" ||
    pathname === "/sign-up" ||
    pathname === "/auth" ||
    pathname.startsWith("/auth/")
  ) {
    return null;
  }
  const out = pathname + parsed.search + parsed.hash;
  // Validate the normalized output too, not just the input. (`/\\` cannot
  // occur: WHATWG URL parsing turns backslashes into `/` before this point.)
  if (out.startsWith("//")) return null;
  return out;
}

export function signInUrl(request: {
  nextUrl: { origin: string; pathname: string; search: string };
}): URL {
  const { origin, pathname, search } = request.nextUrl;
  const url = new URL("/sign-in", origin);
  const params = new URLSearchParams(search);
  params.delete("_rsc");
  const qs = params.toString();
  const candidate = pathname + (qs ? `?${qs}` : "");
  const next = candidate === "/" ? null : safeNextPath(candidate);
  if (next !== null) url.searchParams.set("next", next);
  return url;
}
