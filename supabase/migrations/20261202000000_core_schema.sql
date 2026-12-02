-- pm-hub core schema
--
-- Hierarchy:  workspace → program → project → issue (epic → story/task/bug → subtask)
-- Planning:   cycles (sprints), workflow states per project, dependencies (Gantt)
-- Every tenant-owned row carries workspace_id so row-level security is a single
-- membership check per table.

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------
create type public.member_role as enum ('owner', 'admin', 'member', 'viewer');
create type public.state_category as enum ('backlog', 'unstarted', 'started', 'completed', 'canceled');
create type public.issue_type as enum ('epic', 'story', 'task', 'bug', 'subtask');
create type public.dependency_type as enum ('finish_to_start', 'start_to_start', 'finish_to_finish', 'start_to_finish');
create type public.lifecycle_status as enum ('planned', 'active', 'paused', 'completed', 'canceled');

-- ---------------------------------------------------------------------------
-- Profiles (one per auth user)
-- ---------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text,
  display_name text,
  avatar_url text,
  created_at timestamptz not null default now()
);

create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, display_name)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data ->> 'display_name', split_part(new.email, '@', 1))
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Workspaces & membership
-- ---------------------------------------------------------------------------
create table public.workspaces (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 100),
  slug text not null unique check (slug ~ '^[a-z0-9]([a-z0-9-]{0,46}[a-z0-9])?$'),
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.workspace_members (
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role public.member_role not null default 'member',
  created_at timestamptz not null default now(),
  primary key (workspace_id, user_id)
);
create index workspace_members_user_idx on public.workspace_members (user_id);

-- Membership helpers. SECURITY DEFINER so policies on workspace_members itself
-- don't recurse.
create function public.is_workspace_member(ws uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.workspace_members
    where workspace_id = ws and user_id = auth.uid()
  );
$$;

create function public.has_workspace_role(ws uuid, roles public.member_role[]) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.workspace_members
    where workspace_id = ws and user_id = auth.uid() and role = any (roles)
  );
$$;

create function public.can_write_workspace(ws uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.has_workspace_role(ws, array['owner', 'admin', 'member']::public.member_role[]);
$$;

-- Workspaces are created through this RPC so the creator becomes owner in the
-- same transaction (and can read the row back under RLS).
create function public.create_workspace(p_name text, p_slug text) returns public.workspaces
language plpgsql security definer set search_path = public as $$
declare
  ws public.workspaces;
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  insert into public.workspaces (name, slug, created_by)
  values (trim(p_name), lower(trim(p_slug)), auth.uid())
  returning * into ws;
  insert into public.workspace_members (workspace_id, user_id, role)
  values (ws.id, auth.uid(), 'owner');
  return ws;
end;
$$;

-- ---------------------------------------------------------------------------
-- Programs & projects
-- ---------------------------------------------------------------------------
create table public.programs (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 200),
  description text,
  owner_id uuid references auth.users (id) on delete set null,
  status public.lifecycle_status not null default 'planned',
  start_date date,
  target_date date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (target_date is null or start_date is null or target_date >= start_date)
);
create index programs_workspace_idx on public.programs (workspace_id);

create table public.projects (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  program_id uuid references public.programs (id) on delete set null,
  key text not null check (key ~ '^[A-Z][A-Z0-9]{1,9}$'),
  name text not null check (length(trim(name)) between 1 and 200),
  description text,
  lead_id uuid references auth.users (id) on delete set null,
  status public.lifecycle_status not null default 'planned',
  start_date date,
  target_date date,
  issue_counter integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (workspace_id, key),
  check (target_date is null or start_date is null or target_date >= start_date)
);
create index projects_workspace_idx on public.projects (workspace_id);
create index projects_program_idx on public.projects (program_id);

-- ---------------------------------------------------------------------------
-- Workflow states, cycles, labels
-- ---------------------------------------------------------------------------
create table public.workflow_states (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  project_id uuid not null references public.projects (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 50),
  category public.state_category not null,
  position integer not null default 0,
  color text not null default '#94a3b8',
  unique (project_id, name)
);
create index workflow_states_project_idx on public.workflow_states (project_id, position);

