# #3: Security: cross-tenant re-pointing via UPDATE; owner protections (SEC-01)

- Issue: https://github.com/cooljack4u/pm-hub/issues/3
- Status: Approved (Gate 1, 2026-12-02): D1 = Option A, D2 = Option A, Q1 = strict, T3 approved
- Owner (orchestrator session): 2026-12-02
- Scope: the original issue #3, plus the SEC-01 expansion from the architect
  feasibility review (findings R3, R4, R5, R7 confirmed by the orchestrator)

## Objective

Close every path by which an authenticated principal can use `UPDATE` to move a
tenant-owned row into another workspace, or onto a parent in another workspace.
Close the membership holes that let a viewer escalate to admin, let admins act
on owners, or leave a workspace with no owner. In the same pass, close the
adjacent write-integrity holes found in review: forged reporter, assignees who
are not members, the issue-counter DoS, profile email, and over-broad grants.
Treat this as a security incident fix. It must ship before any environment holds
real data.

The committed migration `supabase/migrations/20261202000000_core_schema.sql` is
immutable and is not edited. The work is two new migrations, two new SQL test
files, and small test-harness changes. No `src/` changes.

### Root cause (applies across the audit)

1. **RLS on UPDATE checks only what the policy says.** `USING` sees the old row
   and `WITH CHECK` sees the new one. The SELECT policy is applied to the new
   row only when the statement reads columns (`WHERE`, `RETURNING`, or a `SET`
   that reads a column). An `UPDATE t SET col = <const>` with no WHERE skips it.
   Even with a WHERE, the SELECT check passes whenever the attacker is a member
   of the destination workspace (R5).
2. **No table forbids changing `workspace_id` or parent keys on UPDATE.**
   Derivation triggers are INSERT-only (`comments`, `issue_labels`) or
   `UPDATE OF project_id` (`workflow_states`, `cycles`), and `UPDATE OF` never
   fires for `SET workspace_id = …`.
3. **Membership policies check the old workspace only.** `members_update` WITH
   CHECK tests only `role <> 'owner'`.

## Headline: R5, a viewer escalates to admin (confirmed)

1. Mallory is a **viewer** in Acme and the **owner** of her own workspace, Evil.
   Any signed-in user can create one.
