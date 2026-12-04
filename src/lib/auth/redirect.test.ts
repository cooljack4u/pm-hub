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
    // AC3c: dot-segment normalization must not produce a protocol-relative target
    ["/.//evil.com"],
    ["/..//evil.com"],
    ["/%2e//evil.com"],
    ["/%2E//evil.com"],
    ["/%2e%2E//evil.com"],
    ["/.%2e//evil.com"],
    ["/%2E%2e/%2e/evil.com"],
    ["/a/..//evil.com/x?y#z"],
    ["/a/%2e%2E//evil.com/x?y#z"],
    ["/a/./b"],
    ["/a/../b"],
    ["/a/%2e/b"],
    ["/a/..?x=1"],
    ["/."],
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

describe("safeNextPath dot segments", () => {
  it("allows dots inside segments and in query/hash", () => {
    expect(safeNextPath("/w/acme/report.txt")).toBe("/w/acme/report.txt");
    expect(safeNextPath("/a..b/.c")).toBe("/a..b/.c");
    expect(safeNextPath("/w?x=../y#/./z")).toBe("/w?x=../y#/./z");
  });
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

describe("safeNextPath adversarial", () => {
  it.each([
    ["/%2F%2Fevil.com"], // stays an encoded path on our origin; must never decode into //
    ["/%5Cevil.com"],
    ["/w/acme?next=//evil.com"],
    ["/∕evil.com"],
    ["/／evil.com"],
  ])("never yields an off-origin or protocol-relative target: %j", (raw) => {
    const out = safeNextPath(raw);
    if (out !== null) {
      expect(out.startsWith("/")).toBe(true);
      expect(out.startsWith("//")).toBe(false);
      expect(new URL(out, "http://app.test").origin).toBe("http://app.test");
    }
  });

  it.each([["/%2f%2fevil.com"], ["/%5c/evil.com"], ["/%2F%2Fevil.com"], ["/%5Cevil.com"]])(
    "keeps %s encoded and same-origin as returned (callers must not percent-decode)",
    (raw) => {
      const out = safeNextPath(raw);
      expect(out).toBe(raw); // not decoded, not rewritten
      expect(out).not.toMatch(/^\/[\\/]/);
      const url = new URL(out!, "http://app.test");
      expect(url.origin).toBe("http://app.test");
      expect(url.host).toBe("app.test");
    },
  );

  it.each([
    [" /w/acme"],
    ["HTTPS://evil.com"],
    ["JaVaScRiPt:alert(1)"],
    ["\u0000/evil"],
    ["/\r\n/evil.com"],
    ["/\u007f/evil.com"],
    ["/auth"],
    ["/auth/confirm?x=1"],
    ["/sign-in#x"],
    ["/sign-up?next=/w"],
  ])("rejects %j", (raw) => {
    expect(safeNextPath(raw)).toBeNull();
  });

  it("normalises trailing whitespace away rather than echoing it", () => {
    expect(safeNextPath("/w/acme ")).toBe("/w/acme");
  });

  it("accepts exactly 2048 chars and rejects 2049", () => {
    expect(safeNextPath("/" + "a".repeat(2047))).not.toBeNull();
    expect(safeNextPath("/" + "a".repeat(2048))).toBeNull();
  });
});