create table public.cycles (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  project_id uuid not null references public.projects (id) on delete cascade,
  name text not null,
  goal text,
  start_date date not null,
  end_date date not null,
  created_at timestamptz not null default now(),
  check (end_date >= start_date)
);
create index cycles_project_idx on public.cycles (project_id, start_date);

create table public.labels (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 50),
  color text not null default '#64748b',
  unique (workspace_id, name)
);

-- ---------------------------------------------------------------------------
-- Issues
-- ---------------------------------------------------------------------------
create table public.issues (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  project_id uuid not null references public.projects (id) on delete cascade,
  number integer not null,
  type public.issue_type not null default 'task',
  title text not null check (length(trim(title)) between 1 and 500),
  description text,
  state_id uuid not null references public.workflow_states (id),
  -- 0 = none, 1 = urgent, 2 = high, 3 = medium, 4 = low
  priority smallint not null default 0 check (priority between 0 and 4),
  estimate numeric(6, 2) check (estimate is null or estimate >= 0),
  assignee_id uuid references auth.users (id) on delete set null,
  reporter_id uuid references auth.users (id) on delete set null,
  parent_id uuid references public.issues (id) on delete set null,
  cycle_id uuid references public.cycles (id) on delete set null,
  start_date date,
  due_date date,
  sort_order double precision not null default 0,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (project_id, number),
  check (due_date is null or start_date is null or due_date >= start_date),
  check (parent_id is null or parent_id <> id)
);
create index issues_project_state_idx on public.issues (project_id, state_id, sort_order);
create index issues_assignee_idx on public.issues (assignee_id) where assignee_id is not null;
create index issues_parent_idx on public.issues (parent_id) where parent_id is not null;
create index issues_cycle_idx on public.issues (cycle_id) where cycle_id is not null;

create table public.issue_labels (
  issue_id uuid not null references public.issues (id) on delete cascade,
  label_id uuid not null references public.labels (id) on delete cascade,
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  primary key (issue_id, label_id)
);

create table public.issue_dependencies (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  predecessor_id uuid not null references public.issues (id) on delete cascade,
  successor_id uuid not null references public.issues (id) on delete cascade,
  type public.dependency_type not null default 'finish_to_start',
  lag_days integer not null default 0,
  created_at timestamptz not null default now(),
  unique (predecessor_id, successor_id),
  check (predecessor_id <> successor_id)
);
create index issue_dependencies_successor_idx on public.issue_dependencies (successor_id);

