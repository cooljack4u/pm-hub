import { describe, expect, it } from "vitest";
import { classifyPath, hasAuthCookie, isBearerRequest } from "@/lib/auth/routes";

describe("classifyPath", () => {
  it.each([
    ["/", "public"],
    ["/sign-in", "public"],
    ["/sign-up", "public"],
    ["/.well-known/oauth-protected-resource", "public"],
    ["/api", "bearer"],
    ["/api/v1/x", "bearer"],
    ["/mcp", "bearer"],
    ["/mcp/x", "bearer"],
    ["/w", "protected"],
    ["/w/acme", "protected"],
    ["/sign-in-evil", "protected"],
    ["/apiary", "protected"],
    ["/mcpx", "protected"],
    ["/settings", "protected"],
    ["/unknown", "protected"],
  ])("classifies paths (protected by default): %s -> %s", (path, kind) => {
    expect(classifyPath(path)).toBe(kind);
  });
});

describe("isBearerRequest", () => {
  const req = (authorization?: string) => ({
    headers: new Headers(authorization ? { authorization } : {}),
  });
  it("detects Bearer credentials case-insensitively", () => {
    expect(isBearerRequest(req("Bearer abc"))).toBe(true);
    expect(isBearerRequest(req("bearer abc"))).toBe(true);
  });
  it("rejects missing, empty, and other schemes", () => {
    expect(isBearerRequest(req())).toBe(false);
    expect(isBearerRequest(req("Bearer"))).toBe(false);
    expect(isBearerRequest(req("Bearer "))).toBe(false);
    expect(isBearerRequest(req("Basic abc"))).toBe(false);
  });
});

describe("hasAuthCookie", () => {
  const req = (...names: string[]) => ({
    cookies: { getAll: () => names.map((name) => ({ name, value: "v" })) },
  });
  it("matches sb-<ref>-auth-token and chunked variants", () => {
    expect(hasAuthCookie(req("sb-abc-auth-token"))).toBe(true);
    expect(hasAuthCookie(req("sb-abc-auth-token.0"))).toBe(true);
    expect(hasAuthCookie(req("x", "sb-127-auth-token.12"))).toBe(true);
  });
  it("ignores code-verifier and unrelated cookies", () => {
    expect(hasAuthCookie(req())).toBe(false);
    expect(hasAuthCookie(req("sb-abc-auth-token-code-verifier"))).toBe(false);
    expect(hasAuthCookie(req("session", "sb-abc-auth-token.x"))).toBe(false);
  });
});
