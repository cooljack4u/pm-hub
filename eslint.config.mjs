import { readFileSync } from "node:fs";
import { defineConfig, globalIgnores } from "eslint/config";
import nextVitals from "eslint-config-next/core-web-vitals";
import nextTs from "eslint-config-next/typescript";

// Single source of truth shared with src/lib/security/boundaries.test.ts (ADR 0017, D8).
const allowlists = JSON.parse(
  readFileSync(new URL("./config/security-allowlists.json", import.meta.url), "utf8"),
);

const SR = "/service_?role|supabase_?secret|sb_secret_/i";
const serviceRoleMessage =
  "Service-role / Supabase secret-key references are forbidden in src/ (ADR 0002, ADR 0017). Use the user-scoped client; exceptions need an ADR and an entry in config/security-allowlists.json.";

const PROCESS_ENV_COMPUTED =
  "MemberExpression[computed=true][object.type='MemberExpression'][object.object.name='process'][object.property.name='env']";
const unstableCacheMessage =
  "unstable_cache is banned (ADR 0017): shared caches must never hold session data. Import next/cache statically (never dynamically or via require) and use 'use cache' on session-free functions.";

function restrictedImports(banClientFactories) {
  const paths = [
    {
      name: "next/cache",
      importNames: ["unstable_cache"],
      message: unstableCacheMessage,
    },
  ];
  if (banClientFactories) {
    for (const name of ["@supabase/supabase-js", "@supabase/ssr"]) {
      paths.push({
        name,
        importNames: ["createClient", "createServerClient", "createBrowserClient"],
        message:
          "Create Supabase clients only in src/lib/supabase/** (ADR 0017); import the wrappers from there.",
      });
    }
  }
  return { paths };
}

const eslintConfig = defineConfig([
  ...nextVitals,
  ...nextTs,
  // Override default ignores of eslint-config-next.
  globalIgnores([
    // Default ignores of eslint-config-next:
    ".next/**",
    "out/**",
    "build/**",
    "next-env.d.ts",
  ]),
  {
    files: ["src/**"],
    ignores: allowlists.serviceRole,
    rules: {
      "no-restricted-syntax": [
        "error",
        { selector: PROCESS_ENV_COMPUTED, message: "Computed process.env access is forbidden in src/ (ADR 0017). Read config through src/lib/env.ts." },
        { selector: "ImportExpression[source.value='next/cache']", message: unstableCacheMessage },
        { selector: "CallExpression[callee.name='require'][arguments.0.value='next/cache']", message: unstableCacheMessage },
        { selector: `Identifier[name=${SR}]`, message: serviceRoleMessage },
        { selector: `Literal[value=${SR}]`, message: serviceRoleMessage },
        { selector: `TemplateElement[value.raw=${SR}]`, message: serviceRoleMessage },
        { selector: `JSXText[value=${SR}]`, message: serviceRoleMessage },
      ],
    },
  },
  {
    files: ["src/**"],
    rules: { "no-restricted-imports": ["error", restrictedImports(false)] },
  },
  {
    files: ["src/**"],
    ignores: ["src/lib/supabase/**"],
    rules: { "no-restricted-imports": ["error", restrictedImports(true)] },
  },
]);

export default eslintConfig;
