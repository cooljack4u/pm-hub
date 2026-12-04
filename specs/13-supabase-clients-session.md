# #13: MVP-01: Supabase clients and session refresh via proxy.ts

- Issue: https://github.com/cooljack4u/pm-hub/issues/13 (epic #8, milestone M1)
- Status: Approved (Gate 1 waived by the human, 2026-12-04, "/ship 13 skip gate 1")
- Owner (orchestrator session): 2026-12-04
- ADR: [0017](../docs/adr/0017-request-auth-boundary.md) (request-auth boundary: proxy, clients, protected-by-default routing, service-role guard)
- Size: S. All tasks are `backend-engineer`. No migrations and no `supabase/` changes.

## Objective

Lay down the request-auth plumbing that every later story builds on:

1. A zod-validated env module that fails fast and names the bad variable.
2. Three Supabase client factories: server (cookie session, `server-only`),
   browser, and proxy. All of them are user-scoped, and the service role is
   unreachable.
3. `src/proxy.ts`, which refreshes the Supabase session on every matched
   request. It redirects anonymous browser traffic in the authenticated area to
   `/sign-in?next=…`, with `next` restricted to same-origin relative paths. It
   never redirects the bearer-capable API/MCP prefixes, which get JSON 401s from
   their handlers.
4. Guards that keep this true later: a lint rule plus a test that fail on any
   service-role reference in `src/`, a static test that keeps session reads out
   of shared caches, and a static test that keeps DB calls out of the proxy.

No sign-in UI, no `/w` pages, no tenant data.

### Starting state (verified)
- `src/` has only create-next-app boilerplate (`app/layout.tsx`, `app/page.tsx`,
  `app/globals.css`). There is no `src/lib` and no proxy.
- Installed: next 16.5.0 (`cacheComponents: true`, `partialPrefetching: true`),
  react 19.3.1, @supabase/ssr 0.12.7, @supabase/supabase-js 2.120.0, zod 4.6.7,
  vitest 5.1.2 (node env, `src/**/*.test.ts(x)`, alias `@` → `src`), eslint 10.16
  flat config. Not installed: `server-only`, Playwright, jsdom.
- CI `npm test` runs with **no** env vars. CI `npm run build` sets only
  `NEXT_PUBLIC_SUPABASE_URL=http://localhost:54321` and
  `NEXT_PUBLIC_SUPABASE_ANON_KEY=ci-placeholder`.
- Library facts this design relies on, all read from `node_modules`:
  - `createServerClient` forces `autoRefreshToken: false` and `persistSession: true`.
    Through `onAuthStateChange`, it calls `setAll(cookies, headers)` on
    `TOKEN_REFRESHED` and `SIGNED_OUT`. On the first write per client, `headers`
    carries `Cache-Control: private, no-cache, no-store, must-revalidate, max-age=0`,
    `Expires: 0`, and `Pragma: no-cache`. That is why the library requires one
    client per request.
  - Default cookie options are `path=/`, `SameSite=Lax`, `httpOnly=false`, and
    `maxAge=400d`. `Secure` is not set by default.
  - supabase-js forwards `global.fetch` to the auth client. When no fetch is
    given, auth-js resolves `fetch` lazily at call time
    (`(...a) => fetch(...a)`), so `vi.stubGlobal('fetch', …)` intercepts auth
    calls without a test-only parameter in production code.
  - A refresh that fails with a non-retryable `AuthError` (for example 400
    `refresh_token_not_found`) while the access token is expired calls
    `_removeSession()`. That emits `SIGNED_OUT`, and `setAll` then writes
    cookie removals. Retryable errors (network, 5xx) keep the session.
  - `getClaims()` with an `HS*`-alg or `kid`-less token falls back to
    `getUser(token)` (`GET /auth/v1/user`). With an asymmetric `kid` it fetches
    `/auth/v1/.well-known/jwks.json`.
  - `next/experimental/testing/server` exports `unstable_doesMiddlewareMatch`
    (it works with proxy `config`) and `getRedirectUrl`.
  - Next docs: proxy runs on the Node runtime and the `runtime` export throws.
    Proxy should do optimistic checks only. Server Functions on excluded matcher
    paths skip proxy. `'use cache'` cannot read `cookies()`.
    `'use cache: private'` is never stored across requests in production.
    Next.js handles `server-only` internally at build time.

## Decisions (made by the architect, Gate 1 waived)

