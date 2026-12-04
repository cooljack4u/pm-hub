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

  it.each([" http://localhost:54321", "http://localhost:54321 ", "http://local host:54321"])(
    "does not silently accept whitespace-polluted URL %j (rejects, or normalises to a clean URL)",
    async (bad) => {
      vi.stubEnv(URL_VAR, bad);
      vi.stubEnv(KEY_VAR, "k");
      const out = await loadEnv().then(
        (m) => ({ ok: true as const, url: m.env.NEXT_PUBLIC_SUPABASE_URL }),
        (e: Error) => ({ ok: false as const, msg: e.message }),
      );
      if (out.ok) {
        expect(out.url).toBe(out.url.trim());
        expect(out.url).not.toMatch(/\s/);
      } else {
        expect(out.msg).toContain(URL_VAR);
        expect(out.msg).not.toContain(bad.trim());
      }
    },
  );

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
    vi.stubEnv(KEY_VAR, "super-secret-key-value");
    const err = await loadEnv().then(() => null, (e: Error) => e);
    expect(err!.message).not.toContain("super-secret-key-value");
  });
});
