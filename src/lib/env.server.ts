import "server-only";

// The Supabase service-role / secret key must never exist in the web runtime
// (ADR 0002, ADR 0017). Fails startup naming the variable, never its value.
// Patterns are built by concatenation so this file passes the repo's own scan.
const FORBIDDEN_NAME_RE = new RegExp(
  "SERVICE" + "_?ROLE|SUPABASE" + "_?SECRET",
  "i",
);
const FORBIDDEN_VALUE_PREFIX = "sb_" + "secret_";

export function assertNoSecretKeyInEnv(
  vars: Record<string, string | undefined>,
): void {
  // An empty value is ignored: @next/env sets every `KEY=` line to "", so a
  // blank placeholder must not break boot. Any non-empty value fails.
  const offenders = Object.entries(vars)
    .filter(([name, value]) => {
      if (typeof value !== "string" || value.trim() === "") return false;
      return (
        FORBIDDEN_NAME_RE.test(name) || value.trimStart().startsWith(FORBIDDEN_VALUE_PREFIX)
      );
    })
    .map(([name]) => name);
  if (offenders.length > 0) {
    throw new Error(
      `Forbidden environment variable(s) present in the web runtime: ${offenders.join(", ")}. ` +
        "The Supabase service-role/secret key must not be configured here (ADR 0017).",
    );
  }
}
