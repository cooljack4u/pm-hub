import { describe, expect, it } from "vitest";
import { ESLint } from "eslint";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";

// ADR 0017 / spec #13: static guards for the service-role ban, shared-cache
// isolation, and the "no DB in the proxy" rule. Needles are built by
// concatenation so this file passes its own scan.

const ROOT = path.resolve(__dirname, "../../..");
const SRC = path.join(ROOT, "src");
const ALLOWLIST_PATH = path.join(ROOT, "config/security-allowlists.json");

const NEEDLE = "service" + "_" + "role";
const NEEDLE_UPPER = NEEDLE.toUpperCase();
const SK_NEEDLE = "SUPABASE_" + "SECRET" + "_KEY";
const SB_NEEDLE = "sb_" + "secret_" + "abc";
// service-role OR Supabase secret API keys
const SECRET_RE = new RegExp(
  `${NEEDLE.replace("_", "_?")}|${"supabase"}_?${"secret"}|${"sb_"}${"secret_"}`,
  "i",
);
const DISABLE = "eslint-" + "disable";

const SR_KEY = "service" + "Role";
type Allowlists = Record<string, string[]>;

function readAllowlists(): Allowlists {
  return JSON.parse(readFileSync(ALLOWLIST_PATH, "utf8")) as Allowlists;
}

function walk(dir: string): string[] {
  const out: string[] = [];
  for (const name of readdirSync(dir)) {
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) out.push(...walk(full));
    else out.push(full);
  }
  return out;
}

const rel = (abs: string) => path.relative(ROOT, abs).split(path.sep).join("/");

// ---- service-role scan ------------------------------------------------------

type Finding = { line: number; reason: string };

/** Detects service-role references and any lint-disable comment that could hide one. */
function scanSecretRefs(text: string): Finding[] {
  const findings: Finding[] = [];
  const disableRe = new RegExp(
    `${DISABLE}(?:-next-line|-line)?(?![\\w-])([^\\n]*)`,
    "g",
  );
  text.split("\n").forEach((lineText, i) => {
    if (SECRET_RE.test(lineText)) {
      findings.push({ line: i + 1, reason: "service-role reference" });
    }
    for (const m of lineText.matchAll(disableRe)) {
      const rules = m[1].replace(/\*\/.*$/, "").split("--")[0].trim();
      // A blanket disable (no rule list) also silences no-restricted-syntax.
      if (rules === "" || /no-restricted-syntax/.test(rules)) {
        findings.push({ line: i + 1, reason: "disables no-restricted-syntax" });
      }
    }
  });
  return findings;
}

// ---- 'use cache' scan -------------------------------------------------------

const FORBIDDEN_EXACT = new Set([
  "next/headers",
  "@/lib/auth/session",
  "@/lib/api/principal",
]);
const FORBIDDEN_PREFIX = ["@supabase/", "@/lib/supabase/"];

function isForbiddenSpecifier(spec: string): boolean {
  return (
    FORBIDDEN_EXACT.has(spec) ||
    FORBIDDEN_PREFIX.some((p) => spec === p.slice(0, -1) || spec.startsWith(p))
  );
}

function importSpecifiers(text: string, fileAbs: string): string[] {
  const specs = new Set<string>();
  const patterns = [
    /\bfrom\s*["']([^"']+)["']/g,
    /\bimport\s*["']([^"']+)["']/g,
    /\bimport\s*\(\s*["']([^"']+)["']\s*\)/g,
    /\brequire\s*\(\s*["']([^"']+)["']\s*\)/g,
  ];
  for (const re of patterns) {
    for (const m of text.matchAll(re)) {
      let spec = m[1];
      if (spec.startsWith(".")) {
        const abs = path.resolve(path.dirname(fileAbs), spec);
        spec = "@/" + path.relative(SRC, abs).split(path.sep).join("/");
      }
      specs.add(spec);
    }
  }
  return [...specs];
}

