-- SEC-01 (#3), migration B: write-integrity and grant hardening.
-- See specs/3-tenant-repointing-hardening.md and ADR-0016. Builds on migration A
-- (20261202000100), whose trigger naming convention applies here:
--   <table>_00_workspace_immutable fires first; every other BEFORE trigger sorts
--   between '00' and 'zz'; <table>_zz_* guards fire last and see the final NEW row.

-- ---------------------------------------------------------------------------
-- B1. comments: only a current writer may edit or delete their own comment.
-- Admins and owners can still moderate (delete) any comment.
-- ---------------------------------------------------------------------------
drop policy comments_update on public.comments;
create policy comments_update on public.comments for update to authenticated
  using (author_id = auth.uid() and public.can_write_workspace(workspace_id))
  with check (
    author_id = auth.uid()
    and public.is_workspace_member(workspace_id)
    and public.can_write_workspace(workspace_id)
  );

drop policy comments_delete on public.comments;
create policy comments_delete on public.comments for delete to authenticated
  using (
    (author_id = auth.uid() and public.can_write_workspace(workspace_id))
    or public.has_workspace_role(workspace_id, array['owner', 'admin']::public.member_role[])
  );

-- ---------------------------------------------------------------------------
-- B2. issue_labels: no client UPDATE. Relabeling is delete plus insert, which
-- removes primary-key squatting. The migration A guards still cover definer code.
-- ---------------------------------------------------------------------------
drop policy issue_labels_update on public.issue_labels;

-- ---------------------------------------------------------------------------
-- B3. Trigger-maintained columns are not client-writable.
-- Trusted triggers update them one level deeper (pg_trigger_depth() >= 2), e.g.
-- issues_before_write incrementing projects.issue_counter. Clients cannot create
-- triggers (TRIGGER privilege is revoked below, no CREATE on public).
-- ---------------------------------------------------------------------------
create function public.forbid_client_column_changes() returns trigger
language plpgsql set search_path = public as $$
declare
  col text;
begin
  if pg_trigger_depth() <= 1 then
    foreach col in array tg_argv loop
      if to_jsonb(old) -> col is distinct from to_jsonb(new) -> col then
        raise exception '%.% cannot be changed by clients', tg_table_name, col using errcode = '23514';
      end if;
    end loop;
  end if;
  return new;
end;
$$;

create trigger projects_zz_client_readonly before update on public.projects
  for each row execute function public.forbid_client_column_changes('issue_counter');
create trigger profiles_zz_client_readonly before update on public.profiles
  for each row execute function public.forbid_client_column_changes('email');

create function public.projects_force_counter() returns trigger
language plpgsql set search_path = public as $$
begin
  new.issue_counter := 0;
  return new;
end;
$$;

create trigger projects_before_insert before insert on public.projects
  for each row execute function public.projects_force_counter();

-- ---------------------------------------------------------------------------
-- B4. Reporter is always the caller on insert (null for service/seed callers),
-- and cannot be reassigned afterwards (issues_zz_no_reassign from migration A).
-- ---------------------------------------------------------------------------
create function public.issues_set_reporter() returns trigger
language plpgsql set search_path = public as $$
begin
  new.reporter_id := auth.uid();
  return new;
end;
$$;

create trigger issues_set_reporter before insert on public.issues
  for each row execute function public.issues_set_reporter();

-- ---------------------------------------------------------------------------
-- B5. Person columns must reference workspace members.
-- Checked on INSERT, or on UPDATE when the value changes to non-null; stale
-- values are not re-checked. Membership-oracle rule: a caller who cannot write
-- to the target workspace gets no answer here (RLS then rejects with 42501), so
-- error codes never reveal who belongs to another tenant. The guard uses
-- can_write_workspace (stricter than is_workspace_member) so that even a viewer,
-- who cannot write anyway, sees 42501 rather than 23514. Callers with no
-- auth.uid() (service role, seeds) are still validated.
-- ---------------------------------------------------------------------------
create function public.check_person_columns() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  col text;
  val uuid;
begin
  if auth.uid() is not null and not public.can_write_workspace(new.workspace_id) then
    return new;
  end if;
  foreach col in array tg_argv loop
    val := (to_jsonb(new) ->> col)::uuid;
    if val is null then
      continue;
    end if;
    if tg_op = 'UPDATE' and val is not distinct from (to_jsonb(old) ->> col)::uuid then
      continue;
    end if;
    if not exists (
      select 1 from public.workspace_members
      where workspace_id = new.workspace_id and user_id = val
    ) then
      raise exception '%.% must be a member of the workspace', tg_table_name, col using errcode = '23514';
    end if;
  end loop;
  return new;
end;
$$;

create trigger issues_zz_person_members before insert or update on public.issues
  for each row execute function public.check_person_columns('assignee_id');
create trigger projects_zz_person_members before insert or update on public.projects
  for each row execute function public.check_person_columns('lead_id');
create trigger programs_zz_person_members before insert or update on public.programs
  for each row execute function public.check_person_columns('owner_id');

-- ---------------------------------------------------------------------------
-- B6. Grants.
-- TRUNCATE bypasses RLS; TRIGGER and REFERENCES are never needed by clients.
-- ---------------------------------------------------------------------------
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public
  revoke truncate, trigger, references on tables from anon, authenticated;

-- EXECUTE: nothing is callable by clients unless granted below. PUBLIC's implicit
-- EXECUTE on new functions is a global default (not per schema), so it is revoked
-- globally for the role running migrations as well.
revoke execute on all functions in schema public from public, anon, authenticated;
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;

-- Callable by signed-in users: the RLS helpers (policies evaluate them as the
-- caller) and the create_workspace RPC. Trigger functions need no grant:
-- Postgres checks EXECUTE only at CREATE TRIGGER. Every future RPC must be
-- granted to authenticated explicitly.
grant execute on function
  public.is_workspace_member(uuid),
  public.has_workspace_role(uuid, public.member_role[]),
  public.can_write_workspace(uuid),
  public.create_workspace(text, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- B7. D1 (Option A): only owners and admins delete projects, because the delete
-- cascades to issues, states, cycles, comments and activity.
-- D2 (Option A): members_insert is kept unchanged for owner/admin (only owners
-- can grant owner); revisit when invitations ship.
-- ---------------------------------------------------------------------------
drop policy projects_delete on public.projects;
create policy projects_delete on public.projects for delete to authenticated
  using (public.has_workspace_role(workspace_id, array['owner', 'admin']::public.member_role[]));
