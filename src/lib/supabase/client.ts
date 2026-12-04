import { createBrowserClient } from "@supabase/ssr";
import type { SupabaseClient } from "@supabase/supabase-js";
import { env } from "@/lib/env";
import { authCookieOptions } from "./cookie-options";

/**
 * Browser Supabase client (anon key + the user's own session). The library
 * returns a singleton in the browser.
 */
export function createClient(): SupabaseClient {
  return createBrowserClient(
    env.NEXT_PUBLIC_SUPABASE_URL,
    env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
    { cookieOptions: authCookieOptions },
  );
}
