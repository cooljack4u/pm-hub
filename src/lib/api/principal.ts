import "server-only";

import type { NextRequest } from "next/server";
import { jsonError } from "@/lib/api/errors";
import { hasAuthCookie, isBearerRequest } from "@/lib/auth/routes";
import { getSessionClaims } from "@/lib/auth/session";

export type ApiPrincipal =
  | { kind: "anonymous" }
  | { kind: "unverified_bearer" } // INT-01b replaces with a verified principal
  | { kind: "user"; userId: string; via: "web" };

/**
 * Who is calling an API/MCP route. An Authorization header (any scheme) is authoritative
 * (fail closed until INT-01b): cookies are ignored when it is present.
 */
export async function resolveApiPrincipal(
  request: NextRequest,
): Promise<ApiPrincipal> {
  if (isBearerRequest(request)) return { kind: "unverified_bearer" };
  // Any other Authorization scheme is not a credential we accept; cookies are
  // still ignored so a header cannot be used to fall back to a session.
  if (request.headers.get("authorization") !== null) {
    return { kind: "anonymous" };
  }
  if (!hasAuthCookie(request)) return { kind: "anonymous" };
  const claims = await getSessionClaims();
  return claims
    ? { kind: "user", userId: claims.sub, via: "web" }
    : { kind: "anonymous" };
}

/** Shared JSON-only answer for unmatched `/api/*` and `/mcp/*` requests. */
export async function apiFallbackResponse(
  request: NextRequest,
): Promise<Response> {
  const principal = await resolveApiPrincipal(request);
  switch (principal.kind) {
    case "unverified_bearer":
      return jsonError(401, "invalid_token", "The access token is invalid.", {
        "WWW-Authenticate": 'Bearer error="invalid_token"',
      });
    case "anonymous":
      return jsonError(401, "unauthorized", "Authentication is required.", {
        "WWW-Authenticate": "Bearer",
      });
    case "user":
      return jsonError(404, "not_found", "Resource not found.");
  }
}
