import "server-only";

import { createServerClient } from "@supabase/ssr";
import type { SupabaseClient } from "@supabase/supabase-js";
import { cookies } from "next/headers";
import { env } from "@/lib/env";
import { authCookieOptions } from "./cookie-options";

/** MVP-03 swaps in `SupabaseClient<Database>` without touching call sites. */
export type SupabaseUserClient = SupabaseClient;

/**
 * User-scoped (anon key + the caller's session cookie) client for server
 * code. A new client is created on every call; never cache it at module
 * scope or in a shared cache.
 */
export async function createClient(): Promise<SupabaseUserClient> {
  const cookieStore = await cookies();
  return createServerClient(
    env.NEXT_PUBLIC_SUPABASE_URL,
    env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
    {
      cookieOptions: authCookieOptions,
      cookies: {
        getAll: () => cookieStore.getAll(),
        // The `headers` argument is intentionally ignored: Route Handlers and
        // Server Functions are already dynamic, and the proxy sets the cache
        // headers where they matter.
        setAll: (toSet) => {
          try {
            toSet.forEach(({ name, value, options }) =>
              cookieStore.set(name, value, options),
            );
          } catch {
            // Server Component render: cookies are read-only. The proxy has
            // already refreshed the session for this request.
          }
        },
      },
    },
  );
}