| # | Decision | Rationale |
|---|---|---|
| D1 | **Protected by default.** Every proxy-matched path is in the authenticated area unless it is listed as public or bearer-capable. Public: exactly `/`, `/sign-in`, `/sign-up`, and the prefix `/.well-known/`. Bearer-capable: `/api` and `/api/*`, `/mcp` and `/mcp/*`. | A new page is protected unless someone opts it out, which is the safe failure mode. `/` stays public because it is the landing page. `/sign-up` is reserved for MVP-02 so that story does not have to edit the proxy. `/.well-known/` is needed for MCP OAuth discovery later (INT-03). |
| D2 | **Matcher excludes** `_next/`, `__nextjs_`, `auth/` (auth callback and confirm routes, MVP-02), `favicon.ico`, `robots.txt`, `sitemap.xml`, and the explicit list of top-level files in `/public`. Extension-based exclusion is not used: dotted dynamic paths such as `/w/acme/report.txt` or `/api/x.js` stay matched. | This is required by the issue test notes. The callback routes exchange codes themselves and must not be redirected mid-flow. |
| D3 | `/sign-in` and `/sign-up` **are matched** (the session is refreshed there) but are **never redirected** by the proxy. | This fixes the revoked-token case without a loop: the request to `/sign-in` clears the dead cookies and renders. |
| D4 | The proxy **skips Supabase entirely** when the request has no `sb-*-auth-token` cookie, and when a bearer-capable path carries `Authorization: Bearer …`. | There is nothing to refresh in either case, so these requests make no network call. Bearer requests are agent traffic, and the proxy must not mint or mutate browser cookies for them. |
| D5 | Identity is **never** passed from the proxy to the app by header. Server code re-derives it with `getClaims()` through the DAL. | Proxy checks are optimistic (Next docs), and a trusted header would be spoofable on any path the matcher excludes. |
| D6 | **API/MCP fallback handlers.** `src/app/api/[...path]/route.ts` and `src/app/mcp/[[...path]]/route.ts` return JSON errors for every method. A bearer request gets 401 `invalid_token`. A request with no credentials gets 401 `unauthorized`. A valid cookie session gets 404 `not_found`. | AC6 needs a handler that answers JSON rather than the HTML 404. Static routes added later take precedence over `api/[...path]`. INT-06a deletes `mcp/[[...path]]` when it adds `mcp/route.ts`, because they conflict. |
| D7 | **Bearer tokens fail closed** until INT-01b: `resolveApiPrincipal` returns `unverified_bearer`, and the handler answers 401. When an `Authorization` header is present it is authoritative and any cookie is ignored. | There is no verifier yet. Precedence makes behavior deterministic, and agents never ride a browser cookie. |
| D8 | **Service-role allow-list is empty.** The env schema does **not** declare `SUPABASE_SERVICE_ROLE_KEY`. Both an ESLint `no-restricted-syntax` rule and a vitest text scan forbid `/service_?role/i` anywhere in `src/`, except files listed in `config/security-allowlists.json` (`serviceRole: []`, `jwtMinting: []`). | ADR 0013 does not exist, so nothing is allowed. The lint rule satisfies "when `npm run lint` runs". The text scan also catches `eslint-disable` comments and non-JS files. One JSON file feeds both checks, so they cannot drift. The pattern does not match the prose "service role" or "service-role" in comments. |
| D9 | **Cache isolation by construction (AC5).** The only way to get a user is through request-time getters: `src/lib/supabase/server.ts` (`cookies()`) and `src/lib/auth/session.ts` (React `cache()`, which is per request). No file containing a `'use cache'` or `'use cache: remote'` directive may import `next/headers`, `@supabase/*`, `@/lib/supabase/*`, `@/lib/auth/session`, or `@/lib/api/principal`. A vitest static scan enforces this. `unstable_cache` is banned by lint. `'use cache: private'` stays allowed but is unused in this story. | Shared caches can only hold data computed without a session. A plain `'use cache'` function cannot build a user-scoped client because it cannot read cookies (Next throws), and it cannot accept one as an argument because the client is not serializable. |
| D10 | **AC5 runtime check:** a vitest test simulates two sequential requests from different users through the real DAL and server factory, with `next/headers` mocked per request and Supabase Auth stubbed. It proves each request gets its own client and its own user. **No build-and-serve test in this story.** | `next build` plus `next start` plus a stub auth server inside vitest costs 60 s or more per run and adds flakiness to `npm test`. The framework guarantee (no cookies inside `'use cache'`) is enforced by Next at runtime, and our side of it is enforced statically. A two-user browser smoke test is added as a follow-up (see Risks R2). |
| D11 | Auth cookies: library defaults, plus `secure: true` when `NODE_ENV === 'production'`. One shared `authCookieOptions` is used by all three factories. `httpOnly` stays `false`. | The browser client must be able to read the session (supabase-ssr design), and the options must match across factories. `Secure` only in production keeps `http://localhost` dev working in Safari. |
| D12 | Env: `src/lib/env.ts` validates **public** variables only, parsed eagerly at module load. Each variable is referenced literally (`process.env.NEXT_PUBLIC_…`) so Next inlines it into client bundles. Errors list variable names and zod messages, never values. `src/instrumentation.ts` imports it so `next start`/`next dev` fail at boot; the service-role/secret-key scan (`src/lib/env.server.ts`, empty values ignored) runs from `register()` on the Node runtime only. Future server-only variables go in `src/lib/env.server.ts` (`import 'server-only'`), not added now. | This meets AC1's "app starts" and "module loads" conditions. It also makes it impossible to ship a server secret in the shared module. |
| D13 | **No `Database` generic yet.** The factories return `SupabaseClient` with the default schema typing. A `SupabaseUserClient` type alias is exported so MVP-03 can swap in generated types without touching call sites. | There is no type generator in the repo today, and hand-written types for the whole schema would be large and quickly stale. |
| D14 | Add the `server-only` dependency (approved by the orchestrator). Vitest aliases `server-only` to an empty module. Modules imported by `src/proxy.ts` do **not** import `server-only`. | The package's default entry throws outside the `react-server` condition, and vitest does not use that condition. Keeping the proxy's import graph free of it avoids depending on undocumented bundling of `server-only` in the proxy layer. |
| D15 | Bearer requests that reach the proxy with no cookie get `NextResponse.next()` with no Supabase call. An anonymous `/api` request also passes through, and the handler returns the 401. | The proxy never produces HTML or redirects for these prefixes, which is what AC6 requires. |
| D16 | The proxy fails closed on auth outages. If `getClaims()` returns a retryable error (network or 5xx) on a protected path, the proxy redirects to sign-in and **keeps** the cookies, because the library preserves them. | This is conservative. The loop-free contract for MVP-02 is that `/sign-in` must decide "signed in" only from `getClaims()`, never from cookie presence. |

## Acceptance criteria → tests

