// Request-auth boundary (ADR 0017). Refreshes the Supabase session and redirects
// anonymous browser traffic; it does not authorize, call the DB, or forward identity.
import { NextResponse, type NextRequest } from "next/server";
import {
  classifyPath,
  hasAuthCookie,
  isBearerRequest,
} from "@/lib/auth/routes";
import { signInUrl } from "@/lib/auth/redirect";
import {
  authCookieTokenFaulty,
  carrySessionCookies,
  clearAuthCookies,
  createProxySession,
} from "@/lib/supabase/proxy";

export async function proxy(request: NextRequest): Promise<NextResponse> {
  const { pathname } = request.nextUrl;
  const kind = classifyPath(pathname);

  // Agent traffic: never touch cookies, never call Supabase (D4, AC6a).
  if (kind === "bearer" && isBearerRequest(request)) return NextResponse.next();

  // Nothing to refresh (D4).
  if (!hasAuthCookie(request)) {
    return kind === "protected"
      ? NextResponse.redirect(signInUrl(request))
      : NextResponse.next();
  }

  const { supabase, response } = createProxySession(request);
  // No code between client creation and getClaims (supabase-ssr guidance).
  let userId: string | null = null;
  try {
    const { data } = await supabase.auth.getClaims();
    userId = data?.claims?.sub ?? null;
  } catch {
    // getClaims threw (crafted JWT, or a bad upstream JWKS that throws for every
    // user). Treat the caller as anonymous. Clear cookies only when the token's
    // own header is at fault; otherwise keep them so an upstream incident does
    // not mass-logout users.
    if (authCookieTokenFaulty(request)) {
      return clearAuthCookies(request, () =>
        kind === "protected"
          ? NextResponse.redirect(signInUrl(request))
          : NextResponse.next({ request }),
      );
    }
    // Token not at fault: getClaims may already have refreshed the session, so
    // keep the rotated cookies (a dropped rotation trips refresh-token reuse
    // detection and revokes the session).
    return kind === "protected"
      ? carrySessionCookies(response(), NextResponse.redirect(signInUrl(request)))
      : response();
  }

  if (!userId && kind === "protected") {
    return carrySessionCookies(
      response(),
      NextResponse.redirect(signInUrl(request)),
    );
  }
  return response();
}

export const config = {
  matcher: [
    // Extension-based exclusions apply only to real asset locations: `_next/`
    // and an explicit list of top-level public files (keep in sync with /public;
    // proxy.test.ts fails if a file in /public is matched).
    "/((?!_next/|__nextjs_|auth/|(?:favicon\\.ico|robots\\.txt|sitemap\\.xml|file\\.svg|globe\\.svg|next\\.svg|vercel\\.svg|window\\.svg)$).*)",
  ],
};
