# 0017. Request-auth boundary: proxy session refresh, protected-by-default routing, bearer prefixes, and the service-role guard

- Status: Accepted (2026-12-04; Gate 1 waived by the human for #13)
- Source: issue #13 (MVP-01), spec `specs/13-supabase-clients-session.md` (decisions D1–D16)
- Related: [0002](0002-multi-tenancy-rls.md) (service role requires an ADR), [0004](0004-agent-native-product.md) (agents are principals)

## Context
Every later story reaches Supabase through the plumbing MVP-01 creates. Several
choices are copied by every later route and are costly to reverse once pages,
agents, and API clients depend on them:

- which paths require a session;
- where agent (bearer) traffic enters;
- how the session reaches server code without leaking through caches;
- how the "no service role in request paths" rule from ADR 0002 is enforced
  mechanically, not just by review.

Next.js 16 replaces middleware with `proxy.ts`. Proxy checks are documented as
optimistic only, and Server Functions on paths the matcher excludes skip the
proxy. With Cache Components on, `'use cache'` output can be shared across
users.

## Decision
1. **The proxy refreshes, it does not authorize.**
   - `src/proxy.ts` creates one `@supabase/ssr` client per request and calls
     `auth.getClaims()`.
   - It writes refreshed or cleared cookies, plus the library's
     `Cache-Control: private, no-store …` headers, onto whatever response it
     returns, redirects included.
   - It makes no database calls and passes no identity headers.
   - Real checks happen in server code through the DAL
     (`src/lib/auth/session.ts`) and RLS.
2. **Protected by default.**
   - Every matched path requires a session unless it is listed in
     `src/lib/auth/routes.ts` as public (`/`, `/sign-in`, `/sign-up`,
     `/.well-known/*`) or bearer-capable.
   - Anonymous browser requests are redirected to `/sign-in?next=<path>`.
   - `next` is accepted only through `safeNextPath()`: same-origin relative
     paths, with no `//`, no backslashes, no control characters, and no loop
     back to sign-in.
   - `/sign-in` and `/sign-up` are never redirected by the proxy.
3. **Bearer-capable prefixes are `/api` and `/mcp`.**
   - The proxy never redirects them, and never touches cookies on requests that
     carry `Authorization: Bearer`.
   - Their handlers always answer JSON (401/403/404), never HTML.
   - When an `Authorization` header is present it is authoritative over cookies.
   - Credentials are verified in handlers (INT-01b), never in the proxy. Until
     then, bearers fail closed.
4. **The matcher excludes** `_next/`, `auth/` (auth callbacks), and an explicit
   list of top-level public files (`favicon.ico`, `robots.txt`, `sitemap.xml`,
   and the files in `/public`), plus the anchored `__nextjs_` dev prefix
   (`/__nextjsx` is matched). It does not exclude by file extension, so dotted
   dynamic paths such as `/w/acme/report.txt` or `/api/x.js` stay protected. Anything under an excluded path authenticates in its own handler.
   **Metadata routes** (`icon.*`, `apple-icon`, `opengraph-image`,
   `manifest.webmanifest`) are not excluded today. When one is introduced, add
   it to the matcher exclusions and to the matcher test in the same change.
5. **Session reads stay out of shared caches.**
   - The user is resolved only by request-time getters: the server client
     factory (`cookies()`) and the React-`cache()` DAL.
   - Files with a `'use cache'` or `'use cache: remote'` directive must not
     import `next/headers`, Supabase, or session modules. A test enforces this.
   - `unstable_cache` is banned by lint.
   - `'use cache: private'` is permitted.
   - Session-reading components render inside `<Suspense>`.
6. **Service-role guard.**
   - `/service_?role|supabase_?secret|sb_secret_/i` (service-role and Supabase
     secret keys; deliberately not a bare `secret[_-]?key`, which would flag
     unrelated names such as `STRIPE_SECRET_KEY` or a webhook `secretKey`) is forbidden in `src/` by an ESLint `no-restricted-syntax`
     rule and by a vitest text scan.
   - Computed `process.env[...]` access, dynamic `import("next/cache")` and
     `require("next/cache")` are banned in `src/` by lint. Supabase client
     factories (`createClient`, `createServerClient`, `createBrowserClient`)
     may be imported from `@supabase/*` only inside `src/lib/supabase/**`.
   - Exceptions are listed in `config/security-allowlists.json` (`serviceRole`,
     and `jwtMinting` for INT-01b), which starts empty.
   - Adding an entry requires an ADR (for example 0013, the Auth Admin module)
     and security review.
   - The public env schema never declares the key. Server-only variables go in a
     `server-only` env module.
   - **Defense in depth.** Lint and the scan are a speed bump, not the
     control: they are evadable by string building, aliasing, or non-`src`
     code. The real control is that the web app's runtime environment (for
     example the Vercel env for the web project) must not hold the
     service-role or secret key at all. Code that does not have the key cannot
     leak or misuse it. Any future component that needs it (INT-01b, ADR 0013)
     runs as a separate deployable with its own environment.
   - **Boot assertion.** `assertNoSecretKeyInEnv` (`src/lib/env.server.ts`,
     server-only) fails startup if any environment variable name matches
     `/SERVICE_?ROLE|SUPABASE_?SECRET/i`, or any value starts with
     `sb_secret_`. The error names the variable, never its value. It is called
     from `register()` in `src/instrumentation.ts` when
     `NEXT_RUNTIME === "nodejs"`, not at `env.ts` import, because the browser
     client also imports `env.ts`. An **empty** value is ignored (Next's env
     loader turns a blank `KEY=` line into `""`); any non-empty value fails.
     `.env.example` carries no such variable, and a test runs it through the guard. The scan uses
     `Object.entries(process.env)` (computed `process.env[x]` is lint-banned).