Test files (all vitest; `npm test`):
- `src/lib/env.test.ts`
- `src/lib/auth/redirect.test.ts`
- `src/lib/auth/routes.test.ts`
- `src/proxy.test.ts`
- `src/lib/auth/session.test.ts`
- `src/lib/api/fallback-routes.test.ts`
- `src/lib/supabase/client.test.ts`
- `src/lib/security/boundaries.test.ts`

The auth stub is `src/test/auth-stub.ts`. It is a `fetch` fake for
`POST /auth/v1/token?grant_type=refresh_token` and `GET /auth/v1/user`, plus
helpers that build `sb-<ref>-auth-token` cookie values
(`'base64-' + base64url(JSON session)`) with HS256-header JWTs whose `exp` is
past or future.

| AC | Check (binary) | Test |
|---|---|---|
| AC1a | Importing `@/lib/env` with `NEXT_PUBLIC_SUPABASE_URL` unset rejects, and the message contains `NEXT_PUBLIC_SUPABASE_URL`. | `env.test.ts` › `fails fast when NEXT_PUBLIC_SUPABASE_URL is missing` |
| AC1b | `NEXT_PUBLIC_SUPABASE_URL` set to `not-a-url`, `ftp://x.test`, or `http://user:pw@localhost` (each case separately) rejects, naming the variable. The message does not contain the bad value. | `env.test.ts` › `rejects malformed NEXT_PUBLIC_SUPABASE_URL` (table-driven) |
| AC1c | `NEXT_PUBLIC_SUPABASE_ANON_KEY` unset, `""`, or `"   "` rejects, naming the variable. | `env.test.ts` › `fails fast when NEXT_PUBLIC_SUPABASE_ANON_KEY is missing or blank` |
| AC1d | With both variables missing, the message names both. | `env.test.ts` › `lists every invalid variable` |
| AC1e | Valid values (including the CI pair `http://localhost:54321` and `ci-placeholder`) parse, and `env` exposes them. | `env.test.ts` › `accepts valid values` |
| AC1f | `src/instrumentation.ts` `register()` imports env, so a server start with bad env rejects. | `env.test.ts` › `instrumentation register() fails on invalid env` |
| AC2a | Given an expired access token and a valid refresh token in cookies, `proxy(GET /w/acme)` calls the refresh endpoint exactly once. The response is not a redirect. It has `Set-Cookie` for `sb-…-auth-token` carrying the **new** access token, and `Cache-Control` contains `no-store`. | `proxy.test.ts` › `refreshes an expired session and writes cookies` |
| AC2b | The same response forwards the refreshed cookie to the render (the `x-middleware-request-cookie` header contains the new token), so downstream server code sees the new session. | `proxy.test.ts` › `forwards refreshed cookies to the request` |
| AC2c | Given those forwarded cookies, `getSessionClaims()` in server code returns `sub = <user id>`. This is the "renders as that user" half. | `session.test.ts` › `server DAL resolves the user from cookies the proxy refreshed` |
| AC2d | On a public page (`/`) with an expired session, the session is also refreshed (AC2 says "any page"). | `proxy.test.ts` › `refreshes on public pages too` |
| AC2e | A valid, unexpired session on a protected path passes with no refresh call and no `Set-Cookie`. | `proxy.test.ts` › `valid session passes without refresh` |
| AC3a | An anonymous `GET /w/acme/issues?view=board` gets a 307 to `/sign-in?next=%2Fw%2Facme%2Fissues%3Fview%3Dboard`, on the same origin, with no Supabase call. | `proxy.test.ts` › `redirects anonymous visitors to sign-in with next` |
| AC3b | The `_rsc` query parameter is stripped from `next`. | `proxy.test.ts` › `strips _rsc from next` |
| AC3c | `safeNextPath` returns `null` for each of these: `//evil.com`, `https://evil.com`, `/\evil.com`, `\/evil.com`, `/\t/evil.com`, `/%0A/evil.com` decoded as `/\n/evil.com`, `javascript:alert(1)`, `///evil.com`, `http:/evil.com`, `""`, a non-string, a value longer than 2048 chars, and `/sign-in?next=/x` (a loop), and dot-segment forms that could surface a hidden `//` (for example `/.//evil.com`, `/..//evil.com`, `/%2e%2e//evil.com`; `.` and `..` segments in the path are rejected, dots inside segments and in the query or hash are allowed). `/%2f%2fevil.com` and `/%5c/evil.com` are returned unchanged (still encoded, same-origin); callers must never percent-decode the result. It returns the path unchanged for `/w/acme`, `/w/acme/issues?x=1#h`, and `/`. | `redirect.test.ts` › `rejects open-redirect payloads` and `accepts same-origin relative paths` (table-driven) |
| AC3d | A proxy redirect with an attacker-shaped request path (`//evil.com` reaching the proxy as pathname `//evil.com`) gets a `Location` whose origin equals the request origin, and whose `next` is either null-dropped or passes `safeNextPath`. | `proxy.test.ts` › `redirect Location is always same-origin` |
| AC3e | **Revoked refresh:** expired access token plus refresh rejected with 400 `refresh_token_not_found`. `GET /w/acme` gets a 307 to `/sign-in?next=…`. The redirect response clears the auth cookie (`Max-Age=0`) and carries `Cache-Control: …no-store…`. | `proxy.test.ts` › `revoked refresh clears cookies and redirects` |
| AC3f | **No loop:** `GET /sign-in` and `GET /sign-up` with the same revoked cookies are not redirected (status is not 3xx), and the response clears the cookies. The same holds with no cookies, and with valid cookies. | `proxy.test.ts` › `sign-in is never redirected` (table-driven) |
| AC3g | The matcher does not match `/_next/static/x.js`, `/_next/image?url=x`, `/favicon.ico`, `/next.svg`, `/robots.txt`, `/auth/callback`, or `/auth/confirm`. It does match `/`, `/sign-in`, `/w/acme`, `/authors`, `/api/x`, `/mcp`, `/.well-known/x`, and dotted dynamic paths (`/w/acme/report.txt`, `/w/acme/x.js`, `/w/acme.css`, `/api/x.js`, `/mcp/x.json`). Every file in `/public` is excluded (test reads the directory). Checked with `unstable_doesMiddlewareMatch({ config, url })`. | `proxy.test.ts` › `matcher excludes static assets and auth callbacks` |
| AC3h | `classifyPath` returns `public` for `/`, `/sign-in`, `/sign-up`, and `/.well-known/oauth-protected-resource`. It returns `bearer` for `/api`, `/api/v1/x`, `/mcp`, and `/mcp/x`. It returns `protected` for `/w`, `/w/acme`, `/sign-in-evil`, `/apiary`, `/mcpx`, `/settings`, and `/unknown`. | `routes.test.ts` › `classifies paths (protected by default)` |
| AC4a | ESLint, using the repo's real config through the `ESLint` Node API with `filePath` `src/app/leak.ts`, reports `no-restricted-syntax` for each of: `process.env.SUPABASE_SERVICE_ROLE_KEY`, `process.env["SUPABASE_SERVICE_ROLE_KEY"]`, a template literal containing it, and `const serviceRoleClient = 1`. Fixture strings are built by concatenation so the test file passes its own scan. | `boundaries.test.ts` › `lint rejects service-role references in src` |
| AC4b | The text scan of every file under `src/` (any extension), plus `next.config.ts`, finds no `/service_?role|supabase_?secret|sb_secret_/i` match outside `config/security-allowlists.json#serviceRole` (empty). An `eslint-disable` comment does not help. The test's own detector also fires on an in-memory fixture (self-check). | `boundaries.test.ts` › `no service-role reference outside the allow-list` |
| AC4c | `config/security-allowlists.json` has `serviceRole` and `jwtMinting` arrays, and every listed path exists. The JWT-minting rule itself belongs to INT-01b. | `boundaries.test.ts` › `allow-list file is well-formed` |
| AC4d | `npm run lint` is green on the tree, so the rule is active and the tree is clean. | `npm run lint` (CI job "Lint, types, unit, build") |
| AC5a | **Two users:** request A (cookies for user A) then request B (cookies for user B) each call `createClient()` and `getSessionClaims()` through the real modules, with `next/headers` mocked per request and auth stubbed. A gets `sub=A` and B gets `sub=B`. The two client instances differ. The auth stub saw A's token only on A's call and B's only on B's. | `session.test.ts` › `two users never share a client or claims` |
| AC5b | `server.ts` creates a new client per call: two calls in the same request return distinct instances, and there is no module-level client. | `session.test.ts` › `createClient is per call` |
| AC5c | Static: no file under `src/` with a `'use cache'` or `'use cache: remote'` directive (at file or function level) imports `next/headers`, `@supabase/ssr`, `@supabase/supabase-js`, `@/lib/supabase/*`, `@/lib/auth/session`, or `@/lib/api/principal`. The detector also flags an in-memory fixture (self-check) and does not flag a `'use cache: private'` fixture. | `boundaries.test.ts` › `shared caches never touch the session` |
| AC5d | Lint bans `unstable_cache` imports from `next/cache` (ESLint API check). | `boundaries.test.ts` › `lint bans unstable_cache` |
| AC5e | Every proxy response that writes auth cookies carries `Cache-Control` with `private` and `no-store` (covered by AC2a and AC3e). All API/MCP fallback responses carry `Cache-Control: no-store`. | `proxy.test.ts` (AC2a, AC3e), `fallback-routes.test.ts` › `responses are no-store` |
| AC6a | `proxy(GET /api/v1/issues)` and `proxy(POST /mcp)` with `Authorization: Bearer abc` and no cookie are not redirected. The response is the pass-through `NextResponse.next()` (`x-middleware-next` header), and **no** fetch to Supabase happens. | `proxy.test.ts` › `bearer requests to API/MCP pass through untouched` |
| AC6b | `proxy(GET /api/x)` and `proxy(GET /mcp)` with no credentials at all are not redirected. | `proxy.test.ts` › `anonymous API/MCP requests are not redirected` |
| AC6c | The `api/[...path]` handler (GET, POST, PATCH, PUT, DELETE) and the `mcp/[[...path]]` handler (GET, POST, DELETE), called with `Authorization: Bearer abc`, return 401 with `content-type: application/json`. The body matches `ApiErrorSchema` with `code: "invalid_token"`, and the response has `WWW-Authenticate: Bearer error="invalid_token"`. The body never contains `<html`. | `fallback-routes.test.ts` › `bearer token gets JSON 401 invalid_token` |
| AC6d | With no credentials, the handlers return JSON 401 `unauthorized` with `WWW-Authenticate: Bearer`. With a valid cookie session (server module mocked), they return JSON 404 `not_found`. With both a bearer and a cookie, they return 401 `invalid_token` (the header is authoritative). | `fallback-routes.test.ts` › `no credentials → 401`, `cookie session → 404`, `bearer wins over cookie` |
| Guard | The proxy makes no DB calls: `src/proxy.ts` and `src/lib/supabase/proxy.ts` contain none of `.from(`, `.rpc(`, `.schema(`, `.storage`, `.functions`, or `.channel(`, and do not import `@/lib/supabase/server` or `next/headers`. | `boundaries.test.ts` › `proxy never queries the database` |
| Guard | The browser factory uses `env` values and `authCookieOptions`, and the server and browser factories pass the same cookie options. | `client.test.ts` › `browser client uses validated env and shared cookie options` |

