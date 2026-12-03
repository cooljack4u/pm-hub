-- SEC-01 (#3), migration C (repair loop 1): QA findings F1, F2, F3.
-- See specs/3-tenant-repointing-hardening.md and ADR-0016.
--
-- Trust boundary: the EXECUTING ROLE, not trigger depth. Client requests run as
-- 'authenticated' or 'anon'. SECURITY DEFINER functions (issues_before_write,
-- handle_new_user, ...) run as their owner, and Postgres referential actions
-- (ON DELETE SET NULL) run as the referencing table's owner. A function a client
-- creates itself (e.g. in pg_temp) runs as the client, however deeply nested.
-- The checks are inlined (no helper call) because clients have no EXECUTE on
-- public functions and a nested call would run as the client.

-- F1. Trigger-maintained columns: reject whenever current_user is a client role.
create or replace function public.forbid_client_column_changes() returns trigger
language plpgsql set search_path = public as $$
declare
  col text;
begin
  if current_user in ('authenticated', 'anon') then
    foreach col in array tg_argv loop
      if to_jsonb(old) -> col is distinct from to_jsonb(new) -> col then
        raise exception '%.% cannot be changed by clients', tg_table_name, col using errcode = '23514';
      end if;
    end loop;
  end if;
  return new;
end;
$$;

-- F2. Attribution columns: a change to another non-null value is always
-- rejected; clearing to NULL is allowed only for non-client roles, i.e. FK
-- ON DELETE SET NULL actions, never an ordinary client UPDATE.
create or replace function public.forbid_column_reassignment() returns trigger
language plpgsql set search_path = public as $$
declare
  col text;
begin
  foreach col in array tg_argv loop
    if to_jsonb(old) -> col is distinct from to_jsonb(new) -> col
       and (to_jsonb(new) -> col <> 'null'::jsonb or current_user in ('authenticated', 'anon'))
    then
      raise exception '%.% cannot be reassigned', tg_table_name, col using errcode = '23514';
    end if;
  end loop;
  return new;
end;
$$;

-- F3. Last-owner rule: serialize per workspace before re-counting. The deferred
-- check used to read a snapshot that could not see another transaction's
-- uncommitted demotion (write skew). FOR UPDATE on the workspace row makes
-- concurrent checks for one workspace run one at a time; the count below is a
-- separate statement, so under READ COMMITTED it takes a fresh snapshot after the
-- lock is granted and sees everything the previous holder committed. If the
-- workspace is gone (deleted by this or a committed transaction) no row is
-- locked and the check is skipped, so workspace-delete cascades still work.
create or replace function public.workspace_members_keep_owner() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  ws uuid;
begin
  if old.role <> 'owner' then
    return null;
  end if;
  select id into ws from public.workspaces where id = old.workspace_id for update;
  if ws is not null
     and not exists (select 1 from public.workspace_members
                     where workspace_id = old.workspace_id and role = 'owner')
  then
    raise exception 'a workspace must keep at least one owner' using errcode = '23514';
  end if;
  return null;
end;
$$;
