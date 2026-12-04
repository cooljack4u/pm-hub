export async function register() {
  // Fail fast at server boot on invalid environment variables.
  await import("@/lib/env");
}