Every row runs in `npm test` and needs no network, database, or browser.

## Design

### Data model (migrations, RLS)
None. This story adds no table, policy, function, or grant, and does not touch
`supabase/`.

### Files

| File | New/changed | Purpose |
|---|---|---|
| `package.json`, `package-lock.json` | changed | Add the `server-only` dependency (`npm install server-only`). |
| `vitest.config.ts` | changed | Add `test.env` with `NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:54321` and `NEXT_PUBLIC_SUPABASE_ANON_KEY=test-anon-key`. Add `resolve.alias['server-only'] → src/test/empty-module.ts`. Set `test.restoreMocks` and `unstubEnvs`/`unstubGlobals` to `true`. |
| `config/security-allowlists.json` | new | `{ "serviceRole": [], "jwtMinting": [] }` with repo-relative paths. Changing it requires an ADR and security review (ADR 0017). |
| `eslint.config.mjs` | changed | Add a `src/**` block with the `no-restricted-syntax` service-role selectors (ignoring the allow-listed files) and `no-restricted-imports` for `unstable_cache`. |
| `.env.example` | changed | Carries no service-role variable (a blank `KEY=` would still be loaded by Next; the guard ignores empty values and a test checks the template). |
| `src/lib/env.ts` | new | Public env schema, parsed eagerly. |
| `src/instrumentation.ts` | new | `export async function register() { await import('@/lib/env') }` |
| `src/lib/auth/routes.ts` | new | Pure: route constants, `classifyPath`, `isBearerRequest`, `hasAuthCookie`. |
| `src/lib/auth/redirect.ts` | new | Pure: `safeNextPath`, `signInUrl`. |
| `src/lib/supabase/cookie-options.ts` | new | `authCookieOptions`. |
| `src/lib/supabase/server.ts` | new | `import 'server-only'`. `createClient()` and `SupabaseUserClient`. |
| `src/lib/supabase/client.ts` | new | Browser `createClient()`. |
| `src/lib/supabase/proxy.ts` | new | `createProxySession(request)` and `carrySessionCookies(from, to)`. No `server-only` and no `next/headers`. |
| `src/proxy.ts` | new | `proxy` plus `config`. |
| `src/lib/auth/session.ts` | new | `import 'server-only'`. DAL: `getSessionClaims`, `getCurrentUserId`. |
| `src/lib/api/errors.ts` | new | `ApiErrorSchema` and `jsonError()`. |
| `src/lib/api/principal.ts` | new | `import 'server-only'`. `resolveApiPrincipal(request)`. |
| `src/app/api/[...path]/route.ts` | new | JSON fallback (GET, POST, PUT, PATCH, DELETE). |
| `src/app/mcp/[[...path]]/route.ts` | new | JSON fallback (GET, POST, DELETE). Removed by INT-06a. |
| `src/test/empty-module.ts`, `src/test/auth-stub.ts` | new | Test support (not `*.test.ts`, so vitest does not collect them). |
| tests listed above | new | |

