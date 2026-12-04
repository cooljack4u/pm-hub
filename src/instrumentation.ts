export async function register() {
  // Fail fast at server boot on invalid environment variables.
  await import("@/lib/env");
  // The secret-key scan is server-only; env.ts is also bundled for the browser.
  if (process.env.NEXT_RUNTIME === "nodejs") {
    const { assertNoSecretKeyInEnv } = await import("@/lib/env.server");
    assertNoSecretKeyInEnv(Object.fromEntries(Object.entries(process.env)));
  }
}
