// Pure open-redirect defence for the `next` parameter (ADR 0017, AC3).
// The sign-in page MUST read `next` only through safeNextPath.

const MAX_LENGTH = 2048;
const PLACEHOLDER_ORIGIN = "http://n.invalid";
const CONTROL_RE = /[\x00-\x1F\x7F]/;

export function safeNextPath(raw: unknown): string | null {
  if (typeof raw !== "string" || raw.length === 0) return null;
  if (raw.length > MAX_LENGTH) return null;
  if (!raw.startsWith("/") || raw.startsWith("//")) return null;
  if (raw.includes("\\") || CONTROL_RE.test(raw)) return null;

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
  return pathname + parsed.search + parsed.hash;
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
