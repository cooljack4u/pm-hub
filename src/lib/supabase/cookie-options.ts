import type { CookieOptions } from "@supabase/ssr";

/**
 * Auth cookie options shared by the server, browser and proxy clients
 * (ADR 0017, D11). httpOnly stays false: the browser client must read the
 * session. Secure is enabled in production only so http://localhost works.
 */
export const authCookieOptions = {
  path: "/",
  sameSite: "lax",
  httpOnly: false,
  secure: process.env.NODE_ENV === "production",
} as const satisfies CookieOptions;
