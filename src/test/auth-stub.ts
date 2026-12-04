// Deterministic Supabase Auth HTTP fake for unit tests (not a *.test.ts file).
//
//   const stub = createAuthStub();
//   vi.stubGlobal("fetch", stub.fetch);
//
// supabase-js forwards the global fetch to auth-js, which resolves it lazily,
// so stubbing the global intercepts every auth call with no production hook.
// Handles `POST /auth/v1/token?grant_type=refresh_token` and `GET /auth/v1/user`.

export const STUB_SUPABASE_URL = "http://127.0.0.1:54321";

export type StubUser = {
  id: string;
  aud: string;
  role: string;
  email: string;
  app_metadata: Record<string, unknown>;
  user_metadata: Record<string, unknown>;
  created_at: string;
};

export type StubSession = {
  access_token: string;
  refresh_token: string;
  token_type: "bearer";
  expires_in: number;
  expires_at: number;
  user: StubUser;
};

export type StubCall = {
  method: string;
  path: string;
  search: string;
  authorization: string | null;
  body: unknown;
};

export type RefreshOutcome =
  | { kind: "session"; session: StubSession }
  | { kind: "error"; status: number; code: string; message?: string };

const b64url = (input: string): string =>
  Buffer.from(input, "utf8").toString("base64url");

const nowSec = (): number => Math.floor(Date.now() / 1000);

/** HS256-header JWT (no `kid`, so getClaims falls back to GET /auth/v1/user). */
export function makeJwt(opts: {
  sub: string;
  exp: number;
  role?: string;
  extra?: Record<string, unknown>;
}): string {
  const header = b64url(JSON.stringify({ alg: "HS256", typ: "JWT" }));
  const payload = b64url(
    JSON.stringify({
      sub: opts.sub,
      aud: "authenticated",
      role: opts.role ?? "authenticated",
      iat: opts.exp - 3600,
      exp: opts.exp,
      ...opts.extra,
    }),
  );
  return `${header}.${payload}.stub-signature`;
}

function decodeJwtPayload(token: string): { sub?: string; exp?: number } | null {
  const part = token.split(".")[1];
  if (!part) return null;
  try {
    return JSON.parse(Buffer.from(part, "base64url").toString("utf8"));
  } catch {
    return null;
  }
}

export function makeUser(userId: string, email = `${userId}@example.test`): StubUser {
  return {
    id: userId,
    aud: "authenticated",
    role: "authenticated",
    email,
    app_metadata: {},
    user_metadata: {},
    created_at: "2026-01-01T00:00:00.000Z",
  };
}

/** Builds a session. `expired: true` puts access-token expiry in the past. */
export function makeSession(opts: {
  userId: string;
  expired?: boolean;
  /** Distinguishes tokens across refreshes, e.g. "r1" vs "r2". */
  tag?: string;
}): StubSession {
  const tag = opts.tag ?? "t0";
  const expiresAt = opts.expired ? nowSec() - 3600 : nowSec() + 3600;
  return {
    access_token: makeJwt({
      sub: opts.userId,
      exp: expiresAt,
      extra: { tag },
    }),
    refresh_token: `refresh-${opts.userId}-${tag}`,
    token_type: "bearer",
    expires_in: 3600,
    expires_at: expiresAt,
    user: makeUser(opts.userId),
  };
}

/** Storage key supabase-js derives from the URL: `sb-<first host label>-auth-token`. */
export function authCookieName(supabaseUrl: string = STUB_SUPABASE_URL): string {
  return `sb-${new URL(supabaseUrl).hostname.split(".")[0]}-auth-token`;
}

/** Cookie as written by supabase-ssr (base64url encoding, unchunked). */
export function makeAuthCookie(
  session: StubSession,
  supabaseUrl: string = STUB_SUPABASE_URL,
): { name: string; value: string } {
  return {
    name: authCookieName(supabaseUrl),
    value: `base64-${b64url(JSON.stringify(session))}`,
  };
}

/** `Cookie` request-header value for the given session. */
export function makeCookieHeader(
  session: StubSession,
  supabaseUrl: string = STUB_SUPABASE_URL,
): string {
  const { name, value } = makeAuthCookie(session, supabaseUrl);
  return `${name}=${value}`;
}

