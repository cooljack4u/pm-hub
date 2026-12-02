# 0001. Next.js 16 + Supabase + TypeScript

- Status: Accepted (2026-12-02)

## Context
We need a stack that a small human team and a team of AI agents can move fast in.
It should have strong typing, a single deployable, and production-grade auth and
data isolation for multi-tenant SaaS. The owner already runs a Next.js and
Supabase product (HOS), so the operational knowledge carries over.

## Decision
Next.js 16 App Router with TypeScript strict and Tailwind CSS v4 for the web
app, API, and MCP endpoints. Supabase for Postgres, Auth, and Storage. zod for
validation at boundaries. vitest for unit tests; SQL tests for the database.

## Alternatives
- **Separate API service (NestJS/Go) + SPA:** cleaner separation, but two
  deployables and duplicated types. Revisit if API load diverges from the web app.
- **Prisma/Drizzle with app-level authorization:** familiar, but authorization
  in app code is easy to bypass from a new code path. RLS keeps it in one place.
- **Firebase:** weaker relational modeling for dependencies and hierarchies.

## Consequences
- Positive: one repo and one deploy; RLS protects every access path; strong
  agent familiarity with the ecosystem.
- Negative: Next.js 16 APIs postdate model training, so agents must read the
  bundled docs (enforced in AGENTS.md and agent prompts). Supabase lock-in for
  auth is mitigated because the schema is plain Postgres.