2. Mallory inserts a sock account, Sam, as **admin of Evil**.
3. Mallory runs `update workspace_members set workspace_id = <Acme> where user_id = <Sam>`.
   - `USING`: Mallory is owner of Evil (the old row's workspace), so it passes.
   - `WITH CHECK`: `role <> 'owner'`, so it passes.
   - The SELECT check on the new row requires `is_workspace_member(Acme)`. Mallory
     is a viewer there, so it passes.
4. Sam is now **admin of Acme** and updates Mallory's Acme row to `admin`.

A no-WHERE variant works for a complete outsider with no Acme membership:
`update workspace_members set workspace_id = <Acme>, role = 'admin'` re-points
every non-owner row of Evil. The fix is the same: `workspace_id` and `user_id`
are immutable. Both cases are named regression tests (AC1, AC2).

## Audit: re-pointing via UPDATE, per table

"Dual writer" means a user with a write role in both workspaces A and B. RLS
cannot stop such a user, because they pass `can_write_workspace` on both sides.
Only triggers can.

| Table | Columns at risk | Vulnerable today? | How | Fix (task) |
|---|---|---|---|---|
| **workspace_members** | workspace_id, user_id, role | **YES, CRITICAL** (R5) | See headline. Admins can also demote or delete owners. The last owner can leave or demote themselves. `set user_id = …` reassigns membership rows. | workspace_id and user_id immutable. Owner-row policies. Deferred last-owner constraint trigger. (T1) |
| **comments** | workspace_id, issue_id, author_id | **YES** (issue #3, reproduced) | No-WHERE `set issue_id = <A issue>, workspace_id = <A ws>` plants a comment. `set workspace_id` alone makes the body visible to A. `set issue_id` alone creates a hidden cross-tenant link plus an existence oracle. Viewers and ex-members can still edit or delete their old comments. | workspace_id rejected, issue_id immutable, author_id not reassignable (T1). Policies require `can_write_workspace`, and WITH CHECK also requires membership (T2). |
| **issue_labels** | workspace_id, issue_id, label_id | **YES** | A B writer runs `set issue_id = <A issue>` or `set label_id = <A label>` (hidden cross-tenant link). `set issue_id, label_id` to A's pair **squats A's primary key**, so A cannot label its own issue (23505 on a row A cannot see). | workspace_id, issue_id, and label_id guarded (T1). **No UPDATE policy**, so link changes are delete plus insert (T2). |
| **workflow_states** | workspace_id, project_id | **YES** (dual writer, in-tenant) | `set workspace_id` skips the `UPDATE OF project_id` trigger. Moving to another project leaves issues on a state of a different project. | Inherit trigger on every INSERT OR UPDATE. project_id immutable. workspace_id rejected. (T1) |
| **cycles** | workspace_id, project_id | **YES** (same) | Same as workflow_states. Issues keep a cycle_id from another project or tenant. | Same as workflow_states. (T1) |
| **labels** | workspace_id | **YES** (R7, confirmed) | Dual writer: `update labels set workspace_id = …`. A's issue_labels rows then point at B's label. | workspace_id rejected. (T1) |
| **programs** | workspace_id, owner_id | **YES** (dual writer). owner_id accepts non-members. | Moved programs leave B's projects pointing into A. | workspace_id rejected (T1). owner_id must be a member (T2). |
| **projects** | workspace_id, lead_id, issue_counter | **YES** (dual writer). **R3 confirmed:** `set issue_counter = 0` makes issue inserts fail with 23505. lead_id accepts non-members. | Moving splits the project from its issues, states, and cycles. | workspace_id rejected (T1). issue_counter is written only by the issues trigger, and is forced to 0 on insert. lead_id must be a member. (T2) |
| **issues** | workspace_id, project_id, state_id, cycle_id, parent_id, reporter_id, assignee_id | No for tenant moves (the trigger re-derives workspace_id and rejects a project change). **R4 confirmed:** reporter_id is forgeable on insert and update. assignee_id accepts non-members. | | workspace_id rejected rather than silently re-derived (T1). reporter_id is set to `auth.uid()` on insert and cannot be reassigned afterwards. assignee_id must be a member. (T2) |
| **issue_dependencies** | workspace_id, predecessor_id, successor_id | Not for a single-tenant writer (the trigger validates endpoints on UPDATE). **YES for a dual writer**, who can re-point both endpoints into the other tenant, so the row silently changes tenant. | | workspace_id rejected, and the final-state guard catches a derived tenant change. Endpoints stay editable within the workspace. (T1) |
| **issue_activity** | workspace_id, issue_id, actor_id | **No** (provably harmless). There is no INSERT, UPDATE, or DELETE policy, so client writes are denied or affect 0 rows. | | Guards added so the invariant survives a future policy. (T1) |
| **workspaces** | id, created_by | No for tenancy (WITH CHECK on the new id plus FKs). **Yes** for attribution: any admin can rewrite created_by. | | id immutable. created_by not reassignable. (T1) |
| **profiles** | id, email | No for tenancy (`id = auth.uid()` on both sides). **Yes:** email is client-editable, so a user can spoof the identity shown to co-members. | | id immutable (T1). email not client-updatable (T2). |
| **All tables (grants)** | n/a | **YES.** The default privileges give `authenticated` TRUNCATE, which **bypasses RLS** (one user can wipe all tenants). Definer helpers are executable by PUBLIC and anon. | | Revoke TRUNCATE, TRIGGER, and REFERENCES. Revoke EXECUTE from PUBLIC and anon, then grant it back narrowly. (T2) |

## Decisions needed at Gate 1

The human picks one option per decision. Both options' ACs are specified, so the
build follows whichever is chosen.

### D1: Who may delete a project? (Recommend: **Option A**)
Deleting a project cascades to all of its issues, states, cycles, comments, and
activity. Today any writer, including a plain member, can do it.

| Option | Change (T2) | ACs |
|---|---|---|
| **A (recommended): owner/admin only** | Replace `projects_delete` with `using (has_workspace_role(workspace_id, array['owner','admin']))` | `projects: member delete is a no-op` (the row still exists), `projects: admin can delete a project` |
| B: unchanged (any writer) | None | `projects: member can delete a project` (documents the accepted behavior) |

### D2: Direct `members_insert` (Recommend: **Option A**)

| Option | Change | ACs |
|---|---|---|
| **A (recommended): keep `members_insert` for owner/admin now.** Remove it in the invitations story, when `accept_invitation()` and `add_agent()` exist. | None. Existing protections hold: only owners grant owner, and inserts are scoped to workspaces where the caller is owner or admin. | `members: admin cannot insert an owner` (42501), `members: admin can add a member`, `members: outsider cannot insert into another workspace` (42501) |
| B: drop `members_insert` now; memberships come only from RPCs | `drop policy members_insert` | `members: direct insert is denied for owners` (42501). **Note:** this leaves no way to add a member until invitations ship. It also breaks `core_schema.test.sql`, which adds Bob through a direct insert, so AC "34 existing assertions unchanged" would have to be relaxed. |

Recommendation rationale for D2: Option B removes a working, now-hardened
capability with nothing to replace it, and it forces edits to the existing
suite. Option A has the same security outcome once the protections below hold.

## Acceptance criteria → tests

- **T1 file:** `supabase/tests/tenant_hardening.test.sql`
- **T2 file:** `supabase/tests/write_hardening.test.sql`
- Labels in backticks are the exact `tests.assert_*` labels.
- SQLSTATEs are the expected values after the fix: 23514 is check_violation and
  42501 is insufficient_privilege / RLS.
- "No-op" means a 0-row effect, asserted as the superuser after
  `tests.logout()`.

### T1: immutability, workspace_id guards, membership

| AC | Check (binary) | Test label |
|---|---|---|
| AC1 | **R5 headline.** Mallory (Acme viewer, Evil owner) runs `update workspace_members set workspace_id = <acme> where user_id = <sam>` and gets 23514. Afterwards Sam is not an Acme member, and Mallory is still an Acme viewer. | `regression R5: cannot re-point a membership into another workspace`, `regression R5: sock account is not an acme member`, `regression R5: attacker is still an acme viewer` |
| AC2 | Outsider no-WHERE variant: `update workspace_members set workspace_id = <acme>, role = 'admin'` gives 23514. `set user_id = <alice>` gives 23514. | `members: outsider no-WHERE re-point is rejected`, `members: user_id is immutable` |
| AC3 | **Issue #3 exploit.** Mallory's no-WHERE `update comments set issue_id = <acme issue>, workspace_id = <acme ws>` gives 23514, and Alice sees 0 comments by Mallory. The WHERE form also gives 23514. | `regression #3: no-WHERE comment re-point is rejected`, `regression #3: acme owner sees no planted comment`, `regression #3: WHERE-form comment re-point is rejected` |
| AC4 | comments: `set issue_id` gives 23514, `set workspace_id` gives 23514, `set author_id = <other>` gives 23514. | `comments: issue_id is immutable`, `comments: workspace_id is immutable`, `comments: author_id cannot be reassigned` |
| AC5 | issue_labels: as a superuser (the policy is removed in T2, so the guard is tested directly), `set issue_id` gives 23514, `set label_id` gives 23514, `set workspace_id` gives 23514. | `issue_labels: issue_id is immutable`, `issue_labels: label_id is immutable`, `issue_labels: workspace_id is immutable` |
| AC6 | workflow_states and cycles: `set project_id = <acme project>` gives 23514. A dual writer's `set workspace_id = <evil> where …` gives 23514. An in-tenant move to another project gives 23514. | `workflow_states: project_id is immutable`, `workflow_states: workspace_id is immutable (dual writer)`, `cycles: project_id is immutable`, `cycles: workspace_id is immutable (dual writer)` |
| AC7 | programs, projects, labels: `set workspace_id` gives 23514, both for an outsider (no-WHERE) and for a dual writer (WHERE form). | `programs: workspace_id is immutable (outsider)`, `programs: workspace_id is immutable (dual writer)`, the same pair for `projects:` and `labels:` (R7) |
| AC8 | issues: `set workspace_id` gives 23514. `set project_id = <acme>` gives 23514. `set state_id = <acme state>` gives 23514. `set cycle_id = <acme cycle>` gives 23514. | `issues: workspace_id is immutable`, `issues: project_id cannot move across tenants`, `issues: state from another tenant is rejected`, `issues: cycle from another tenant is rejected` |
| AC9 | issue_dependencies: re-pointing one endpoint to Acme gives 23514. A dual writer re-pointing both endpoints from Evil into Acme gives 23514. An in-tenant re-point succeeds. | `issue_dependencies: cannot point at another tenant's issue`, `issue_dependencies: dual writer cannot move a dependency across tenants`, `issue_dependencies: in-tenant re-point still allowed` |
| AC10 | issue_activity: no-WHERE update and delete are no-ops, and insert gives 42501. | `issue_activity: client update is a no-op`, `issue_activity: client delete is a no-op`, `issue_activity: client insert is denied` |
| AC11 | workspaces: `set created_by` gives 23514. `set id` gives 23514. Mallory's no-WHERE rename changes only Evil. | `workspaces: created_by cannot be reassigned`, `workspaces: id is immutable`, `workspaces: no-WHERE update stays in own tenant` |
| AC12 | profiles: `set id = <alice>` gives 23514. A no-WHERE update changes only the caller's own profile. | `profiles: id is immutable`, `profiles: no-WHERE update touches only own profile` |
| AC13 | An admin cannot touch owner rows. Demote (WHERE), a no-WHERE demotion, and a delete are all no-ops on owner rows. | `members: admin cannot demote an owner`, `members: admin no-WHERE demotion leaves owners untouched`, `members: admin cannot remove an owner` |
| AC14 | Admins cannot grant owner, to others or to themselves (42501). | `members: admin cannot promote a member to owner`, `members: admin cannot promote self to owner` |
| AC15 | An owner can demote another owner. An owner can promote a member to owner, then demote themselves (transfer). | `members: owner can demote another owner`, `members: ownership transfer succeeds` |
| AC16 | Last owner: demote self, leave, a no-WHERE demote-all, and a delete-all each give 23514 at commit, and the owner is still present. | `members: last owner cannot demote self`, `members: last owner cannot leave`, `members: last owner cannot demote everyone at once`, `members: last owner cannot delete all members` |
| AC17 | The constraint is **deferred**. Inside one transaction, the sole owner's self-demotion succeeds at statement time. `set constraints workspace_members_keep_owner immediate` then gives 23514. | `members: owner check is deferred to commit` |
| AC18 | Deleting a workspace cascades (it is not blocked by the owner rule). Deleting a non-owner auth user succeeds and sets `author_id`/`actor_id` to null. | `members: workspace delete still cascades`, `guards: deleting a user nulls author_id and actor_id` |
| AC19 | Stub parity: after `tests.login(uid)`, `auth.uid()` and `auth.jwt() ->> 'sub'` both equal uid. | `stub: auth.jwt carries the sub claim` |
| AC20 | All 34 existing assertions still pass, with the file unchanged. | `supabase/tests/core_schema.test.sql` |
| AC21 | Test-first: before migration A exists, `tenant_hardening.test.sql` fails. | The failing output is pasted into the gate log ("T1 test-first") |

### T2: comments, labels, counter, reporter, assignees, profiles, grants, D1/D2

| AC | Check (binary) | Test label |
|---|---|---|
| AC22 | comments: a viewer (demoted after commenting) cannot edit or delete their own comment (no-op). An ex-member cannot either (no-op). A writer-author still can. | `comments: viewer cannot edit own comment`, `comments: viewer cannot delete own comment`, `comments: ex-member cannot edit own comment`, `comments: ex-member cannot delete own comment`, `comments: writer author can edit own comment` |
| AC23 | issue_labels: a client no-WHERE `update issue_labels set issue_id = <acme issue>, label_id = <acme label>` is a no-op. Alice can then still attach her label to her issue (no PK squatting). Delete plus insert works for writers. | `issue_labels: client update is a no-op`, `issue_labels: victim can still label own issue`, `issue_labels: relabel via delete and insert` |
| AC24 | **R3.** A writer's `update projects set issue_counter = 0` gives 23514, and the next issue insert succeeds with the next number. `insert into projects (…, issue_counter) values (…, 500)` stores 0. | `projects: issue_counter is not client-writable`, `projects: issue numbering continues after attempt`, `projects: issue_counter starts at 0` |
| AC25 | **R4.** An insert with `reporter_id = <alice>` by Mallory stores Mallory. `update issues set reporter_id = <other>` gives 23514. | `issues: reporter_id is forced to the caller on insert`, `issues: reporter_id cannot be reassigned` |
| AC26 | Person columns: setting `issues.assignee_id`, `projects.lead_id`, or `programs.owner_id` to a non-member gives 23514 (insert and update). Setting them to a member succeeds. A pre-existing stale value does not block unrelated edits. | `issues: assignee must be a workspace member`, `projects: lead must be a workspace member`, `programs: owner must be a workspace member`, `person columns: members are accepted`, `person columns: stale value does not block other edits` |
| AC27 | No membership oracle: Mallory inserting an issue or project into Acme with a lead or assignee set gets 42501 whether or not that user is an Acme member. | `person columns: outsider gets 42501 regardless of membership` |
| AC28 | profiles: `update profiles set email = 'x@y'` (own row) gives 23514. `display_name` and `avatar_url` remain editable. | `profiles: email is not client-updatable`, `profiles: display_name is editable` |
| AC29 | Grants: `truncate public.issues` as authenticated gives 42501. As anon, `select public.is_workspace_member(…)` and `select public.create_workspace(…)` give 42501. Authenticated can still call `create_workspace`. | `grants: authenticated cannot truncate`, `grants: anon cannot execute definer helpers`, `grants: anon cannot create workspaces`, `grants: authenticated can create workspaces` |
| AC30 | D1, Option A or B, per the D1 table. | per D1 table |
| AC31 | D2, Option A or B, per the D2 table. | per D2 table |
| AC32 | T1 and core assertions all still pass after migration B. | `npm run test:db` (all three files) |
| AC33 | Test-first: before migration B exists, `write_hardening.test.sql` fails. | The failing output is pasted into the gate log ("T2 test-first") |

## Design

### Migration A: `supabase/migrations/<ts>_harden_tenant_updates.sql` (T1)

#### A1. Guard functions (a pattern others will copy; see ADR question Q2)

All guard functions are `language plpgsql`, `set search_path = public`, and
**not** SECURITY DEFINER, because they read no tables. Column names come from
`TG_ARGV`. Comparison is `to_jsonb(old) -> col is distinct from to_jsonb(new) -> col`.
The trigger raises `23514` with message `'<table>.<col> cannot be changed'` (or
`'… reassigned'`).

| Function | Raises when |
|---|---|
| `public.forbid_workspace_change()` | `new.workspace_id is distinct from old.workspace_id` (no args) |
| `public.forbid_column_changes()` | Any arg column's value changes |
| `public.forbid_column_reassignment()` | Any arg column changes to a different **non-null** value. Clearing to NULL is allowed so FK `ON DELETE SET NULL` keeps working. |

Triggers are `BEFORE UPDATE … FOR EACH ROW`, with **no `UPDATE OF` list**. They
compare values, so clients that send the full row (supabase-js `.update()`,
`.upsert()`) with unchanged ids still work.

**Firing order (documented Postgres behavior: same-event BEFORE ROW triggers
fire alphabetically by name).** State this in a comment in the migration.
- `<table>_00_workspace_immutable` → `forbid_workspace_change()` fires
  **first**. A client-supplied workspace_id change is rejected before any
  derivation trigger could silently overwrite it.
- `<table>_zz_immutable` and `<table>_zz_no_reassign` fire **last** and see the
  final NEW row. `workspace_id` is listed again in `_zz_immutable` so that a
  tenant change *produced by re-derivation* is also rejected. Today the only
  case is issue_dependencies with both endpoints moved.

| Table | `_00_workspace_immutable` | `_zz_immutable` args | `_zz_no_reassign` args |
|---|---|---|---|
| workspaces | – (no workspace_id) | `id` | `created_by` |
| profiles | – | `id` | – |
| workspace_members | yes | `workspace_id`, `user_id` | – |
| programs | yes | `workspace_id` | – |
| projects | yes | `workspace_id` | – |
| workflow_states | yes | `workspace_id`, `project_id` | – |
| cycles | yes | `workspace_id`, `project_id` | – |
| labels | yes | `workspace_id` | – |
| issues | yes | `workspace_id` (project_id and number are already enforced by `issues_before_write`) | `reporter_id` |
| issue_labels | yes | `workspace_id`, `issue_id`, `label_id` | – |
| issue_dependencies | yes | `workspace_id` | – |
| comments | yes | `workspace_id`, `issue_id` | `author_id` |
| issue_activity | yes | `workspace_id`, `issue_id` | `actor_id` |

`author_id`, `reporter_id`, `actor_id`, and `created_by` are FK `ON DELETE SET
NULL`, so they use the reassignment variant ("immutable except cleared by the
FK"). A client still cannot null `author_id`, because the comments policy
requires `author_id = auth.uid()`. Every strictly guarded FK column is
`ON DELETE CASCADE`, so FK actions never update it.

#### A2. Derivation triggers on every INSERT OR UPDATE

Drop `workflow_states_inherit_ws` and `cycles_inherit_ws` (currently `insert or
update of project_id`). Recreate them with the same names as `before insert or
update`, calling the existing `inherit_project_workspace()`. The
`comments_inherit_ws` and `issue_labels_before_insert` triggers stay INSERT-only:
their parents are now immutable and workspace_id changes are rejected, so an
UPDATE-time derivation adds nothing.

#### A3. Membership policies

The `role` column referenced in USING is the **old** row, and in WITH CHECK the
**new** row.

```sql
drop policy members_update on public.workspace_members;
create policy members_update on public.workspace_members for update to authenticated
  using (
    public.has_workspace_role(workspace_id, array['owner','admin']::public.member_role[])
    and (role <> 'owner' or public.has_workspace_role(workspace_id, array['owner']::public.member_role[]))
  )
  with check (
    public.has_workspace_role(workspace_id, array['owner','admin']::public.member_role[])
    and (role <> 'owner' or public.has_workspace_role(workspace_id, array['owner']::public.member_role[]))
  );

drop policy members_delete on public.workspace_members;
create policy members_delete on public.workspace_members for delete to authenticated
  using (
    user_id = auth.uid()
    or (
      public.has_workspace_role(workspace_id, array['owner','admin']::public.member_role[])
      and (role <> 'owner' or public.has_workspace_role(workspace_id, array['owner']::public.member_role[]))
    )
  );
```

An admin acting on an owner row gets a silent 0-row no-op. This follows the
existing "viewer update is a no-op" convention. `members_insert` is unchanged
under D2 Option A.

#### A4. Last-owner invariant: deferred constraint trigger

```sql
create function public.workspace_members_keep_owner() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.role = 'owner'
     and exists (select 1 from public.workspaces where id = old.workspace_id)
     and not exists (select 1 from public.workspace_members
                     where workspace_id = old.workspace_id and role = 'owner')
  then
    raise exception 'a workspace must keep at least one owner' using errcode = '23514';
  end if;
  return null;
end;
$$;

create constraint trigger workspace_members_keep_owner
  after update or delete on public.workspace_members
  deferrable initially deferred
  for each row execute function public.workspace_members_keep_owner();
```

- **Deferred** means the check runs at commit and sees the transaction's final
  state, so multi-statement transfers and multi-row statements are judged on the
  outcome.
- **SECURITY DEFINER is mandatory.** After the last owner removes their own row,
  RLS would hide the workspace from them, and a non-definer check would wrongly
  conclude "workspace deleted".
- **Workspace deletion** is exempt because the workspace row is gone by commit.
- **Auth user deletion of a sole owner** fails at commit. That is intentional;
  see Q1.

#### A5. Test harness (same task: needed by T1's tests)

- `supabase/tests/_supabase_stub.sql`:
  - Add `auth.jwt()` with Supabase semantics:
    `coalesce(nullif(current_setting('request.jwt.claim', true), ''), nullif(current_setting('request.jwt.claims', true), ''))::jsonb`.
  - Redefine `auth.uid()` to
    `coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid`.
  - Keep `create role` lines first, because `scripts/test-db.sh` strips them on
    re-runs.
- `supabase/tests/_helpers.sql`:
  - `tests.login(uid)` also sets `request.jwt.claims` to
    `{"sub": uid, "role": "authenticated"}`, and keeps `request.jwt.claim.sub`
    for compatibility. `tests.logout()` clears both.
  - Add `tests.login_anon()`, which runs `set role anon` with empty claims.
    Grant usage and execute on `tests` to `anon`.
  - Add `tests.assert_fails_at_commit(sql, state, label)`, which runs
    `execute sql; set constraints all immediate;` inside the exception block.
    Deferred triggers would otherwise fire at the implicit commit, outside
    `assert_fails`, and abort the psql script.
  - Existing helper signatures are unchanged.

### Migration B: `supabase/migrations/<ts+1>_harden_writes.sql` (T2)

#### B1. comments policies

```sql
drop policy comments_update on public.comments;
create policy comments_update on public.comments for update to authenticated
  using (author_id = auth.uid() and public.can_write_workspace(workspace_id))
  with check (author_id = auth.uid()
              and public.is_workspace_member(workspace_id)       -- defense in depth
              and public.can_write_workspace(workspace_id));

drop policy comments_delete on public.comments;
create policy comments_delete on public.comments for delete to authenticated
  using ((author_id = auth.uid() and public.can_write_workspace(workspace_id))
         or public.has_workspace_role(workspace_id, array['owner','admin']::public.member_role[]));
```

#### B2. issue_labels
`drop policy issue_labels_update on public.issue_labels;` With no UPDATE policy,
RLS denies all client updates (0 rows). Relabeling is delete plus insert. The T1
guards remain for SECURITY DEFINER code paths.

#### B3. Client-read-only columns: `public.forbid_client_column_changes()`
This is a guard like A1 that raises 23514 when an arg column changes **and
`pg_trigger_depth() <= 1`**, meaning the update came from a client statement
rather than from inside another trigger. The trigger is named
`<table>_zz_client_readonly`.
- `projects` (`issue_counter`): `issues_before_write` increments it at trigger
  depth 2, so that path still works. **R3**
- `profiles` (`email`): a future auth.users → profiles email-sync trigger would
  run at depth ≥2 and still work.
- Also `projects_before_insert` (BEFORE INSERT): `new.issue_counter := 0`.

The alternative of column-level `GRANT UPDATE (…)` was rejected. It breaks
full-row `.update()` and `.upsert()` payloads even when the value is unchanged,
and every future column would need a grant.

#### B4. Reporter (R4)
`issues_set_reporter`, BEFORE INSERT on issues: `new.reporter_id := auth.uid();`
always. The value is null for service-role or seed callers. It cannot be
reassigned after insert (the A1 `_zz_no_reassign` guard). The existing test
`reporter defaults to current user` still passes.

#### B5. Person columns must be members: `public.check_person_columns()`
- SECURITY DEFINER, `set search_path = public`, args are column names.
- Trigger `<table>_zz_person_members`, BEFORE INSERT OR UPDATE, on
  `issues(assignee_id)`, `projects(lead_id)`, `programs(owner_id)`. The `zz`
  name puts it after `issues_before_write`, so the derived workspace_id is used.
- On INSERT, or on UPDATE where the column's value changed and is non-null,
  require
  `exists (select 1 from workspace_members where workspace_id = new.workspace_id and user_id = <value>)`,
  else raise 23514.
- **Oracle guard:** if `auth.uid() is not null and not public.is_workspace_member(new.workspace_id)`,
  return NEW without checking, and let RLS WITH CHECK reject with 42501.
  Without this, an outsider could learn another tenant's membership from
  23514 vs 42501 (AC27). Service-role callers (uid null) are still validated.
- Stale values (a member removed later) are not re-checked unless the column
  changes (AC26).

#### B6. Grants
```sql
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, trigger, references on tables from anon, authenticated;

revoke execute on all functions in schema public from public, anon;
alter default privileges in schema public revoke execute on functions from public, anon;
grant execute on function
  public.is_workspace_member(uuid),
  public.has_workspace_role(uuid, public.member_role[]),
  public.can_write_workspace(uuid),          -- policies evaluate these as the caller
  public.create_workspace(text, text)
  to authenticated;
revoke execute on function <every trigger function, including the new ones> from authenticated;
```
Trigger functions do not need EXECUTE at fire time (Postgres checks it only at
`CREATE TRIGGER`). The full suite passing after this migration proves it
(AC32). `ALTER DEFAULT PRIVILEGES` applies to objects created later by the role
that runs the migration. In hosted Supabase, that is `postgres`.

#### B7. D1 / D2
Implement the chosen options per the decision tables.

### Server / UI
None. Errors surface as Postgres 23514 or 42501 through the Supabase client.
Admin-on-owner and viewer-on-comment are 0-row no-ops, so future member and
comment APIs must check affected row counts and map "must keep at least one
owner" to a user-facing message.

### Agent/API path
No new capability. Agents act as authenticated principals through the same RLS
and triggers. Nothing is exempted for agent callers.

## Tenancy & security

- **Invariant:** a row's `workspace_id` never changes after INSERT, on any
  table, for any caller. This is enforced by triggers, which bind even RLS-exempt
  roles and future SECURITY DEFINER code. Parent links never cross a workspace,
  and links that make no product sense to move never change.
- **Membership role matrix after the fix:**

  | Action | owner | admin | member/viewer |
  |---|---|---|---|
  | Change a non-owner's role (not to owner) | yes | yes | no |
  | Grant owner | yes | 42501 | no |
  | Change or remove an owner row | yes | no-op | no |
  | Remove a non-owner | yes | yes | self only (leave) |
  | Change workspace_id / user_id | 23514 | 23514 | 23514 |
  | End a transaction with zero owners | 23514 | – | – |

- **Abuse cases with tests:** viewer→admin escalation via a sock account (R5);
  outsider membership re-pointing; replay of leaked ids through no-WHERE and
  WHERE updates on every table; dual-writer tenant moves (R7 and others); PK
  squatting on issue_labels; counter-reset DoS (R3); forged reporter (R4);
  assigning outsiders; a membership oracle through definer triggers (AC27);
  cross-tenant wipe through TRUNCATE; anon calling definer helpers;
  viewers and ex-members writing old comments.
- **Prompt injection:** not applicable (no AI surface).

## Tasks

Split into two tasks, each sized at about 1 day or less. Both belong to
`database-engineer` and are sequential, because migration B depends on the
guard functions in A. Each task commits its failing tests first, then the
migration (`fix(#3): …`).

| # | Owner agent | Files | Depends on | Parallel? | Verify |
|---|---|---|---|---|---|
| T1 | database-engineer | `supabase/tests/_supabase_stub.sql`, `supabase/tests/_helpers.sql`, `supabase/tests/tenant_hardening.test.sql` (new), `supabase/migrations/<ts>_harden_tenant_updates.sql` (new) | Gate 1 | No | First, with only the harness and test file present: `DATABASE_URL="postgres://postgres@localhost:54329/postgres?host=/tmp" npm run test:db` **fails** on `tenant_hardening`. core_schema must still pass with the new harness. Paste the output into the gate log. Then with the migration: the same command passes. |
| T2 | database-engineer | `supabase/tests/write_hardening.test.sql` (new), `supabase/migrations/<ts+1>_harden_writes.sql` (new) | T1, D1, D2 | No | Same two-step test-first, then green across all three test files. |
| T3 | **Human-approved doc fix** (see note) | `CLAUDE.md`, Commands block | – | Yes | Review only |

**T3 note.** `CLAUDE.md` says `npm run verify # all of the above except dev`, but
`verify` does not run `test:db`. It also runs `test:hooks`, which is not
listed. CI is correct: `.github/workflows/ci.yml` runs `scripts/test-db.sh` as
its own `database` job. Per the orchestrator, `verify` stays as it is. Proposed
wording:
`npm run verify   # lint, typecheck, unit, hook tests, build. NOT test:db: run it separately (CI runs it as its own job)`.
`CLAUDE.md` is outside every engineer agent's write scope (`database-engineer`
writes only `supabase/`), and it is a project-instruction file. This edit needs
explicit human approval at Gate 1. A human or the orchestrator applies it only
after that approval. The database-engineer's verify command in T1 and T2 is
`npm run test:db`, **not** `npm run verify`.

### Test file conventions (T1 and T2)
- The runner gives each `*.test.sql` file a fresh database, so each file builds
  its own fixtures. Start with `\set ON_ERROR_STOP on`.
- Users: alice (Acme owner), carol (second Acme owner), dave (Acme admin),
  erin (Acme member, comment author), mallory (**Acme viewer** and Evil owner),
  sam (Mallory's sock account, Evil admin), trent (writer in both workspaces),
  frank (Acme member, deleted in AC18). A pure outsider is created via a second
  workspace with no Acme membership.
- Capture Acme ids as superuser with `set_config('test.*', …)`, then replay them
  as the attacker.
- Every re-pointing attack is tested in the **no-WHERE form**. Where the WHERE
  form behaves differently (R5, issue #3), test both.
- Assert silent outcomes as superuser after `tests.logout()`.
- Wrap destructive membership scenarios in `begin; … rollback;`. Use
  `tests.assert_fails_at_commit` for deferred-trigger failures.
- Tests that already pass against the current schema (issues single-tenant,
  issue_activity, profiles id, single-tenant dependencies) are expected to pass.
  They are regression guards. Every other new test must fail before its
  migration exists.

## Risks / rollout / out of scope

**Risks**
- **Trigger-name ordering (`_00_` / `_zz_`):** a new BEFORE UPDATE trigger
  whose name sorts outside those bounds weakens the guarantee. Document the
  convention in the migration and in an ADR (Q2).
- **`pg_trigger_depth()` trust boundary:** any trigger we write that updates
  `projects.issue_counter` or `profiles.email` is trusted. Clients cannot create
  triggers (TRIGGER privilege revoked, no CREATE on public).
- **Sole-owner account deletion is blocked** (Q1).
- **No-op semantics** for admin-on-owner and viewer-on-comment: APIs must check
  row counts.
- **Default privilege changes** affect every future migration. New RPCs must
  `grant execute … to authenticated` explicitly. That pattern belongs in the
  ADR.

**Rollout:** nothing is deployed and there is no data. Both migrations must
merge before any environment holds real data. A human applies production
migrations.

**Out of scope**
- Activity attribution columns and ids in diffs (ADR-0010).
- Claim-aware helpers (INT-01a / ADR-0005).
- Invitations and `accept_invitation()`, and agent principals / `add_agent()`.
  D2 Option B is deferred to the invitations story.
- An account-deletion flow and orphan handling for users who own workspaces.
- Definer-trigger error-code oracles that already exist on INSERT (for example
  `project not found` 23503 vs 42501). Recommend a follow-up review.
- `display_name` and `avatar_url` content (user-controlled by design).
- Everything else in the PRDs.

**Questions for the approver**
- **Q1 (confirm default, non-blocking):** the last-owner constraint also blocks
  deleting the auth user of a sole owner. The default is strict: transfer
  ownership or delete the workspace first. The alternative, exempting
  `auth.uid() is null`, allows ownerless workspaces.
- **Q2 (non-blocking for build, needed before merge):** the guard-trigger naming
  convention, the "workspace_id immutable after insert" invariant, the
  `pg_trigger_depth()` client-read-only pattern, and the default-privilege
  revocations will be copied by future tables. That warrants an ADR amending
  ADR-0002. 0005 and 0010 are reserved, so it takes the next free number. The
  architect was told to write only this spec; approve the ADR as a docs
  follow-up.
- **D1, D2:** see "Decisions needed at Gate 1".

## Gate log
| Gate | Verdict | Date | Notes |
|---|---|---|---|
| Spec approval (human), D1, D2, Q1, T3 | APPROVED | 2026-12-02 | D1: Option A (project delete owner/admin only). D2: Option A (keep hardened members_insert for owner/admin until invitations). Q1: strict last-owner rule. T3: CLAUDE.md fix approved, applied by orchestrator. ADR for guard-trigger conventions approved. |
| T1 test-first failure (AC21) | FAILED as required, then PASSED | 2026-12-02 | **Pre-fix** (`DATABASE_URL=... npm run test:db`, no migration A): `# core_schema.test.sql` 34 ok (unchanged, AC20); `# tenant_hardening.test.sql` 2 ok (stub) then `ERROR: FAIL: regression R5: cannot re-point a membership into another workspace (statement succeeded, expected SQLSTATE 23514)`; `Database tests FAILED.` (exit 1). Runner stops at first failure, so a copy with ON_ERROR_STOP off was also run: 36 of 61 assertions FAIL (R5 re-point, outsider no-WHERE, user_id, #3 comment plant x2, comments x3, issue_labels x3, workflow_states/cycles x6, programs/projects/labels x6, issues.workspace_id, dual-writer dependency, workspaces x2, profiles.id, admin vs owner x3, last-owner x4, deferred constraint missing 42704); 25 pass pre-fix as regression guards (R5 aftermath, single-tenant issue/dependency checks, issue_activity x3, admin-promote 42501 x2, owner demote, transfer, cascades, stub). **Post-fix** (migration `20261202000100_harden_tenant_updates.sql`): `# core_schema.test.sql` 34 ok; `# tenant_hardening.test.sql` 61 ok; `All database tests passed.` |
| T2 test-first failure (AC33) | FAILED as required, then PASSED | 2026-12-02 | **Pre-fix** (`DATABASE_URL=... npm run test:db`, no migration B): `# core_schema.test.sql` 34 ok; `# tenant_hardening.test.sql` 61 ok; `# write_hardening.test.sql` `ERROR: FAIL: comments: viewer cannot edit own comment (expected vera original, got vera hacked)`; `Database tests FAILED.` (exit 1). Runner stops at first failure, so a copy with ON_ERROR_STOP off was also run: 26 of 68 assertions FAIL (comments viewer edit/delete x2, issue_counter x3, reporter x2, person columns x6, profiles.email, grants x9: TRUNCATE x3, anon execute x2, authenticated execute list, new-object defaults x3, D1 project delete x3), and the no-WHERE issue_labels update aborts with 23514 from the T1 guard instead of being a 0-row no-op (the T1 guard fires because the UPDATE policy still exists); 42 pass pre-fix as regression guards (ex-member comment no-ops, writer edit, oracle 42501 x12 for olive/mallory, anon create_workspace, D2 members insert x4, create_workspace, etc). **Post-fix** (migration `20261202000200_harden_writes.sql`): `# core_schema.test.sql` 34 ok; `# tenant_hardening.test.sql` 61 ok; `# write_hardening.test.sql` 68 ok; `All database tests passed.` (163 assertions) |
| Repair loop 1 | QA F1/F2/F3 FIXED | 2026-12-03 | Migration `20261202000300_harden_trust_boundary.sql`. **Pre-fix** (migration C removed, QA file run with ON_ERROR_STOP off): F1 temp-trigger update succeeds, F2 `reporter_id` and `created_by` cleared by clients succeed, F3 second concurrent demotion not rejected (workspace left ownerless). **Post-fix** (`DATABASE_URL=postgres://postgres@localhost:54329/postgres?host=/tmp npm run test:db`): core_schema 34 ok; qa_adversarial 168 ok; tenant_hardening 61 ok; trust_boundary 17 ok (new: legitimate paths); write_hardening 68 ok; `All database tests passed.` Also passes over TCP (`127.0.0.1`). |
| QA | FAIL → PASS | 2026-12-03 | Run 1 FAIL: F1 forgeable pg_trigger_depth trust boundary, F2 attribution erasable via NULL, F3 last-owner write-skew race (47 mutations, 43 killed, 4 benign redundancy). Repair loop 1 fixed all three. Re-run PASS: F1/F2/F3 mutants each fail their test; F3 stable 5/5; bypass attempts R1–R6 (SET ROLE, temp SECURITY DEFINER, views, upserts, service_role reachability) all denied; 381 DB assertions over socket and CI-shaped TCP. |
| Security repair loop 1 | Blocker + low items FIXED | 2026-12-03 | Migration `20261202000400_harden_sequences_and_locks.sql`, tests `sequence_hardening.test.sql`. Blocker: client roles could `setval`/read `issue_activity_id_seq` (breaks all issue writes cross-tenant). Pre-fix: sequence catalog scan FAILED (authenticated holds grants). Post-fix: revoked on all public sequences plus default privileges; setval/nextval/last_value give 42501; new sequences get no client grants; issue insert/update still log activity. Also L1 (`FOR NO KEY UPDATE`, READ COMMITTED noted), L3 (definer search_path `public, pg_temp`), L4 (no CREATE on public), L5 (`scripts/test-db.sh` host allow-list), L6 (ADR note). Follow-ups M1/M2/M3/L2/created_at listed in ADR-0016. Post-fix `npm run test:db` passes all files over socket and TCP 127.0.0.1. |
| Security | REJECT → APPROVE | 2026-12-03 | Run 1 REJECT: client roles had ALL on public sequences (setval on issue_activity_id_seq halts issue writes for every tenant). Security repair loop 1: sequences revoked (incl. defaults), FOR NO KEY UPDATE owner lock, pg_temp-last search_path, no CREATE on public, localhost-only test-db.sh guard. Re-review APPROVE: verified ACLs, lock serialization, catalog. Follow-ups M1–M3, L2, created_at, hosted-Supabase smoke test and function-grant catalog test recorded in ADR-0016. |
| Code review | APPROVE | 2026-12-03 | No blockers. All 33 ACs mapped to code + test; 4 migrations compose (50 triggers bound, ACLs preserved through create or replace). 8 WARNs (trigger-name convention unchecked, F3 test can false-pass on slow runners, per-write trigger cost, REPEATABLE READ caveat, global default-privilege revoke needs a tracked release gate, stale QA comments, duplicated test helpers, test-first not visible in git history) tracked as follow-up issue. Diff ~3.2k lines (476 production SQL), size accepted. |