/** Extracts the session from a `Set-Cookie` header/value for the auth cookie, or null. */
export function readSessionFromSetCookie(
  setCookie: string,
  supabaseUrl: string = STUB_SUPABASE_URL,
): StubSession | null {
  const prefix = `${authCookieName(supabaseUrl)}=base64-`;
  if (!setCookie.startsWith(prefix)) return null;
  const encoded = setCookie.slice(prefix.length).split(";")[0];
  return JSON.parse(Buffer.from(encoded, "base64url").toString("utf8"));
}

const json = (status: number, body: unknown): Response =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

export function createAuthStub(opts: { supabaseUrl?: string } = {}) {
  const origin = new URL(opts.supabaseUrl ?? STUB_SUPABASE_URL).origin;
  const calls: StubCall[] = [];
  const refreshOutcomes = new Map<string, RefreshOutcome>();

  /** Refresh succeeds for `refreshToken`, returning `next` (default: a fresh session for `userId`). */
  function allowRefresh(
    refreshToken: string,
    userId: string,
    next: StubSession = makeSession({ userId, tag: "refreshed" }),
  ): StubSession {
    refreshOutcomes.set(refreshToken, { kind: "session", session: next });
    return next;
  }

  /** Refresh is rejected with 400 (default `refresh_token_not_found`; use `invalid_grant` etc.). */
  function revokeRefresh(
    refreshToken: string,
    code = "refresh_token_not_found",
    status = 400,
  ): void {
    refreshOutcomes.set(refreshToken, { kind: "error", status, code });
  }

  const fetchStub = async (
    input: RequestInfo | URL,
    init?: RequestInit,
  ): Promise<Response> => {
    const request = new Request(input, init);
    const url = new URL(request.url);
    const text = request.method === "GET" ? "" : await request.text();
    let body: unknown = null;
    if (text) {
      try {
        body = JSON.parse(text);
      } catch {
        body = text;
      }
    }
    calls.push({
      method: request.method,
      path: url.pathname,
      search: url.search,
      authorization: request.headers.get("authorization"),
      body,
    });

    if (url.origin !== origin) {
      return json(500, { message: `auth-stub: unexpected origin ${url.origin}` });
    }

    if (
      request.method === "POST" &&
      url.pathname === "/auth/v1/token" &&
      url.searchParams.get("grant_type") === "refresh_token"
    ) {
      const token = (body as { refresh_token?: string } | null)?.refresh_token;
      const outcome = token ? refreshOutcomes.get(token) : undefined;
      if (!outcome) {
        return json(400, {
          code: "refresh_token_not_found",
          error_code: "refresh_token_not_found",
          msg: "Invalid Refresh Token: Refresh Token Not Found",
        });
      }
      if (outcome.kind === "error") {
        return json(outcome.status, {
          code: outcome.status,
          error_code: outcome.code,
          error: outcome.code,
          error_description: outcome.message ?? outcome.code,
          msg: outcome.message ?? outcome.code,
        });
      }
      return json(200, outcome.session);
    }

    if (request.method === "GET" && url.pathname === "/auth/v1/user") {
      const bearer = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "");
      const claims = bearer ? decodeJwtPayload(bearer) : null;
      if (!claims?.sub || !claims.exp || claims.exp <= nowSec()) {
        return json(401, {
          code: 401,
          error_code: "bad_jwt",
          msg: "invalid JWT",
        });
      }
      return json(200, makeUser(claims.sub));
    }

    return json(404, {
      message: `auth-stub: no handler for ${request.method} ${url.pathname}`,
    });
  };

  return {
    fetch: fetchStub as typeof fetch,
    calls,
    allowRefresh,
    revokeRefresh,
    refreshCalls: () =>
      calls.filter((c) => c.method === "POST" && c.path === "/auth/v1/token"),
    userCalls: () =>
      calls.filter((c) => c.method === "GET" && c.path === "/auth/v1/user"),
  };
}

export type AuthStub = ReturnType<typeof createAuthStub>;
