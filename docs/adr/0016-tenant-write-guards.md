# 0016. Tenant write guards: immutability, guard-trigger order, and default privileges

- Status: Accepted (2026-12-02). Amends [ADR-0002](0002-multi-tenancy-rls.md).
- Source: issue #3 (SEC-01), spec `specs/3-tenant-repointing-hardening.md` (Gate 1 approval, Q2).

## Context
ADR-0002 put tenant isolation in RLS and trigger-derived `workspace_id`. The
issue #3 audit showed that this is not enough on UPDATE:

- RLS `USING` sees the old row and `WITH CHECK` the new one, and the SELECT
  policy applies to the new row only when the statement reads columns. A
  no-WHERE `UPDATE t SET col = <const>` skips it. A user who can write in two
  workspaces passes every policy on both sides, so RLS alone can never stop
  that user from moving rows between tenants.
- Derivation triggers were INSERT-only or `UPDATE OF <parent>`, and
  `UPDATE OF` never fires for `SET workspace_id = ...`.
- This allowed a viewer to become admin via a re-pointed membership row (R5),
  comments planted in other tenants (#3), primary-key squatting on link
  tables, a forged reporter (R4), an issue-counter DoS (R3), non-member
  assignees, and a cross-tenant wipe through the default `TRUNCATE` grant.

The fix is a set of conventions that every future tenant table will copy, so
they are recorded here.

## Decision
1. **`workspace_id` is immutable after insert**, on every table and for every
   caller (including RLS-exempt roles and SECURITY DEFINER code), enforced by
   triggers rather than policies.
2. **Guard functions** (`plpgsql`, `set search_path = public`, not SECURITY
   DEFINER, column names via `TG_ARGV`, compare values with `is distinct from`,
   raise `23514`): `forbid_workspace_change()`, `forbid_column_changes(cols...)`,
   `forbid_column_reassignment(cols...)` (clearing to NULL is allowed only when
   `current_user` is not a client role, so FK `ON DELETE SET NULL` actions, which
   run as the table owner, still work but a client UPDATE cannot erase
   attribution). Triggers are `BEFORE UPDATE ... FOR EACH ROW`
   with **no `UPDATE OF` list**, so full-row client payloads with unchanged
   values still succeed.
3. **Trigger naming and order.** Postgres fires same-event BEFORE ROW triggers
   in alphabetical order by name; the guarantee depends on it.
   - `<table>_00_workspace_immutable` fires **first**, so a client-supplied
     `workspace_id` change is rejected before any derivation trigger could
     silently overwrite it.
   - `<table>_zz_immutable`, `<table>_zz_no_reassign`, `<table>_zz_client_readonly`
     and `<table>_zz_person_members` fire **last** and see the final NEW row.
     `workspace_id` is listed again in `_zz_immutable` so a tenant change
     produced by re-derivation is also rejected.
   - Every other BEFORE trigger (derivation, defaults) must sort strictly
     between `_00_` and `_zz_`. Derivation triggers fire on `INSERT OR UPDATE`.
4. **Parent foreign keys are immutable** where moving the row makes no product
   sense (e.g. `comments.issue_id`, `workflow_states.project_id`,
   `cycles.project_id`, `workspace_members.user_id`). Strictly guarded FK
   columns are `ON DELETE CASCADE`, so FK actions never update them. Columns
   that stay editable (e.g. dependency endpoints) are validated in-workspace by
   the table's trigger on every UPDATE.
5. **Link tables have no UPDATE policy.** Changing a link is delete plus
   insert. The `_zz_immutable` guard still covers definer code paths.
6. **Member-only user references** (assignee, lead, owner, and similar) are
   checked by a SECURITY DEFINER `check_person_columns()` trigger
   (`_zz_person_members`, BEFORE INSERT OR UPDATE): on insert, or when the value
   changes to non-null, the user must be a member of `new.workspace_id`, else
   `23514`. Stale values are not re-checked on unrelated edits.
   **Membership-oracle rule:** if the caller is authenticated and cannot write to
   the target workspace (`can_write_workspace` is false, which covers outsiders
   and viewers), the trigger returns without checking and lets RLS reject with
   `42501`. A definer trigger must never let a non-member tell
   "member" from "non-member" by error code.
7. **Forced actor columns.** Attribution columns (`reporter_id`, `author_id`,
   `actor_id`, `created_by`) are set to `auth.uid()` on insert (by trigger or by
   a policy requiring `= auth.uid()`) and use `_zz_no_reassign` afterwards.
8. **Trigger-only columns** (counters, synced fields such as
   `projects.issue_counter`, `profiles.email`) use
   `forbid_client_column_changes()`, which raises `23514` when the column
   changes and `current_user` is a client role (`authenticated` or `anon`).
   The trust boundary is the **executing role**, not trigger depth: trusted
   writers are SECURITY DEFINER functions (`issues_before_write`,
   `handle_new_user`), which run as their owner. `pg_trigger_depth()` was
   rejected (the header comment in migration 20261202000200 still describes that
   model; it is superseded by 20261202000300 and this ADR) because it is forgeable: any client may create a TEMP table with a
   trigger whose function lives in `pg_temp` and issue the UPDATE from there at
   depth 2, but that function still runs as the client. The check is inlined
   (no helper call: clients have no EXECUTE on public functions). Any new
   trusted writer of such a column must be SECURITY DEFINER. Insert-time values
   are forced by a BEFORE INSERT trigger. `TEMP` is deliberately not revoked
   (Supabase compatibility); nothing in the design depends on clients being
   unable to create triggers on their own temp tables.
9. **Ownership invariants** use a **deferred** constraint trigger
   (`workspace_members_keep_owner`, `deferrable initially deferred`, SECURITY
   DEFINER) that raises `23514` if a transaction ends with a live workspace and
   zero owners. Deferred so multi-statement transfers are judged on the final
   state; definer so the check still sees the workspace after the caller's own
   row is gone. The check first takes `SELECT ... FOR NO KEY UPDATE` on the workspace
   row and only then re-counts owners, which serializes concurrent checks per
   workspace and closes a write-skew race (two owners demoting each other
   concurrently both saw the other as owner). If the workspace row is gone, no
   row is locked and the check is skipped. `FOR NO KEY UPDATE` (migration
   20261202000400) still self-conflicts, so checks serialize, but it does not
   conflict with the `FOR KEY SHARE` locks child inserts take via foreign keys.
   The check **assumes READ COMMITTED**: the re-count after the lock needs a fresh
   snapshot. Clients cannot change the isolation level through PostgREST. Workspace deletion is exempt; deleting a sole owner's auth user
   is blocked (strict, per Gate 1 Q1). Admins cannot grant, change or remove
   owner rows.
10. **Default privileges.** `authenticated` and `anon` have no `TRUNCATE`
    (bypasses RLS), `TRIGGER`, or `REFERENCES` on tables, now and by default
    privilege. `EXECUTE` on functions is revoked from `public` and `anon` by
    default; RLS helpers and RPCs are granted to `authenticated` explicitly, and
    trigger functions get no `EXECUTE` grant (it is checked only at
    `CREATE TRIGGER`). Every new RPC migration must `grant execute ... to
    authenticated` explicitly.
    **Sequences:** `authenticated` and `anon` have no privileges on any sequence in
    `public`, now and by default (Supabase grants ALL by default; migration
    20261202000400 revokes it). A client `setval`/`last_value` on
    `issue_activity_id_seq` would break or leak volume across tenants. Triggers that
    call `nextval` are definer or owner-run and need no client grant. Also: nobody
    but the migration role has `CREATE` on schema `public`, and every SECURITY
    DEFINER function in `public` uses `set search_path = public, pg_temp` (pg_temp
    last); new definer functions must do the same.

## Alternatives
- **RLS-only (stricter WITH CHECK):** cannot stop a user who can write in both
  workspaces, and does not bind definer code. Rejected.
- **Column-level `GRANT UPDATE (...)`** for immutable or trigger-only columns:
  breaks full-row `.update()`/`.upsert()` payloads even when values are
  unchanged, and every new column needs a grant. Rejected.
- **`UPDATE OF <col>` triggers:** do not fire for columns outside the list,
  which is exactly the bug. Rejected.
- **Silently re-deriving `workspace_id` on update:** hides attacks and client
  bugs. Rejected in favor of an explicit `23514`.
- **Immediate (non-deferred) last-owner check:** rejects legitimate
  multi-statement ownership transfers. Rejected.

## Consequences
- Positive: tenant moves are impossible for every caller, including future
  definer code and service-role scripts; attribution cannot be forged; the
  checks are reusable functions plus a naming convention.
- Negative: correctness depends on trigger names sorting correctly, which
  reviewers must check. Some denials are silent 0-row no-ops (admin on owner
  rows, viewer on own comment, any link-table update), so APIs must check
  affected row counts. Moving a row to another parent requires an explicit
  operation, not an UPDATE. New RPCs fail for users until granted.
- Follow-up: existing definer-trigger error-code oracles on INSERT (e.g. 23503
  vs 42501) are out of scope of #3 and need a separate review.

## Checklist for new tables
- [ ] `workspace_id uuid not null`, RLS enabled, policies use
      `is_workspace_member` / `can_write_workspace` / `has_workspace_role`.
- [ ] `workspace_id` derived by a BEFORE `INSERT OR UPDATE` trigger from the
      parent, named between `_00_` and `_zz_`.
- [ ] `<table>_00_workspace_immutable` and `<table>_zz_immutable` (listing
      `workspace_id` plus every immutable parent FK).
- [ ] Attribution columns forced to `auth.uid()` on insert and guarded by
      `_zz_no_reassign`.
- [ ] Member-only user columns guarded by `_zz_person_members` with the oracle rule.
- [ ] Trigger-maintained columns guarded by `_zz_client_readonly` and forced on insert.
- [ ] Link tables: no UPDATE policy.
- [ ] Any new function: `grant execute` to `authenticated` only if clients call
      it; trigger functions get no grant.
- [ ] SQL tests, each asserting the expected SQLSTATE or a 0-row no-op checked
      as superuser:
  - viewer cannot insert, update, or delete;
  - outsider cannot read or write, and gets `42501` (never `23514`) when
    inserting with a member-only user column set, whether or not the user is a
    member;
  - forged ids: insert with a foreign `workspace_id` or a parent from another
    workspace is rejected;
  - UPDATE of `workspace_id` and of **each FK column**, in the **no-WHERE form**
    (and the WHERE form where it differs), gives `23514` or a no-op;
  - a user with write access in **two workspaces** cannot move a row between
    them (directly or via re-derivation);
  - anon has no access.

## Security follow-ups (out of scope of #3; do not lose)
- M1: `members_insert` lets an owner/admin add any user id and read their email. Target: invitations story.
- M2: the trust boundary is a deny-list of client roles (`authenticated`, `anon`); switch to an allow-list before custom roles exist. Target: INT-01a.
- M3: `check_person_columns` skip logic inside future SECURITY DEFINER RPCs. Target: first story adding a definer RPC that writes person columns.
- L2: error-code oracles (e.g. 23503 vs 42501) in definer triggers on INSERT. Target: separate error-code review story.
- `created_at` is forgeable by clients on insert. Target: the audit/timestamps hardening story.
- Hosted-Supabase smoke test BEFORE the first production migration: on a `supabase start` stack, verify a storage upload under a policy, the auth signup trigger/hook, a realtime subscription, and installing an extension. Reason: the global `alter default privileges ... revoke execute on functions from public` (20261202000200), `revoke create on schema public` (20261202000400), and the `search_path` loop over SECURITY DEFINER functions are unverified against hosted Supabase roles. Target: the release story for the first production migration (human-run).
- Catalog test: no function in `public` is executable by PUBLIC, `anon`, or `authenticated` except an explicit allow-list. Target: next database story.
- Optional: `scripts/test-db.sh` guard should refuse a netloc containing more than one unencoded `@` (the Python parser and libpq disagree on the host; not exploitable, because libpq then fails DNS).