7. **Dependency:** `server-only` (tiny, recommended by Next). It marks the
   server client factory, the DAL, and the API principal resolver so a client
   bundle that imports them fails the build.
9. **A throwing `getClaims()` means anonymous, not logged out.**
   - On a throw the proxy treats the caller as anonymous: protected paths
     redirect to `/sign-in`, `/api` and `/mcp` pass through to handlers that
     answer JSON 401, public paths render. Never a 500.
   - Cookies are cleared **only** when the token's own header is at fault: the
     session cookie (chunks reassembled) or its access token cannot be
     decoded, or the header `alg` is not RS256, ES256, or HS256. The header is
     decoded only to decide this, never to establish identity.
   - Reason: a malformed-but-valid-JSON JWKS (for example an unknown future
     `alg`) makes `getClaims()` throw for every user, and auth-js caches the
     JWKS for 10 minutes. Clearing on any throw would mass-logout users during
     an upstream incident.
   - When the token is not at fault, the proxy keeps session state: `getClaims()`
     may already have refreshed and rotated the tokens (cookies written by
     `setAll`) before `importKey`/`getAlgorithm` threw. The proxy returns
     `response()` (public/bearer) or a sign-in redirect carrying that response's
     cookies (protected). Dropping them would leave the browser holding a
     rotated-away refresh token, which reuse detection later revokes.
   - Network failures do not throw: auth-js returns an `AuthRetryableFetchError`
     in `error`, which leaves cookies untouched.
8. **Cookies:** supabase-ssr defaults (`SameSite=Lax`, `Path=/`, and
   `httpOnly=false`, which the browser client needs), plus `Secure` in
   production. One options object is shared by all factories. Mutating
   cookie-authenticated `/api` handlers must also verify `Origin`.

## Alternatives
- **Protected-prefix list (only `/w/*` and similar).** It is simpler, but every
  new area is public until someone remembers to add it. Rejected for that
  failure mode.
- **Authorization in the proxy** (membership lookups, bearer verification).
  Next documents the proxy as optimistic only. Proxy coverage silently
  disappears when the matcher changes. DB calls would run on every prefetch.
  Rejected.
- **Passing the user id from the proxy in a request header.** It is cheap, but
  spoofable on excluded paths and it duplicates trust. Rejected.
- **Exclude `/api` and `/mcp` from the matcher.** Browser `fetch` calls to
  `/api` would then never get their session refreshed. Rejected. Instead they
  are matched but never redirected.
- **Enforce the service-role ban only by review or `grep` in CI.** Review is
  not mechanical, and a grep alone is invisible in the editor. The combination
  of lint and test catches both `eslint-disable` comments and non-JS files.
- **A build-and-serve cache-isolation test inside `npm test`.** It gives the
  strongest proof but adds 60 s or more and flakiness to every unit run.
  Deferred to the first Playwright story (two-user smoke test).

## Consequences
- Positive:
  - New pages are safe by default.
  - Agents have a stable, redirect-free entry point.
  - CDN or proxy caches cannot cross-serve sessions.
  - The ADR 0002 service-role rule is enforced by tooling.
  - Later stories (MVP-02, INT-01b, INT-06a, ADR 0013) plug into named seams:
    `PUBLIC_PATHS`, `resolveApiPrincipal`, `config/security-allowlists.json`,
    and `SupabaseUserClient`.
- Negative:
  - Unknown paths redirect anonymous users to sign-in instead of returning 404.
  - Every matched request with an auth cookie costs one auth round trip when a
    refresh or HS-alg verification is needed.
  - Readable session cookies keep XSS high-impact until a CSP lands.
  - INT-06a must remove the temporary `mcp/[[...path]]` fallback route.

## Known limitations / follow-ups
Recorded for later stories; none are implemented by #13.
- `getClaims()` verifies the signature and `exp` only. It does not check
  revocation, `aud`, or `iss`, so a signed-out session stays valid until expiry
  (up to 1 hour). Sensitive actions must use `getUser()`.
- INT-01b must not mint agent tokens with the session signing key and a
  web-session-compatible `sub`; agent tokens must be distinguishable from, and
  unusable as, web sessions.
- Cookies are `httpOnly=false` with a 400-day Max-Age until a CSP lands.
  Consider `__Host-` cookie names later.
