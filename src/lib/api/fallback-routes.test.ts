import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { ApiErrorSchema } from "@/lib/api/errors";
import { createAuthStub, makeCookieHeader, makeSession } from "@/test/auth-stub";

const getSessionClaims = vi.fn();
vi.mock("@/lib/auth/session", () => ({
  getSessionClaims: () => getSessionClaims(),
}));

import * as apiRoute from "../../app/api/[...path]/route";
import * as mcpRoute from "../../app/mcp/[[...path]]/route";

type Handler = (request: NextRequest) => Promise<Response>;

const targets: { name: string; url: string; methods: [string, Handler][] }[] = [
  {
    name: "api",
    url: "http://localhost:3000/api/v1/issues",
    methods: (["GET", "POST", "PUT", "PATCH", "DELETE"] as const).map((m) => [
      m,
      apiRoute[m] as Handler,
    ]),
  },
  {
    name: "mcp",
    url: "http://localhost:3000/mcp",
    methods: (["GET", "POST", "DELETE"] as const).map((m) => [
      m,
      mcpRoute[m] as Handler,
    ]),
  },
];

const cases = targets.flatMap((t) =>
  t.methods.map(([method, handler]) => ({
    label: `${t.name} ${method}`,
    url: t.url,
    method,
    handler,
  })),
);

const cookieHeader = makeCookieHeader(makeSession({ userId: "user-a" }));

async function expectJson(
  res: Response,
  status: number,
  code: string,
): Promise<void> {
  expect(res.status).toBe(status);
  expect(res.headers.get("content-type")).toContain("application/json");
  const text = await res.text();
  expect(text).not.toContain("<html");
  const parsed = ApiErrorSchema.parse(JSON.parse(text));
  expect(parsed.error.code).toBe(code);
}

describe("api/mcp fallback handlers", () => {
  beforeEach(() => {
    getSessionClaims.mockReset();
    getSessionClaims.mockResolvedValue(null);
    vi.stubGlobal("fetch", createAuthStub().fetch);
  });

  it.each(cases)(
    "bearer token gets JSON 401 invalid_token ($label)",
    async ({ url, method, handler }) => {
      const res = await handler(
        new NextRequest(url, {
          method,
          headers: { authorization: "Bearer abc" },
        }),
      );
      await expectJson(res, 401, "invalid_token");
      expect(res.headers.get("www-authenticate")).toBe(
        'Bearer error="invalid_token"',
      );
    },
  );

  it.each(cases)(
    "no credentials → 401 ($label)",
    async ({ url, method, handler }) => {
      const res = await handler(new NextRequest(url, { method }));
      await expectJson(res, 401, "unauthorized");
      expect(res.headers.get("www-authenticate")).toBe("Bearer");
      expect(getSessionClaims).not.toHaveBeenCalled();
    },
  );

  it.each(cases)(
    "cookie session → 404 ($label)",
    async ({ url, method, handler }) => {
      getSessionClaims.mockResolvedValue({ sub: "user-a" });
      const res = await handler(
        new NextRequest(url, { method, headers: { cookie: cookieHeader } }),
      );
      await expectJson(res, 404, "not_found");
    },
  );

  it("cookie present but session invalid → 401 unauthorized", async () => {
    const res = await apiRoute.GET(
      new NextRequest(targets[0].url, { headers: { cookie: cookieHeader } }),
    );
    await expectJson(res, 401, "unauthorized");
  });

  it.each(cases)(
    "bearer wins over cookie ($label)",
    async ({ url, method, handler }) => {
      getSessionClaims.mockResolvedValue({ sub: "user-a" });
      const res = await handler(
        new NextRequest(url, {
          method,
          headers: { cookie: cookieHeader, authorization: "Bearer abc" },
        }),
      );
      await expectJson(res, 401, "invalid_token");
      expect(getSessionClaims).not.toHaveBeenCalled();
    },
  );

  it.each(["Basic dXNlcjpwYXNz", "Token abc", "Bearer", "Bearer   "])(
    "non-bearer Authorization %j → plain 401, cookies ignored",
    async (authorization) => {
      getSessionClaims.mockResolvedValue({ sub: "user-a" });
      const res = await apiRoute.GET(
        new NextRequest(targets[0].url, {
          headers: { cookie: cookieHeader, authorization },
        }),
      );
      await expectJson(res, 401, "unauthorized");
      expect(res.headers.get("www-authenticate")).toBe("Bearer");
      expect(getSessionClaims).not.toHaveBeenCalled();
    },
  );

  it.each(cases)(
    "responses are no-store ($label)",
    async ({ url, method, handler }) => {
      const variants: Record<string, string>[] = [
        {},
        { authorization: "Bearer abc" },
        { cookie: cookieHeader },
      ];
      for (const headers of variants) {
        const res = await handler(new NextRequest(url, { method, headers }));
        expect(res.headers.get("cache-control")).toBe("no-store");
      }
    },
  );
});
