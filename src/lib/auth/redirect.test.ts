import { describe, expect, it } from "vitest";
import { safeNextPath, signInUrl } from "@/lib/auth/redirect";

describe("safeNextPath", () => {
  it.each([
    ["//evil.com"],
    ["https://evil.com"],
    ["/\\evil.com"],
    ["\\/evil.com"],
    ["/\t/evil.com"],
    ["/\n/evil.com"],
    ["javascript:alert(1)"],
    ["///evil.com"],
    ["http:/evil.com"],
    [""],
    [undefined],
    [null],
    [42],
    [{}],
    ["/" + "a".repeat(2048)],
    ["/sign-in?next=/x"],
    ["/sign-up"],
    ["/auth/callback"],
  ])("rejects open-redirect payloads: %j", (raw) => {
    expect(safeNextPath(raw)).toBeNull();
  });

  it.each([["/w/acme"], ["/w/acme/issues?x=1#h"], ["/"], ["/sign-in-evil"]])(
    "accepts same-origin relative paths: %s",
    (raw) => {
      expect(safeNextPath(raw)).toBe(raw);
    },
  );
});

describe("signInUrl", () => {
  const mk = (pathname: string, search = "") => ({
    nextUrl: { origin: "http://localhost:3000", pathname, search },
  });

  it("adds next with path and query", () => {
    const u = signInUrl(mk("/w/acme/issues", "?view=board"));
    expect(u.origin).toBe("http://localhost:3000");
    expect(u.pathname).toBe("/sign-in");
    expect(u.search).toBe("?next=%2Fw%2Facme%2Fissues%3Fview%3Dboard");
  });

  it("strips _rsc from next", () => {
    const u = signInUrl(mk("/w/acme", "?_rsc=abc&x=1"));
    expect(u.searchParams.get("next")).toBe("/w/acme?x=1");
  });

  it("omits next for root and unsafe candidates", () => {
    expect(signInUrl(mk("/")).searchParams.has("next")).toBe(false);
    expect(signInUrl(mk("//evil.com")).searchParams.has("next")).toBe(false);
    expect(signInUrl(mk("//evil.com")).origin).toBe("http://localhost:3000");
  });
});
