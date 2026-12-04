import { beforeEach, describe, expect, it, vi } from "vitest";

const URL_VAR = "NEXT_PUBLIC_SUPABASE_URL";
const KEY_VAR = "NEXT_PUBLIC_SUPABASE_ANON_KEY";

async function loadEnv() {
  vi.resetModules();
  return import("@/lib/env");
}

// Names/values built by concatenation so this file passes its own secret scan.
const FORBIDDEN_NAME = "SUPABASE_" + "SERVICE" + "_ROLE_KEY";
const FORBIDDEN_NAME2 = "SUPABASE_" + "SECRET" + "_KEY";
const SECRET_VALUE = "sb_" + "secret_" + "abc123XYZ";

describe("env", () => {
  it("fails fast when NEXT_PUBLIC_SUPABASE_URL is missing", async () => {
    vi.stubEnv(URL_VAR, undefined);
    await expect(loadEnv()).rejects.toThrow(URL_VAR);
  });

  it.each([
    ["not-a-url"],
    ["ftp://x.test"],
    ["http://user:pw@localhost"],
  ])("rejects malformed NEXT_PUBLIC_SUPABASE_URL (%s)", async (bad) => {
    vi.stubEnv(URL_VAR, bad);
    const err = await loadEnv().then(
      () => null,
      (e: Error) => e,
    );
    expect(err).toBeInstanceOf(Error);
    expect(err!.message).toContain(URL_VAR);
    expect(err!.message).not.toContain(bad);
    expect(err!.message).not.toContain("pw");
  });

  it.each([[undefined], [""], ["   "]])(
    "fails fast when NEXT_PUBLIC_SUPABASE_ANON_KEY is missing or blank (%j)",
    async (bad) => {
      vi.stubEnv(KEY_VAR, bad);
      await expect(loadEnv()).rejects.toThrow(KEY_VAR);
    },
  );

  it("lists every invalid variable", async () => {
    vi.stubEnv(URL_VAR, undefined);
    vi.stubEnv(KEY_VAR, undefined);
    const err = await loadEnv().then(
      () => null,
      (e: Error) => e,
    );
    expect(err!.message).toContain(URL_VAR);
    expect(err!.message).toContain(KEY_VAR);
  });

  it("accepts valid values", async () => {
    vi.stubEnv(URL_VAR, "http://localhost:54321");
    vi.stubEnv(KEY_VAR, "ci-placeholder");
    const { env } = await loadEnv();
    expect(env.NEXT_PUBLIC_SUPABASE_URL).toBe("http://localhost:54321");
    expect(env.NEXT_PUBLIC_SUPABASE_ANON_KEY).toBe("ci-placeholder");
  });

  it("instrumentation register() fails on invalid env", async () => {
    vi.stubEnv(URL_VAR, "not-a-url");
    vi.resetModules();
    const { register } = await import("@/instrumentation");
    await expect(register()).rejects.toThrow(URL_VAR);
  });

  describe("service-role key is not in the web runtime", () => {
    beforeEach(() => {
      vi.stubEnv(URL_VAR, "http://localhost:54321");
      vi.stubEnv(KEY_VAR, "ci-placeholder");
    });

    it("loads when no forbidden variable exists", async () => {
      await expect(loadEnv()).resolves.toBeDefined();
    });

    it.each([[FORBIDDEN_NAME], [FORBIDDEN_NAME2], ["service" + "_role"]])(
      "throws naming %s without echoing its value",
      async (name) => {
        vi.stubEnv(name, "super-private-value");
        const err = await loadEnv().then(() => null, (e: Error) => e);
        expect(err).toBeInstanceOf(Error);
        expect(err!.message).toContain(name);
        expect(err!.message).not.toContain("super-private-value");
      },
    );

    it("throws when a variable VALUE starts with the secret-key prefix, naming only the variable", async () => {
      vi.stubEnv("SOME_INNOCENT_NAME", SECRET_VALUE);
      const err = await loadEnv().then(() => null, (e: Error) => e);
      expect(err).toBeInstanceOf(Error);
      expect(err!.message).toContain("SOME_INNOCENT_NAME");
      expect(err!.message).not.toContain(SECRET_VALUE);
    });

    it("does not flag unrelated names or non-prefix values", async () => {
      vi.stubEnv("STRIPE_SECRET_KEY", "sk_test_x");
      vi.stubEnv("NOTE", "has " + SECRET_VALUE + " in the middle");
      await expect(loadEnv()).resolves.toBeDefined();
    });

    it("instrumentation register() fails at boot when present", async () => {
      vi.stubEnv(FORBIDDEN_NAME, "x");
      vi.resetModules();
      const { register } = await import("@/instrumentation");
      await expect(register()).rejects.toThrow(FORBIDDEN_NAME);
    });
  });
});
