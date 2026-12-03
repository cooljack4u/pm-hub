-- SEC-01 (#3), migration A: UPDATE can no longer re-point rows across tenants,
-- and workspace membership can no longer be used to escalate or orphan a tenant.
-- See specs/3-tenant-repointing-hardening.md.
--
-- TRIGGER NAMING CONVENTION (relied on for correctness).
-- BEFORE ROW triggers for the same event fire in alphabetical order of name.
--   <table>_00_workspace_immutable  fires FIRST: a client-supplied workspace_id
--                                   change is rejected before any derivation
--                                   trigger could silently overwrite it.
--   <table>_zz_immutable            fire LAST and see the final NEW row, so a
--   <table>_zz_no_reassign          tenant change produced by re-derivation is
--                                   also rejected.
-- Any new BEFORE UPDATE trigger must sort between '00' and 'zz'.

-- ---------------------------------------------------------------------------
-- A1. Guard functions. Not SECURITY DEFINER: they read no tables.
-- ---------------------------------------------------------------------------
create function public.forbid_workspace_change() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.workspace_id is distinct from old.workspace_id then
    raise exception '%.workspace_id cannot be changed', tg_table_name using errcode = '23514';
  end if;
  return new;
end;
$$;

-- Columns named in TG_ARGV may never change.
create function public.forbid_column_changes() returns trigger
language plpgsql set search_path = public as $$
declare
  col text;
begin
  foreach col in array tg_argv loop
    if to_jsonb(old) -> col is distinct from to_jsonb(new) -> col then
      raise exception '%.% cannot be changed', tg_table_name, col using errcode = '23514';
    end if;
  end loop;
  return new;
end;
$$;

-- Columns named in TG_ARGV may not change to a different non-null value. Clearing
-- to NULL stays allowed so FK ON DELETE SET NULL keeps working.
create function public.forbid_column_reassignment() returns trigger
language plpgsql set search_path = public as $$
declare
  col text;
begin
  foreach col in array tg_argv loop
    if to_jsonb(new) -> col <> 'null'::jsonb
       and to_jsonb(old) -> col is distinct from to_jsonb(new) -> col then
      raise exception '%.% cannot be reassigned', tg_table_name, col using errcode = '23514';
    end if;
  end loop;
  return new;
end;
$$;

do $$
declare
  t text;
begin
  foreach t in array array[
    'workspace_members', 'programs', 'projects', 'workflow_states', 'cycles', 'labels',
    'issues', 'issue_labels', 'issue_dependencies', 'comments', 'issue_activity'
  ] loop
    execute format(
      'create trigger %1$s_00_workspace_immutable before update on public.%1$s
         for each row execute function public.forbid_workspace_change()', t);
  end loop;
end;
$$;

create trigger workspaces_zz_immutable before update on public.workspaces
  for each row execute function public.forbid_column_changes('id');
create trigger workspaces_zz_no_reassign before update on public.workspaces
  for each row execute function public.forbid_column_reassignment('created_by');

create trigger profiles_zz_immutable before update on public.profiles
  for each row execute function public.forbid_column_changes('id');

create trigger workspace_members_zz_immutable before update on public.workspace_members
  for each row execute function public.forbid_column_changes('workspace_id', 'user_id');
create trigger programs_zz_immutable before update on public.programs
  for each row execute function public.forbid_column_changes('workspace_id');
create trigger projects_zz_immutable before update on public.projects
  for each row execute function public.forbid_column_changes('workspace_id');
create trigger workflow_states_zz_immutable before update on public.workflow_states
  for each row execute function public.forbid_column_changes('workspace_id', 'project_id');
create trigger cycles_zz_immutable before update on public.cycles
  for each row execute function public.forbid_column_changes('workspace_id', 'project_id');
create trigger labels_zz_immutable before update on public.labels
  for each row execute function public.forbid_column_changes('workspace_id');
create trigger issues_zz_immutable before update on public.issues
  for each row execute function public.forbid_column_changes('workspace_id');
create trigger issues_zz_no_reassign before update on public.issues
  for each row execute function public.forbid_column_reassignment('reporter_id');
create trigger issue_labels_zz_immutable before update on public.issue_labels
  for each row execute function public.forbid_column_changes('workspace_id', 'issue_id', 'label_id');
create trigger issue_dependencies_zz_immutable before update on public.issue_dependencies
  for each row execute function public.forbid_column_changes('workspace_id');
create trigger comments_zz_immutable before update on public.comments
  for each row execute function public.forbid_column_changes('workspace_id', 'issue_id');
create trigger comments_zz_no_reassign before update on public.comments
  for each row execute function public.forbid_column_reassignment('author_id');
create trigger issue_activity_zz_immutable before update on public.issue_activity
  for each row execute function public.forbid_column_changes('workspace_id', 'issue_id');
create trigger issue_activity_zz_no_reassign before update on public.issue_activity
  for each row execute function public.forbid_column_reassignment('actor_id');

-- ---------------------------------------------------------------------------
-- A2. Derive workspace_id from the project on every INSERT OR UPDATE.
-- ---------------------------------------------------------------------------
drop trigger workflow_states_inherit_ws on public.workflow_states;
create trigger workflow_states_inherit_ws before insert or update on public.workflow_states
  for each row execute function public.inherit_project_workspace();
drop trigger cycles_inherit_ws on public.cycles;
create trigger cycles_inherit_ws before insert or update on public.cycles
  for each row execute function public.inherit_project_workspace();

-- ---------------------------------------------------------------------------
-- A3. Membership policies: owner rows are owner-only.
-- ---------------------------------------------------------------------------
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

-- ---------------------------------------------------------------------------
-- A4. A workspace keeps at least one owner (checked at commit).
-- SECURITY DEFINER is mandatory: once the last owner removes their own row, RLS
-- would hide the workspace from them and a non-definer check would conclude it
-- was deleted. Workspace deletion is exempt because the row is gone by commit.
-- ---------------------------------------------------------------------------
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
