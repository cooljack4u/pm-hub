@AGENTS.md

# pm-hub

Multi-tenant, agent-native SaaS that unifies product management, issue tracking,
program management, and scheduling. Vision: `docs/product/vision.md`.
Architecture: `docs/architecture/overview.md`. Decisions: `docs/adr/`.

## How work happens here (agentic SDLC)
All product and engineering work goes through the agent team and its gates.
Read `docs/sdlc/README.md`.
- `/discover <idea>`: PRD, then epic and stories in GitHub Issues
- `/ship <issue>`: spec, build, QA, security, review, then PR
- `/triage`: groom the backlog
- `/adr <decision>`: record an architecture decision

Backlog: GitHub Issues in `cooljack4u/pm-hub` (use `gh api`; `gh issue`/`gh pr` are unavailable).

## Commands
```
npm run dev          # http://localhost:3000
npm run lint
npm run typecheck
npm test             # vitest unit tests
npm run test:db      # migrations + RLS tests (needs DATABASE_URL to a disposable Postgres)
npm run build
npm run verify       # lint, typecheck, unit, hook tests, build (NOT test:db: run it separately; CI runs it as its own job)
```

## Non-negotiables
1. **Every commit references a GitHub issue**: `feat(#12): …`. A hook enforces it.
2. **Tenant isolation lives in Postgres RLS.** Every tenant-owned table has
   `workspace_id`, RLS, trigger-derived workspace_id, and SQL tests proving
   outsiders and forged ids are denied. App code uses the user-scoped Supabase client.
3. **Migrations are immutable once committed.** Add a new one. Only
   `database-engineer` writes migrations.
4. **Agent-native:** every user capability has an API/MCP path, and agents act as
   an authorized principal, never as the service role.
5. **Humans own the gates:** spec approval, opening PRs, merging, production
   migrations, and deploys. Agents never push to `main`.
6. **Done means verified:** lint, typecheck, unit, db, and build all green, with
   every acceptance criterion mapped to a test.

## Stack notes
- Next.js 16 (App Router, Cache Components enabled by default). `proxy.ts` replaces middleware; `cookies()`,
  `headers()`, `params`, and `searchParams` are async. Check
  `node_modules/next/dist/docs/` before using an API.
- Supabase (`@supabase/ssr`), zod v4, Tailwind CSS v4, vitest.
- Source layout: `src/app` (routes), `src/components`, `src/lib` (domain, data
  access, supabase clients), `supabase/migrations`, `supabase/tests`, `specs/`, `docs/`.