create table public.comments (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  issue_id uuid not null references public.issues (id) on delete cascade,
  author_id uuid references auth.users (id) on delete set null default auth.uid(),
  body text not null check (length(trim(body)) between 1 and 20000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index comments_issue_idx on public.comments (issue_id, created_at);

create table public.issue_activity (
  id bigint generated always as identity primary key,
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  issue_id uuid not null references public.issues (id) on delete cascade,
  actor_id uuid references auth.users (id) on delete set null,
  field text not null,
  old_value text,
  new_value text,
  created_at timestamptz not null default now()
);
create index issue_activity_issue_idx on public.issue_activity (issue_id, created_at);

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------
create function public.touch_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger programs_touch before update on public.programs
  for each row execute function public.touch_updated_at();
create trigger projects_touch before update on public.projects
  for each row execute function public.touch_updated_at();
create trigger issues_touch before update on public.issues
  for each row execute function public.touch_updated_at();
create trigger comments_touch before update on public.comments
  for each row execute function public.touch_updated_at();

-- A project's program must be in the same workspace.
create function public.projects_check_refs() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.program_id is not null and not exists (
    select 1 from public.programs where id = new.program_id and workspace_id = new.workspace_id
  ) then
    raise exception 'program belongs to a different workspace' using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger projects_check_refs before insert or update of program_id, workspace_id on public.projects
  for each row execute function public.projects_check_refs();

-- Every new project starts with a Linear-style default workflow.
create function public.seed_project_workflow() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.workflow_states (workspace_id, project_id, name, category, position, color) values
    (new.workspace_id, new.id, 'Backlog',     'backlog',   0, '#94a3b8'),
    (new.workspace_id, new.id, 'Todo',        'unstarted', 1, '#64748b'),
    (new.workspace_id, new.id, 'In Progress', 'started',   2, '#eab308'),
    (new.workspace_id, new.id, 'In Review',   'started',   3, '#8b5cf6'),
    (new.workspace_id, new.id, 'Done',        'completed', 4, '#22c55e'),
    (new.workspace_id, new.id, 'Canceled',    'canceled',  5, '#ef4444');
  return new;
end;
$$;

create trigger projects_seed_workflow after insert on public.projects
  for each row execute function public.seed_project_workflow();

-- Child rows inherit workspace_id from their project so clients can't forge it.
create function public.inherit_project_workspace() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  ws uuid;
begin
  select workspace_id into ws from public.projects where id = new.project_id;
  if ws is null then
    raise exception 'project not found' using errcode = '23503';
  end if;
  new.workspace_id := ws;
  return new;
end;
$$;

create trigger workflow_states_inherit_ws before insert or update of project_id on public.workflow_states
  for each row execute function public.inherit_project_workspace();
create trigger cycles_inherit_ws before insert or update of project_id on public.cycles
  for each row execute function public.inherit_project_workspace();

-- Issues: allocate the per-project number, default the state, validate refs,
-- and keep completed_at in sync with the state's category.
create function public.issues_before_write() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  ws uuid;
  cat public.state_category;
begin
  select workspace_id into ws from public.projects where id = new.project_id;
  if ws is null then
    raise exception 'project not found' using errcode = '23503';
  end if;
  new.workspace_id := ws;

  if tg_op = 'INSERT' then
    update public.projects
       set issue_counter = issue_counter + 1
     where id = new.project_id
    returning issue_counter into new.number;

    if new.reporter_id is null then
      new.reporter_id := auth.uid();
    end if;

    if new.state_id is null then
      select id into new.state_id
        from public.workflow_states
       where project_id = new.project_id
       order by (category <> 'backlog'), position
       limit 1;
    end if;
  elsif new.project_id <> old.project_id or new.number <> old.number then
    raise exception 'issues cannot be moved between projects or renumbered' using errcode = '23514';
  end if;

  select category into cat from public.workflow_states
   where id = new.state_id and project_id = new.project_id;
  if cat is null then
    raise exception 'state does not belong to this project' using errcode = '23514';
  end if;

  if cat in ('completed', 'canceled') then
    -- Stamp when the issue first closes; keep the original stamp afterwards.
    if tg_op = 'INSERT' or old.completed_at is null then
      new.completed_at := now();
    else
      new.completed_at := old.completed_at;
    end if;
  else
    new.completed_at := null;
  end if;

  if new.cycle_id is not null and not exists (
    select 1 from public.cycles where id = new.cycle_id and project_id = new.project_id
  ) then
    raise exception 'cycle does not belong to this project' using errcode = '23514';
  end if;

  if new.parent_id is not null and not exists (
    select 1 from public.issues where id = new.parent_id and workspace_id = ws
  ) then
    raise exception 'parent issue belongs to a different workspace' using errcode = '23514';
  end if;

  return new;
end;
$$;

create trigger issues_before_write before insert or update on public.issues
  for each row execute function public.issues_before_write();

-- Reject parent cycles (A → B → A).
create function public.issues_check_parent_cycle() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.parent_id is not null and exists (
    with recursive ancestors(id, parent_id) as (
      select id, parent_id from public.issues where id = new.parent_id
      union
      select i.id, i.parent_id from public.issues i join ancestors a on i.id = a.parent_id
    )
    select 1 from ancestors where id = new.id
  ) then
    raise exception 'parent relationship would create a cycle' using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger issues_check_parent_cycle after insert or update of parent_id on public.issues
  for each row execute function public.issues_check_parent_cycle();

-- Rows that hang off an issue inherit its workspace_id.
create function public.inherit_issue_workspace() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  ws uuid;
begin
  select workspace_id into ws from public.issues where id = new.issue_id;
  if ws is null then
    raise exception 'issue not found' using errcode = '23503';
  end if;
  new.workspace_id := ws;
  return new;
end;
$$;

create trigger comments_inherit_ws before insert on public.comments
  for each row execute function public.inherit_issue_workspace();

create function public.issue_labels_before_insert() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  ws uuid;
begin
  select workspace_id into ws from public.issues where id = new.issue_id;
  if ws is null or not exists (select 1 from public.labels where id = new.label_id and workspace_id = ws) then
    raise exception 'issue and label must belong to the same workspace' using errcode = '23514';
  end if;
  new.workspace_id := ws;
  return new;
end;
$$;

create trigger issue_labels_before_insert before insert on public.issue_labels
  for each row execute function public.issue_labels_before_insert();

-- Dependencies: same workspace, and no cycles in the dependency graph.
create function public.issue_dependencies_before_insert() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  ws_pred uuid;
  ws_succ uuid;
begin
  select workspace_id into ws_pred from public.issues where id = new.predecessor_id;
  select workspace_id into ws_succ from public.issues where id = new.successor_id;
  if ws_pred is null or ws_succ is null or ws_pred <> ws_succ then
    raise exception 'dependent issues must belong to the same workspace' using errcode = '23514';
  end if;
  new.workspace_id := ws_pred;

  if exists (
    with recursive downstream(id) as (
      select successor_id from public.issue_dependencies where predecessor_id = new.successor_id
      union
      select d.successor_id from public.issue_dependencies d join downstream ds on d.predecessor_id = ds.id
    )
    select 1 from downstream where id = new.predecessor_id
  ) or new.predecessor_id = new.successor_id then
    raise exception 'dependency would create a cycle' using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger issue_dependencies_before_insert before insert or update on public.issue_dependencies
  for each row execute function public.issue_dependencies_before_insert();

-- Activity log for the fields people care about in a ticket's history.
create function public.issues_log_activity() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into public.issue_activity (workspace_id, issue_id, actor_id, field, new_value)
    values (new.workspace_id, new.id, auth.uid(), 'created', new.title);
    return new;
  end if;

  if new.state_id is distinct from old.state_id then
    insert into public.issue_activity (workspace_id, issue_id, actor_id, field, old_value, new_value)
    values (new.workspace_id, new.id, auth.uid(), 'state',
      (select name from public.workflow_states where id = old.state_id),
      (select name from public.workflow_states where id = new.state_id));
  end if;
  if new.assignee_id is distinct from old.assignee_id then
    insert into public.issue_activity (workspace_id, issue_id, actor_id, field, old_value, new_value)
    values (new.workspace_id, new.id, auth.uid(), 'assignee',
      (select coalesce(display_name, email) from public.profiles where id = old.assignee_id),
      (select coalesce(display_name, email) from public.profiles where id = new.assignee_id));
  end if;
  if new.priority is distinct from old.priority then
    insert into public.issue_activity (workspace_id, issue_id, actor_id, field, old_value, new_value)
    values (new.workspace_id, new.id, auth.uid(), 'priority', old.priority::text, new.priority::text);
  end if;
  if new.title is distinct from old.title then
    insert into public.issue_activity (workspace_id, issue_id, actor_id, field, old_value, new_value)
    values (new.workspace_id, new.id, auth.uid(), 'title', old.title, new.title);
  end if;
  if new.cycle_id is distinct from old.cycle_id then
    insert into public.issue_activity (workspace_id, issue_id, actor_id, field, old_value, new_value)
    values (new.workspace_id, new.id, auth.uid(), 'cycle',
      (select name from public.cycles where id = old.cycle_id),
      (select name from public.cycles where id = new.cycle_id));
  end if;
  return new;
end;
$$;

create trigger issues_log_activity after insert or update on public.issues
  for each row execute function public.issues_log_activity();

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.workspaces enable row level security;
alter table public.workspace_members enable row level security;
alter table public.programs enable row level security;
alter table public.projects enable row level security;
alter table public.workflow_states enable row level security;
alter table public.cycles enable row level security;
alter table public.labels enable row level security;
alter table public.issues enable row level security;
alter table public.issue_labels enable row level security;
alter table public.issue_dependencies enable row level security;
alter table public.comments enable row level security;
alter table public.issue_activity enable row level security;

-- Profiles: yourself, plus anyone you share a workspace with.
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or exists (
    select 1 from public.workspace_members mine
    join public.workspace_members theirs on theirs.workspace_id = mine.workspace_id
    where mine.user_id = auth.uid() and theirs.user_id = profiles.id
  )
);
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- Workspaces: created via create_workspace(); admins rename; owners delete.
create policy workspaces_select on public.workspaces for select to authenticated
  using (public.is_workspace_member(id));
create policy workspaces_update on public.workspaces for update to authenticated
  using (public.has_workspace_role(id, array['owner', 'admin']::public.member_role[]))
  with check (public.has_workspace_role(id, array['owner', 'admin']::public.member_role[]));
create policy workspaces_delete on public.workspaces for delete to authenticated
  using (public.has_workspace_role(id, array['owner']::public.member_role[]));

-- Members: everyone in the workspace can see the roster; admins manage it.
-- Only owners may grant or change the owner role.
create policy members_select on public.workspace_members for select to authenticated
  using (public.is_workspace_member(workspace_id));
create policy members_insert on public.workspace_members for insert to authenticated
  with check (
    public.has_workspace_role(workspace_id, array['owner', 'admin']::public.member_role[])
    and (role <> 'owner' or public.has_workspace_role(workspace_id, array['owner']::public.member_role[]))
  );
create policy members_update on public.workspace_members for update to authenticated
  using (public.has_workspace_role(workspace_id, array['owner', 'admin']::public.member_role[]))
  with check (
    role <> 'owner' or public.has_workspace_role(workspace_id, array['owner']::public.member_role[])
  );
create policy members_delete on public.workspace_members for delete to authenticated
  using (
    user_id = auth.uid()
    or public.has_workspace_role(workspace_id, array['owner', 'admin']::public.member_role[])
  );

-- Standard tenant tables: members read, non-viewers write.
do $$
declare
  t text;
begin
  foreach t in array array[
    'programs', 'projects', 'workflow_states', 'cycles', 'labels',
    'issues', 'issue_labels', 'issue_dependencies'
  ] loop
    execute format(
      'create policy %1$s_select on public.%1$s for select to authenticated using (public.is_workspace_member(workspace_id))', t);
    execute format(
      'create policy %1$s_insert on public.%1$s for insert to authenticated with check (public.can_write_workspace(workspace_id))', t);
    execute format(
      'create policy %1$s_update on public.%1$s for update to authenticated using (public.can_write_workspace(workspace_id)) with check (public.can_write_workspace(workspace_id))', t);
    execute format(
      'create policy %1$s_delete on public.%1$s for delete to authenticated using (public.can_write_workspace(workspace_id))', t);
  end loop;
end;
$$;

-- Comments: members read; writers add their own; authors edit/delete their own.
create policy comments_select on public.comments for select to authenticated
  using (public.is_workspace_member(workspace_id));
create policy comments_insert on public.comments for insert to authenticated
  with check (public.can_write_workspace(workspace_id) and author_id = auth.uid());
create policy comments_update on public.comments for update to authenticated
  using (author_id = auth.uid()) with check (author_id = auth.uid());
create policy comments_delete on public.comments for delete to authenticated
  using (
    author_id = auth.uid()
    or public.has_workspace_role(workspace_id, array['owner', 'admin']::public.member_role[])
  );

-- Activity is written only by triggers.
create policy issue_activity_select on public.issue_activity for select to authenticated
  using (public.is_workspace_member(workspace_id));
