# Architecture overview

## System
```
 Browser ──► Next.js 16 (App Router, RSC, server actions) ──► Supabase Postgres (RLS)
                 │  proxy.ts: session refresh                    ▲
 Agents  ──► REST API / MCP server (route handlers) ─────────────┘  same RLS path
                 │
                 └──► Claude API (in-product agents: triage, breakdown, PRDs, reports)
```
- **Web:** Next.js 16 App Router. Server Components read data; server actions mutate.
- **Data:** Supabase Postgres. Authorization is enforced **in the database** via
  RLS, so every path (UI, API, MCP, agents) gets the same guarantees.
- **Auth:** Supabase Auth (email/password and magic link first; SAML SSO in phase 5).
- **AI:** Claude API from server-side code only. Agents act as an authenticated
  principal through the same data layer.

## Tenancy model (ADR-0002)
- Tenant = **workspace**. Members have a role: `owner`, `admin`, `member`, `viewer`.
- Every tenant-owned row carries `workspace_id`. RLS policies call
  `is_workspace_member(ws)` (read) and `can_write_workspace(ws)` (write; excludes
  viewers). Helpers are `SECURITY DEFINER` to avoid policy recursion.
- `workspace_id` on child rows is **derived by triggers** from the parent
  (project or issue); a client-supplied value is overwritten. Cross-row references
  (parent issue, cycle, label, dependency, program) are validated to be in the
  same workspace.
- Workspaces are created via the `create_workspace()` RPC, which atomically makes
  the caller the owner.
- Phase 5 adds `organizations` above workspaces for SSO, billing, and admin
  without changing the per-row model.

## Core domain (migration `20261202000000_core_schema.sql`)
`workspaces` → `programs` → `projects` → `issues`
- `issues`: type (epic/story/task/bug/subtask), per-project `number` (key = `PROJECT-number`),
  `state_id` → `workflow_states` (category: backlog/unstarted/started/completed/canceled),
  priority 0–4 (none/urgent/high/medium/low), estimate, assignee, parent, cycle,
  start/due dates, `sort_order`, `completed_at` (trigger-maintained).
- `cycles` (sprints), `labels` + `issue_labels`, `issue_dependencies`
  (FS/SS/FF/SF with lag; cycles rejected), `comments`, `issue_activity` (trigger-written audit of field changes).

## Code layout
```
src/app/            routes (RSC pages, layouts, server actions, route handlers)
src/components/     UI components
src/lib/            domain logic (pure, unit-tested), data access, supabase clients, env
supabase/migrations immutable, timestamped SQL
supabase/tests      SQL tests (scripts/test-db.sh): RLS and integrity
specs/              per-issue technical specs (agent shared state)
docs/               product, architecture, ADRs, design, SDLC
.claude/            agent team, skills, hooks
```

## Quality gates
CI runs lint, typecheck, unit tests, DB/RLS tests against Postgres 16, and the
build on every PR, plus an independent Claude review. Branch protection on
`main` requires them, and a human merges.

## Server-only secrets and the web runtime

The Supabase service-role/secret key is for scripts and ops tooling only. It is
deliberately absent from `.env.example` and must never be set in the web
runtime: `register()` in `src/instrumentation.ts` fails server boot (Node
runtime) if a variable with a forbidden name has a non-empty value, or any value
starts with the Supabase secret-key prefix. Empty values are ignored. See ADR 0017.
