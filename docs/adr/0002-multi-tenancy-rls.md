# 0002. Multi-tenancy via workspace_id + Postgres RLS

- Status: Accepted (2026-12-02)
- Amended by [0016](0016-tenant-write-guards.md) (tenant write guards: immutability, guard-trigger order, default privileges)

## Context
pm-hub is multi-tenant SaaS. Customers' roadmaps and issues are commercially
sensitive. Data will be reached through the UI, a public API, an MCP server, and
AI agents, so a check in one code path is not enough.

## Decision
- Shared database and schema; every tenant-owned row has `workspace_id`.
- RLS on every table. Reads require membership; writes require a non-viewer role.
  Helpers (`is_workspace_member`, `has_workspace_role`, `can_write_workspace`) are
  `SECURITY DEFINER` with a fixed `search_path`.
- `workspace_id` is derived by BEFORE triggers from the parent row; clients
  cannot choose it. Cross-row references are validated within the workspace.
- Request paths use the user-scoped client only. Service-role use requires an ADR.
- Every table ships with SQL tests for viewer, outsider, forged-id, and anonymous access.

## Alternatives
- **Schema- or database-per-tenant:** stronger isolation but costly migrations and
  connection overhead at scale. Can be offered later for enterprise as a
  dedicated deployment.
- **App-level filtering only:** one missed `where` clause leaks data.

## Consequences
- Positive: defense in depth; every access path gets the same guarantees;
  isolation is tested in CI.
- Negative: policy functions run per row, so the predicate columns are indexed and
  we watch query plans. Organization-level features (phase 5) layer on top.
