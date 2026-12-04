import { describe, expect, it, vi } from "vitest";

const URL_VAR = "NEXT_PUBLIC_SUPABASE_URL";
const KEY_VAR = "NEXT_PUBLIC_SUPABASE_ANON_KEY";

async function loadEnv() {
  vi.resetModules();
  return import("@/lib/env");
}

describe("env edge cases", () => {
  it("accepts a trailing slash and the client still builds", async () => {
    vi.stubEnv(URL_VAR, "http://localhost:54321/");
    vi.stubEnv(KEY_VAR, "k");
    const { env } = await loadEnv();
    expect(new URL(env.NEXT_PUBLIC_SUPABASE_URL).origin).toBe("http://localhost:54321");
  });

  // Leading/trailing whitespace is accepted and normalised away (zod's URL
  // parsing trims it); the exposed value is always a clean URL.
  it.each([" http://localhost:54321", "http://localhost:54321 "])(
    "accepts whitespace-padded URL %j and exposes the trimmed value",
    async (padded) => {
      vi.stubEnv(URL_VAR, padded);
      vi.stubEnv(KEY_VAR, "k");
      const { env } = await loadEnv();
      expect(env.NEXT_PUBLIC_SUPABASE_URL).toBe("http://localhost:54321");
    },
  );

  it("rejects a URL with interior whitespace, naming only the variable", async () => {
    vi.stubEnv(URL_VAR, "http://local host:54321");
    vi.stubEnv(KEY_VAR, "k");
    const err = await loadEnv().then(() => null, (e: Error) => e);
    expect(err?.message).toContain(URL_VAR);
    expect(err?.message).not.toContain("local host");
  });

  it.each(["http://localhost:54321?x=1", "http://localhost:54321#f"])(
    "rejects query/fragment in URL %s",
    async (bad) => {
      vi.stubEnv(URL_VAR, bad);
      vi.stubEnv(KEY_VAR, "k");
      await expect(loadEnv()).rejects.toThrow(URL_VAR);
    },
  );

  it("trims the anon key", async () => {
    vi.stubEnv(URL_VAR, "http://localhost:54321");
    vi.stubEnv(KEY_VAR, "  abc  ");
    const { env } = await loadEnv();
    expect(env.NEXT_PUBLIC_SUPABASE_ANON_KEY).toBe("abc");
  });

  it("never echoes the anon key value in errors", async () => {
    vi.stubEnv(URL_VAR, "nope");
    vi.stubEnv(KEY_VAR, "super-private-value");
    const err = await loadEnv().then(() => null, (e: Error) => e);
    expect(err!.message).not.toContain("super-private-value");
  });
});
