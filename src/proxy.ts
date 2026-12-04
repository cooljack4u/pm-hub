// Request-auth boundary (ADR 0017). Refreshes the Supabase session and redirects
// anonymous browser traffic; it does not authorize, call the DB, or forward identity.
import { NextResponse, type NextRequest } from "next/server";
import { classifyPath, hasAuthCookie, isBearerRequest } from "@/lib/auth/routes";
import { signInUrl } from "@/lib/auth/redirect";
import { carrySessionCookies, createProxySession } from "@/lib/supabase/proxy";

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
  const { data } = await supabase.auth.getClaims();
  const userId = data?.claims?.sub ?? null;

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
    "/((?!_next/|__nextjs|auth/|favicon\\.ico$|robots\\.txt$|sitemap\\.xml$|.*\\.(?:svg|png|jpe?g|gif|webp|avif|ico|css|js|map|txt|woff2?|ttf)$).*)",
  ],
};