### Env (`src/lib/env.ts`)
```ts
const PublicEnvSchema = z.object({
  NEXT_PUBLIC_SUPABASE_URL: z
    .url({ protocol: /^https?$/, error: "must be an http(s) URL" })
    .refine((u) => { const x = new URL(u); return !x.username && !x.password && !x.search && !x.hash; },
            "must not contain credentials, query, or fragment"),
  NEXT_PUBLIC_SUPABASE_ANON_KEY: z.string({ error: "is required" }).trim().min(1, "is required"),
});
export type PublicEnv = z.infer<typeof PublicEnvSchema>;
export const env: PublicEnv = parsePublicEnv({
  NEXT_PUBLIC_SUPABASE_URL: process.env.NEXT_PUBLIC_SUPABASE_URL,          // literal refs: Next inlines these
  NEXT_PUBLIC_SUPABASE_ANON_KEY: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
});
// parsePublicEnv (exported for tests) throws:
//   Error("Invalid environment variables: NEXT_PUBLIC_SUPABASE_URL (must be an http(s) URL); NEXT_PUBLIC_SUPABASE_ANON_KEY (is required)")
// built from issue.path[0] + issue.message only. It never includes received values.
```
- The anon key is not checked for JWT shape, because Supabase publishable keys
  (`sb_publishable_…`) are not JWTs and CI uses `ci-placeholder`.
- `env.ts` must not import `server-only`, because the browser factory imports it.
- Tests use `vi.stubEnv`, `vi.resetModules()`, and `await import('@/lib/env')`.

### Supabase clients
`src/lib/supabase/cookie-options.ts`:
```ts
export const authCookieOptions = { path: "/", sameSite: "lax", httpOnly: false,
  secure: process.env.NODE_ENV === "production" } as const satisfies CookieOptions;
```

`src/lib/supabase/server.ts` (`import 'server-only'`):
```ts
export type SupabaseUserClient = SupabaseClient;   // MVP-03 swaps in SupabaseClient<Database>
export async function createClient(): Promise<SupabaseUserClient> {
  const cookieStore = await cookies();
  return createServerClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_ANON_KEY, {
    cookieOptions: authCookieOptions,
    cookies: {
      getAll: () => cookieStore.getAll(),
      setAll: (toSet) => {
        try { toSet.forEach(({ name, value, options }) => cookieStore.set(name, value, options)); }
        catch { /* Server Component render: cookies are read-only; proxy.ts already refreshed. */ }
      },
    },
  });
}
```
- It creates a new client on every call, and nothing is cached at module scope.
- The `headers` argument of `setAll` is ignored here. In Route Handlers and
  Server Functions, Next marks the response dynamic (`no-store`). In Server
  Components, cookies cannot be set anyway. The proxy is the place where cache
  headers matter, and it copies them.
