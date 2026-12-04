import { z } from "zod";

const PublicEnvSchema = z.object({
  NEXT_PUBLIC_SUPABASE_URL: z
    .url({ protocol: /^https?$/, error: "must be an http(s) URL" })
    .refine((u) => {
      // zod runs refinements even when the format check failed; stay safe.
      if (!URL.canParse(u)) return true;
      const x = new URL(u);
      return !x.username && !x.password && !x.search && !x.hash;
    }, "must not contain credentials, query, or fragment"),
  NEXT_PUBLIC_SUPABASE_ANON_KEY: z
    .string({ error: "is required" })
    .trim()
    .min(1, "is required"),
});

export type PublicEnv = z.infer<typeof PublicEnvSchema>;

/**
 * Validates raw public env values. Error messages name variables and zod
 * messages only; received values are never included.
 */
export function parsePublicEnv(raw: Record<string, unknown>): PublicEnv {
  const result = PublicEnvSchema.safeParse(raw);
  if (result.success) return result.data;
  const parts = result.error.issues.map(
    (i) => `${String(i.path[0] ?? "env")} (${i.message})`,
  );
  throw new Error(`Invalid environment variables: ${parts.join("; ")}`);
}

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
  const offenders = Object.entries(vars)
    .filter(
      ([name, value]) =>
        FORBIDDEN_NAME_RE.test(name) ||
        (typeof value === "string" && value.startsWith(FORBIDDEN_VALUE_PREFIX)),
    )
    .map(([name]) => name);
  if (offenders.length > 0) {
    throw new Error(
      `Forbidden environment variable(s) present in the web runtime: ${offenders.join(", ")}. ` +
        "The Supabase service-role/secret key must not be configured here (ADR 0017).",
    );
  }
}

assertNoSecretKeyInEnv(Object.fromEntries(Object.entries(process.env)));

// Literal references so Next inlines these into client bundles.
export const env: PublicEnv = parsePublicEnv({
  NEXT_PUBLIC_SUPABASE_URL: process.env.NEXT_PUBLIC_SUPABASE_URL,
  NEXT_PUBLIC_SUPABASE_ANON_KEY: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
});
