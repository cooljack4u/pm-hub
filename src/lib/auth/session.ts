import "server-only";

import { cache } from "react";
import { createClient } from "@/lib/supabase/server";

export type SessionClaims = {
  sub: string;
  role?: string;
  exp?: number;
};

/**
 * Data access layer: the only way server code learns who the caller is.
 * Reads the session from request cookies (via the server client) and verifies
 * it with `getClaims()`. React `cache()` memoizes per request only, so a result
 * is never shared across requests or users. Never call this from `'use cache'`.
 */
export const getSessionClaims = cache(
  async (): Promise<SessionClaims | null> => {
    const supabase = await createClient();
    const { data, error } = await supabase.auth.getClaims();
    if (error || !data?.claims?.sub) return null;
    return {
      sub: data.claims.sub,
      role: data.claims.role,
      exp: data.claims.exp,
    };
  },
);

export async function getCurrentUserId(): Promise<string | null> {
  const claims = await getSessionClaims();
  return claims?.sub ?? null;
}