- INT-01b adds `createClientForPrincipal(jwt)` to this module. It uses
  `createClient` from supabase-js with `global.headers.Authorization` and
  `auth: { persistSession: false, autoRefreshToken: false }`, and returns the
  same `SupabaseUserClient` type. That is the "same client-factory contract"
  for agents. Out of scope here.

`src/lib/supabase/client.ts`: `createClient()` returns
`createBrowserClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_ANON_KEY, { cookieOptions: authCookieOptions })`.
It is a singleton in the browser (library default). No `'use client'`
directive, because it is a plain module and client components import it. Its
only consumer will be MVP-02.

`src/lib/supabase/proxy.ts`:
```ts
export function createProxySession(request: NextRequest): {
  supabase: SupabaseClient;
  response: () => NextResponse;           // latest pass-through response (re-created by setAll)
}
// Standard supabase-ssr pattern:
// setAll(toSet, headers) {
//   toSet.forEach(({ name, value }) => request.cookies.set(name, value));
//   res = NextResponse.next({ request });
//   toSet.forEach(({ name, value, options }) => res.cookies.set(name, value, options));
//   Object.entries(headers).forEach(([k, v]) => res.headers.set(k, v));
// }
export function carrySessionCookies(from: NextResponse, to: NextResponse): NextResponse
// copies every Set-Cookie and the Cache-Control / Expires / Pragma headers
```

### Proxy (`src/proxy.ts`)
```ts
export async function proxy(request: NextRequest): Promise<NextResponse> {
  const { pathname } = request.nextUrl;
  const kind = classifyPath(pathname);                       // 'public' | 'bearer' | 'protected'

  if (kind === "bearer" && isBearerRequest(request)) return NextResponse.next();   // D4, AC6a
  if (!hasAuthCookie(request)) {                                                   // D4
    return kind === "protected" ? NextResponse.redirect(signInUrl(request)) : NextResponse.next();
  }

  const { supabase, response } = createProxySession(request);
  // No code between client creation and getClaims (supabase-ssr guidance).
  const { data } = await supabase.auth.getClaims();          // refreshes if expired → setAll
  const userId = data?.claims?.sub ?? null;

  if (!userId && kind === "protected") {
    return carrySessionCookies(response(), NextResponse.redirect(signInUrl(request)));  // AC3e
  }
  return response();
}

export const config = {
  matcher: [
    "/((?!_next/|__nextjs_|auth/|(?:favicon\\.ico|robots\\.txt|sitemap\\.xml|file\\.svg|globe\\.svg|next\\.svg|vercel\\.svg|window\\.svg)$).*)",
  ],
};
```
- `hasAuthCookie`: some request cookie name matches `^sb-[^.]+-auth-token(\.\d+)?$`.
  The `-code-verifier` cookie does not count.
- `isBearerRequest`: the `Authorization` header matches `^Bearer\s+\S+$` (case-insensitive).
- `signInUrl(request)` returns `new URL('/sign-in', request.nextUrl.origin)`.
  It removes `_rsc` from a copy of the search params, builds
  `candidate = pathname + search`, and sets `next` only when
  `safeNextPath(candidate)` is non-null and the candidate is not `/`.
