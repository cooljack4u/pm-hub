# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Project bootstrap: Next.js 16 app, Supabase core multi-tenant schema with RLS,
  database test harness, CI, and the agentic SDLC scaffolding (#1).
- Discovery PRDs for the initial product areas (#2).
- Supabase clients and session refresh via `proxy.ts` (#13, MVP-01):
  - User-scoped server, browser, and proxy clients, with zod-validated public env
    that fails fast at boot. No service-role client exists.
  - `proxy.ts` refreshes the session on every matched request and forwards the
    new cookies to the render. Anonymous visitors to protected paths are
    redirected to `/sign-in?next=...` through an open-redirect-safe path check.
    Bearer requests to `/api` and `/mcp` pass through, and fallback handlers
    return JSON 401/404.
  - Guards: lint and a text scan ban service-role references in `src/`, and
    shared caches cannot import session code. The app refuses to boot if a
    service-role or secret key is in the web runtime env.
- Docs: recorded the 2026-12-04 MVP decisions and a backlog index (#8), and
  amended decision Q4 to keep owner/admin direct member adds (#44).

### Security
- Hardened tenant isolation and write integrity in Postgres (#3, SEC-01), via four
  new migrations and a broad SQL test suite:
  - Cross-tenant re-pointing via UPDATE is blocked. `workspace_id` and parent keys
    can no longer be changed on any tenant-owned table, including by users who
    can write in two workspaces.
  - Viewer-to-admin escalation is closed (a viewer could move a sock-account
    membership into another workspace). Admins can no longer demote, remove, or
    create owners.
  - Ownership invariants: a workspace cannot end a transaction with zero owners
    (deferred last-owner check), and ownership transfer still works.
  - Client privilege lockdown: `TRUNCATE`, `TRIGGER`, and `REFERENCES` are revoked
    on tables, `EXECUTE` is revoked from anon/public on functions, client access
    to sequences is revoked, and clients get no `CREATE` on the `public` schema.
    New objects get no client grants by default.
  - Attribution integrity: reporter, author, actor, and creator columns cannot be
    forged or reassigned, or erased by clients. Assignee, project lead, and
    program owner must be workspace members. Profile email is not client-editable.
    The per-project issue counter is no longer client-writable.
  - Trust-boundary fix: the trigger-depth check that protects server-managed
    columns can no longer be forged with client-created triggers.
  - Race fix: concurrent owner demotions are serialized, so they can no longer
    leave a workspace ownerless.
  - Changed behavior: only owners/admins can delete projects; viewers and
    ex-members can no longer edit or delete their old comments; labels on issues
    are changed by delete plus insert.

### Notes
- Follow-ups are tracked in #4, including a hosted-Supabase smoke test. It must
  pass before these migrations are applied to any real Supabase project.
  Remaining hardening items are recorded in ADR-0016.