/** Shared-cache directives: 'use cache' and 'use cache: remote' (any non-private variant). */
function hasSharedCacheDirective(text: string): boolean {
  const re = /^[ \t]*["']use cache(?::[ \t]*([\w-]+))?["']/gm;
  for (const m of text.matchAll(re)) {
    if (m[1] !== "private") return true;
  }
  return false;
}

function sharedCacheViolations(text: string, fileAbs: string): string[] {
  if (!hasSharedCacheDirective(text)) return [];
  return importSpecifiers(text, fileAbs).filter(isForbiddenSpecifier);
}

// ---- tests ------------------------------------------------------------------

describe("service-role guard", () => {
  it("allow-list file is well-formed", () => {
    const lists = readAllowlists();
    expect(Array.isArray(lists[SR_KEY])).toBe(true);
    expect(Array.isArray(lists.jwtMinting)).toBe(true);
    for (const p of [...lists[SR_KEY], ...lists.jwtMinting]) {
      expect(typeof p).toBe("string");
      expect(existsSync(path.join(ROOT, p)), `${p} must exist`).toBe(true);
    }
  });

  it("scan detector catches planted violations (self-check)", () => {
    expect(scanSecretRefs(`const k = process.env.${NEEDLE_UPPER}_KEY;`)).toHaveLength(1);
    expect(scanSecretRefs(`const ${NEEDLE}Client = 1;`)).toHaveLength(1);
    expect(scanSecretRefs("const ok = 'service role in prose';")).toHaveLength(0);
    expect(scanSecretRefs(`const k = process.env.${SK_NEEDLE};`)).toHaveLength(1);
    expect(scanSecretRefs(`const k = "${SB_NEEDLE}";`)).toHaveLength(1);
    expect(scanSecretRefs(`const k = process.env.STRIPE_SECRET_KEY;`)).toHaveLength(0);
    expect(scanSecretRefs(`function hook(secretKey: string) {}`)).toHaveLength(0);
    expect(scanSecretRefs(`// ${DISABLE}-next-line no-restricted-syntax`)).toHaveLength(1);
    expect(scanSecretRefs(`/* ${DISABLE} */`)).toHaveLength(1);
    expect(scanSecretRefs(`// ${DISABLE}-next-line @typescript-eslint/no-explicit-any`)).toHaveLength(0);
  });

  it("no service-role reference outside the allow-list", () => {
    const allowed = new Set(readAllowlists()[SR_KEY]);
    const files = [...walk(SRC), path.join(ROOT, "next.config.ts")].filter((f) =>
      existsSync(f),
    );
    expect(files.length).toBeGreaterThan(5);
    const violations: string[] = [];
    for (const file of files) {
      if (allowed.has(rel(file))) continue;
      for (const f of scanSecretRefs(readFileSync(file, "utf8"))) {
        violations.push(`${rel(file)}:${f.line} ${f.reason}`);
      }
    }
    expect(violations).toEqual([]);
  });

  describe("lint", () => {
    const eslint = new ESLint({ cwd: ROOT });
    async function ruleIds(code: string, file = "src/app/leak.ts"): Promise<string[]> {
      const [res] = await eslint.lintText(code, {
        filePath: path.join(ROOT, file),
      });
      return res.messages.map((m) => m.ruleId ?? "parse-error");
    }

    it("lint rejects service-role references in src", async () => {
      const cases = [
        `export const a = process.env.${NEEDLE_UPPER}_KEY;`,
        `export const b = process.env["${NEEDLE_UPPER}_KEY"];`,
        `export const c = \`x-\${1}-${NEEDLE}-y\`;`,
        `export const d = \`${NEEDLE}\`;`,
        `export const ${NEEDLE}Client = 1;`,
        `export const e = process.env.${SK_NEEDLE};`,
        `export const f = "${SB_NEEDLE}";`,
        `export const g = process.env.SUPABASE_${"SECRET"}_KEY;`,
        `export const h = "sb_${"secret"}_";`,
      ];
      for (const code of cases) {
        expect(await ruleIds(code), code).toContain("no-restricted-syntax");
      }
      expect(await ruleIds("export const fine = process.env.NODE_ENV;")).toEqual([]);
    }, 30_000);

    it("lint allows unrelated secret-key names (Stripe, webhook params)", async () => {
      expect(await ruleIds("export const a = process.env.STRIPE_SECRET_KEY;")).toEqual([]);
      expect(
        await ruleIds("export function verify(secretKey: string) { return secretKey.length; }"),
      ).toEqual([]);
    }, 30_000);

    it("lint bans computed process.env access in src", async () => {
      const bad = [
        `export const a = process.env["SUPABASE_SERVICE" + "_ROLE_KEY"];`,
        `const k = "X" + "Y";\nexport const b = process.env[k];`,
        `export const c = process["env"][String(1)];`.replace('process["env"]', "process.env"),
      ];
      for (const code of bad) {
        expect(await ruleIds(code), code).toContain("no-restricted-syntax");
      }
      expect(await ruleIds("export const ok = process.env.NODE_ENV;")).toEqual([]);
      expect(await ruleIds("export const ok = { ...process.env };")).toEqual([]);
    }, 30_000);

    it("lint bans Supabase client factories outside src/lib/supabase", async () => {
      const bad = [
        `import { createClient } from "@supabase/supabase-js";\nexport const x = createClient;`,
        `import { createServerClient } from "@supabase/ssr";\nexport const x = createServerClient;`,
        `import { createBrowserClient } from "@supabase/ssr";\nexport const x = createBrowserClient;`,
      ];
      for (const code of bad) {
        expect(await ruleIds(code), code).toContain("no-restricted-imports");
      }
      // allowed inside the wrapper directory
      expect(await ruleIds(bad[0], "src/lib/supabase/x.ts")).toEqual([]);
      // unrelated imports from the same packages are fine; local createClient is fine
      expect(
        await ruleIds(`import type { SupabaseClient } from "@supabase/supabase-js";\nexport type T = SupabaseClient;`),
      ).toEqual([]);
      expect(
        await ruleIds(`import { createClient } from "@/lib/supabase/server";\nexport const x = createClient;`),
      ).toEqual([]);
      // unstable_cache ban still applies in the wrapper directory
      expect(
        await ruleIds(`import { unstable_cache } from "next/cache";\nexport const x = unstable_cache;`, "src/lib/supabase/x.ts"),
      ).toContain("no-restricted-imports");
    }, 30_000);

    it("lint bans unstable_cache via dynamic import", async () => {
      const bad = [
        `export async function f() { const { unstable_cache } = await import("next/cache"); return unstable_cache; }`,
        `export async function f() { return (await import("next/cache")).unstable_cache; }`,
        `export const x = require("next/cache");`,
      ];
      for (const code of bad) {
        expect(await ruleIds(code), code).toContain("no-restricted-syntax");
      }
    }, 30_000);

    it("lint bans unstable_cache", async () => {
      expect(
        await ruleIds(`import { unstable_cache } from "next/cache";\nexport const x = unstable_cache;`),
      ).toContain("no-restricted-imports");
      expect(
        await ruleIds(`import { revalidatePath } from "next/cache";\nexport const x = revalidatePath;`),
      ).toEqual([]);
    }, 30_000);
  });
});

describe("shared-cache isolation", () => {
  it("detector flags planted fixtures and spares private caches (self-check)", () => {
    const f = path.join(SRC, "app/fixture.ts");
    const bad = (directive: string, imp: string) =>
      sharedCacheViolations(`${directive}\nimport ${imp};\nexport async function g() {}\n`, f);

    expect(bad(`"use cache"`, `{ cookies } from "next/headers"`)).toEqual(["next/headers"]);
    expect(bad(`'use cache: remote'`, `{ createClient } from "@/lib/supabase/server"`)).toEqual([
      "@/lib/supabase/server",
    ]);
    expect(bad(`"use cache"`, `{ x } from "@supabase/ssr"`)).toHaveLength(1);
    expect(bad(`"use cache"`, `{ x } from "@/lib/auth/session"`)).toHaveLength(1);
    expect(bad(`"use cache"`, `{ x } from "@/lib/api/principal"`)).toHaveLength(1);
    expect(bad(`"use cache"`, `{ x } from "../lib/auth/session"`)).toHaveLength(1);
    expect(bad(`"use cache"`, `{ x } from "@/lib/env"`)).toEqual([]);
    // function-level directive
    expect(
      sharedCacheViolations(
        `import { cookies } from "next/headers";\nexport async function g() {\n  "use cache";\n}\n`,
        f,
      ),
    ).toEqual(["next/headers"]);
    // private caches are allowed (ADR 0017)
    expect(bad(`'use cache: private'`, `{ cookies } from "next/headers"`)).toEqual([]);
    // no directive at all
    expect(
      sharedCacheViolations(`import { cookies } from "next/headers";\n`, f),
    ).toEqual([]);
  });

  it("shared caches never touch the session", () => {
    const violations: string[] = [];
    for (const file of walk(SRC)) {
      if (!/\.(?:[cm]?[jt]sx?)$/.test(file)) continue;
      const bad = sharedCacheViolations(readFileSync(file, "utf8"), file);
      if (bad.length) violations.push(`${rel(file)} imports ${bad.join(", ")}`);
    }
    expect(violations).toEqual([]);
  });
});

describe("proxy boundary", () => {
  const PROXY_FILES = ["src/proxy.ts", "src/lib/supabase/proxy.ts"];
  const DB_CALLS = /\.(?:from|rpc|schema|channel)\s*\(|\.(?:storage|functions)\b/;
  const FORBIDDEN_PROXY_IMPORTS = new Set([
    "@/lib/supabase/server",
    "next/headers",
    "@/lib/auth/session",
    "@/lib/api/principal",
  ]);
  const IDENTITY_HEADER =
    /["']x-(?:user|uid|auth|principal|tenant|workspace|identity|session)[\w-]*["']/i;

  function proxyViolations(text: string, fileAbs: string): string[] {
    const out: string[] = [];
    if (DB_CALLS.test(text)) out.push("database call");
    for (const s of importSpecifiers(text, fileAbs)) {
      if (FORBIDDEN_PROXY_IMPORTS.has(s)) out.push(`imports ${s}`);
    }
    if (IDENTITY_HEADER.test(text)) out.push("identity header");
    return out;
  }

  it("detector flags planted fixtures (self-check)", () => {
    const f = path.join(SRC, "proxy.ts");
    expect(proxyViolations(`await supabase.from("t").select();`, f)).toContain("database call");
    expect(proxyViolations(`await supabase.rpc("fn");`, f)).toContain("database call");
    expect(proxyViolations(`supabase.storage.from("b");`, f)).toContain("database call");
    expect(proxyViolations(`import { cookies } from "next/headers";`, f)).toContain(
      "imports next/headers",
    );
    expect(proxyViolations(`import { createClient } from "./lib/supabase/server";`, f)).toContain(
      "imports @/lib/supabase/server",
    );
    expect(proxyViolations(`res.headers.set("x-user-id", id);`, f)).toContain("identity header");
    expect(proxyViolations(`res.headers.set("cache-control", "no-store");`, f)).toEqual([]);
  });

  it("proxy never queries the database or forwards identity", () => {
    const violations: string[] = [];
    for (const p of PROXY_FILES) {
      const abs = path.join(ROOT, p);
      expect(existsSync(abs), `${p} must exist`).toBe(true);
      for (const v of proxyViolations(readFileSync(abs, "utf8"), abs)) {
        violations.push(`${p}: ${v}`);
      }
    }
    expect(violations).toEqual([]);
  });
});