- `safeNextPath(raw: unknown): string | null` rejects a value when any of these hold:
  - it is not a string, or is empty;
  - it is longer than 2048 characters;
  - it does not start with `/`;
  - it starts with `//`;
  - it contains `\` or a control character (`[\x00-\x1F\x7F]`), which also
    covers tab and newline that URL parsers strip;
  - `new URL(raw, 'http://n.invalid').origin !== 'http://n.invalid'`;
  - the parsed pathname is `/sign-in`, `/sign-up`, or under `/auth/` (loop).

  Otherwise it returns `pathname + search + hash` from the parsed URL. MVP-02's
  sign-in page **must** call `safeNextPath` when reading `next`. That is the
  contract that makes AC3 hold end to end.
- No `runtime` export (it throws in proxy). The proxy does no DB queries, only
  Supabase Auth endpoints (refresh, user, or JWKS), and only when an auth cookie
  is present.

### DAL (`src/lib/auth/session.ts`, `import 'server-only'`)
```ts
export const getSessionClaims = cache(async (): Promise<SessionClaims | null> => {
  const supabase = await createClient();
  const { data, error } = await supabase.auth.getClaims();
  return error || !data ? null : { sub: data.claims.sub, role: data.claims.role, exp: data.claims.exp };
});
export async function getCurrentUserId(): Promise<string | null>
```
- `cache` from `react` memoizes per request in Server Components, so it never
  memoizes across requests.
- Rules for later stories, also stated in ADR 0017:
  - Components that read the session render inside `<Suspense>`.
  - Session reads never happen inside `'use cache'`, and user-derived values are
    never passed as arguments to a shared `'use cache'` function that returns
    user-specific data.
  - Every Server Function re-checks auth through this DAL.

### API/MCP fallback (`src/lib/api/*`, `src/app/api/[...path]`, `src/app/mcp/[[...path]]`)
```ts
// src/lib/api/errors.ts
export const ApiErrorSchema = z.object({
  error: z.object({ code: z.enum(["unauthorized", "invalid_token", "forbidden", "not_found"]), message: z.string() }),
});
export function jsonError(status: 401 | 403 | 404, code: ApiErrorCode, message: string,
                          headers?: Record<string, string>): Response
// Content-Type: application/json; Cache-Control: no-store

// src/lib/api/principal.ts
export type ApiPrincipal =
  | { kind: "anonymous" }
  | { kind: "unverified_bearer" }              // INT-01b replaces with verified principal
  | { kind: "user"; userId: string; via: "web" };
export async function resolveApiPrincipal(request: NextRequest): Promise<ApiPrincipal>
// 1. Authorization header present (any scheme) → unverified_bearer (fail closed, D7)
// 2. no sb-*-auth-token cookie → anonymous (no network)
// 3. else getSessionClaims() → user | anonymous
```
Handler: `unverified_bearer` gives 401 `invalid_token` with
`WWW-Authenticate: Bearer error="invalid_token"`. `anonymous` gives 401
`unauthorized` with `WWW-Authenticate: Bearer`. `user` gives 404 `not_found`.
Messages are fixed strings that never echo input. The handlers export no
`dynamic` or `revalidate` (Cache Components rejects them). They read `request`,
which makes them request-time.

### UI
None. `/sign-in` does not exist until MVP-02, so before then a protected-path
redirect lands on the Next 404 page. That is acceptable because no protected
pages exist yet.

### Agent/API path
- `/api/*` and `/mcp*` are the bearer-capable prefixes (ADR 0017). The proxy
  never redirects them or sets cookies on bearer requests. Handlers always
  answer JSON.
- Agent credentials are verified in handlers by INT-01b and INT-12, never in
  the proxy. Until then, every bearer is rejected with 401 (fail closed).
- The client factory contract (`SupabaseUserClient`) is shared by browser
  sessions now and by delegated principal sessions later (INT-01b), so every
  path stays under RLS.

## Tenancy & security

- **Scoping.** There are no tenant tables. Every Supabase client in `src/` is
  built from the anon key plus the caller's own session, so RLS applies to
  every request. The service-role key is not in the env schema, is forbidden
  in `src/` by lint and by test (D8), and has an empty allow-list. The first
  exception needs ADR 0013, an allow-list entry, and security review.
- **Open redirect (AC3).** The proxy writes `next` only through
  `safeNextPath`, and MVP-02 must read it only through `safeNextPath`. Covered
  vectors: protocol-relative URLs, absolute URLs, backslash tricks, control
  characters and tab stripping, `javascript:`, triple slash, overlong input,
  and loops back to sign-in. The redirect target is always
  `request.nextUrl.origin` plus `/sign-in`. It is never built from `Host` or
  `X-Forwarded-*` headers beyond what Next resolves.
- **Cookie flags.**
  - `SameSite=Lax` blocks cross-site POSTs carrying the session, which is the
    main CSRF defense for cookie-authenticated route handlers.
  - `Secure` is set in production.
  - `Path=/`.
  - `httpOnly=false` is a known supabase-ssr trade-off: XSS could read the
    session. Mitigations are safe Markdown rendering (later ACs) and a CSP
    (follow-up). Recorded as risk R3.
  - Mutating `/api` route handlers added later must also check `Origin` for
    cookie-authenticated requests. ADR 0017 records this rule.
- **Cache-Control on Set-Cookie.** Every proxy response that sets or clears
  auth cookies carries the library's `private, no-cache, no-store,
  must-revalidate, max-age=0`, `Expires: 0`, and `Pragma: no-cache`. This
  includes redirects (`carrySessionCookies`), so a CDN can never serve one
  user's tokens to another. API fallback responses are `no-store`.
- **Shared caches (AC5).** D9 and D10, enforced by a static test and lint.
  `'use cache: private'` is allowed later, because it is never stored
  server-side across requests in production. Its browser-memory copy is per
  browser. MVP-02 sign-out should call `router.refresh()` so the client router
  cache drops it.
- **No DB in the proxy.** It calls only the auth endpoints, only when an auth
  cookie is present. A static guard test enforces this.
- **Identity spoofing.** The proxy never forwards identity in headers (D5), so
  a request that bypasses the matcher cannot inject a user id. Server
  Functions on matcher-excluded paths (`/auth/*`) must authenticate through
  the DAL.
- **Bearer confusion / IDOR.** A bearer header always wins over cookies (D7),
  so an agent request cannot be upgraded by a stray browser cookie. Bearer
  requests never get session cookies minted.
- **Error leakage.** Env errors name variables but never print values. API
  errors use fixed messages.
- **Denial of service.** The proxy's network calls are bounded: no auth
  cookie means no call, and the library dedupes refresh per client and caches
  refresh failures. A forged `sb-…-auth-token` cookie causes at most one refresh
  attempt per request, which Supabase rate-limits.
- **Prompt injection.** Not applicable; no AI features.

## Tasks

All tasks are owned by `backend-engineer`. There is no database, frontend, or
AI work.

| # | Owner agent | Files | Depends on | Parallel? | Verify |
|---|---|---|---|---|---|
| T1 | backend-engineer | `package.json`, `package-lock.json` (`npm install server-only`), `vitest.config.ts`, `src/test/empty-module.ts`, `config/security-allowlists.json` | – | – | `npm test && npm run typecheck` |
| T2 | backend-engineer | `src/lib/env.ts`, `src/lib/env.test.ts`, `src/instrumentation.ts` | T1 | with T3 | `npx vitest run src/lib/env.test.ts && npm run typecheck` |
| T3 | backend-engineer | `src/lib/auth/routes.ts`, `src/lib/auth/routes.test.ts`, `src/lib/auth/redirect.ts`, `src/lib/auth/redirect.test.ts` | T1 | with T2 | `npx vitest run src/lib/auth && npm run typecheck` |
| T4 | backend-engineer | `src/lib/supabase/cookie-options.ts`, `src/lib/supabase/server.ts`, `src/lib/supabase/client.ts`, `src/lib/supabase/proxy.ts`, `src/lib/supabase/client.test.ts`, `src/test/auth-stub.ts` | T2 | – | `npx vitest run src/lib/supabase && npm run typecheck` |
| T5 | backend-engineer | `src/proxy.ts`, `src/proxy.test.ts` | T3, T4 | with T6 | `npx vitest run src/proxy.test.ts && npm run typecheck` |
| T6 | backend-engineer | `src/lib/auth/session.ts`, `src/lib/auth/session.test.ts`, `src/lib/api/errors.ts`, `src/lib/api/principal.ts`, `src/lib/api/fallback-routes.test.ts`, `src/app/api/[...path]/route.ts`, `src/app/mcp/[[...path]]/route.ts` | T3, T4 | with T5 | `npx vitest run src/lib/auth/session.test.ts src/lib/api && npm run typecheck` |
| T7 | backend-engineer | `eslint.config.mjs`, `src/lib/security/boundaries.test.ts`, `.env.example` (comment only) | T5, T6 (it scans the finished tree) | – | `npm run lint && npx vitest run src/lib/security` |
| T8 | backend-engineer | none (gate run) | T1–T7 | – | `npm run verify` (lint, typecheck, unit, hooks, build). The build needs `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY` in the shell, e.g. the CI values. `npm run test:db` is unchanged and not required (no `supabase/` changes). |

Notes for implementers:
- Commit per task with `feat(#13): …` (the hook enforces it).
- Read `node_modules/next/dist/docs/app/api-reference/file-conventions/proxy.md`
  and `.../directives/use-cache-private.md` before T5 and T6.
- In tests:
  - stub auth with `vi.stubGlobal('fetch', authStub.fetch)`;
  - mock `next/headers` with `vi.mock('next/headers', …)` returning a
    per-test cookie store;
  - build `NextRequest` with `new NextRequest('http://localhost:3000/w/acme', { headers: { cookie } })`.
- Do not add `eslint-disable` anywhere for the service-role rule. Test fixtures
  build the needle by string concatenation.
- If `eslint-config-next` already defines `no-restricted-syntax` or
  `no-restricted-imports` for `src/**`, merge the selectors rather than
  replacing them. Flat config does not merge rule options.

## UX
Not applicable. There is no UI in this story. The sign-in page is MVP-02.

## Risks / rollout / out of scope

**Risks**
- **R1.** The proxy unit tests call `proxy()` directly. They do not exercise
  Next's real matcher-to-proxy-to-render pipeline beyond
  `unstable_doesMiddlewareMatch`. That API is experimental, so if it changes
  shape the matcher test breaks loudly, not silently.
- **R2.** AC5's runtime proof is at the DAL and factory layer (D10), not a
  built app serving two browsers. **Follow-up:** the first story that adds
  Playwright (proposed with MVP-02) adds a two-user isolation smoke test
  against a page that renders the user id. Security review should confirm D10
  is acceptable for M1.
- **R3.** `httpOnly=false` session cookies are readable by XSS (a
  supabase-ssr design constraint). Follow-up: a CSP story before external
  beta.
- **R4.** Protected by default means unknown paths redirect anonymous users to
  `/sign-in`, which returns 404 until MVP-02 ships. This is intended. MVP-02
  must not add public pages without updating `PUBLIC_PATHS` and
  `routes.test.ts`.
- **R5.** On an auth outage (retryable error), protected-path visitors are
  sent to `/sign-in` with their cookies kept (D16). MVP-02 must decide
  "signed in" only from `getClaims()`, or a loop is possible. This is
  recorded as an MVP-02 dependency.
- **R6.** INT-06a must delete `src/app/mcp/[[...path]]/route.ts` when it adds
  `src/app/mcp/route.ts`, because both match `/mcp`.

**Rollout**
- No migrations and no data.
- Developers must set `NEXT_PUBLIC_SUPABASE_URL` and
  `NEXT_PUBLIC_SUPABASE_ANON_KEY` in `.env.local`, or `next dev` fails at boot
  by design. Humans edit `.env.local`; agents cannot.
- CI needs no change: build env vars are already set, and `npm test` gets
  values from `vitest.config.ts`.

**Out of scope**
- Sign-in, sign-up, and sign-out UI, and the auth callback routes (MVP-02).
- `/w/[slug]` pages (MVP-04 and MVP-05).
- Generated `Database` types (MVP-03).
- Bearer verification, JWT minting and its lint rule, agent principals,
  personal tokens, and OAuth (INT-01a, INT-01b, INT-12, INT-03..05).
- Service-role modules (ADR 0013).
- The MCP server (INT-06a).
- CSP and Origin checks on mutating API handlers (follow-up).
- The Playwright suite.

## Gate log
| Gate | Verdict | Date | Notes |
|---|---|---|---|
| Spec approval (human) | Waived | 2026-12-04 | Gate 1 (spec approval): waived by human, 2026-12-04. Architect decisions D1–D16 stand in for approval; see ADR 0017. |
| QA | PASS | 2026-12-04 | All AC1–AC6 mapped to tests; 41 adversarial tests added (encoded/unicode redirects, chunked cookies, env edges, HTTP methods, auth schemes). No production bugs found. |
| Security | REJECT (open redirect + 4) → fixed → APPROVE; LOW follow-ups fixed | 2026-12-04 | Required (auth boundary, ADR 0017). D8, D10 confirmed; R2 (no browser two-user smoke) accepted as deferred to the first Playwright story. Rate limiting of upstream auth calls → #95. |
| Code review | REJECT (2 blockers, 5 warns) → fixed → APPROVE (re-review); should-fix items fixed | 2026-12-04 | Should-fix: cookie chunk reassembly now uses truthiness like supabase-ssr combineChunks; AC2c test name corrected; env secret-prefix check trims leading whitespace; session test asserts stub calls are non-empty. |
