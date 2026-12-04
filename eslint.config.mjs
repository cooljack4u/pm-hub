import { readFileSync } from "node:fs";
import { defineConfig, globalIgnores } from "eslint/config";
import nextVitals from "eslint-config-next/core-web-vitals";
import nextTs from "eslint-config-next/typescript";

// Single source of truth shared with src/lib/security/boundaries.test.ts (ADR 0017, D8).
const allowlists = JSON.parse(
  readFileSync(new URL("./config/security-allowlists.json", import.meta.url), "utf8"),
);

const SR = "/service_?role/i";
const serviceRoleMessage =
  "Service-role references are forbidden in src/ (ADR 0002, ADR 0017). Use the user-scoped client; exceptions need an ADR and an entry in config/security-allowlists.json.";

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
        { selector: `Identifier[name=${SR}]`, message: serviceRoleMessage },
        { selector: `Literal[value=${SR}]`, message: serviceRoleMessage },
        { selector: `TemplateElement[value.raw=${SR}]`, message: serviceRoleMessage },
        { selector: `JSXText[value=${SR}]`, message: serviceRoleMessage },
      ],
      "no-restricted-imports": [
        "error",
        {
          paths: [
            {
              name: "next/cache",
              importNames: ["unstable_cache"],
              message:
                "unstable_cache is banned (ADR 0017): shared caches must never hold session data. Use 'use cache' on session-free functions.",
            },
          ],
        },
      ],
    },
  },
]);

export default eslintConfig;
