-- Core schema: numbering, workflow, integrity triggers, and tenant isolation.
\set ON_ERROR_STOP on

-- Users: alice (owner of Acme), bob (viewer in Acme), mallory (outsider with her own workspace)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'alice@acme.test'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@acme.test'),
  ('00000000-0000-0000-0000-00000000000c', 'mallory@evil.test');

select tests.assert_eq((select count(*) from public.profiles), 3::bigint, 'profiles created for new auth users');

-- ---------------------------------------------------------------- alice
select tests.login('00000000-0000-0000-0000-00000000000a');

select tests.assert_eq((public.create_workspace('Acme', 'acme')).slug, 'acme', 'create_workspace returns the workspace');
select tests.assert_eq(
  (select role::text from public.workspace_members where user_id = auth.uid()), 'owner',
  'creator becomes owner');

insert into public.programs (workspace_id, name)
select id, 'Platform' from public.workspaces where slug = 'acme';

insert into public.projects (workspace_id, program_id, key, name)
select w.id, p.id, 'APP', 'App' from public.workspaces w join public.programs p on p.workspace_id = w.id
where w.slug = 'acme';

select tests.assert_eq(
  (select count(*) from public.workflow_states s join public.projects p on p.id = s.project_id where p.key = 'APP'),
  6::bigint, 'default workflow seeded for new project');

insert into public.issues (project_id, title) select id, 'First' from public.projects where key = 'APP';
insert into public.issues (project_id, title, type) select id, 'Second', 'bug' from public.projects where key = 'APP';

select tests.assert_eq((select number from public.issues where title = 'First'), 1, 'first issue is #1');
select tests.assert_eq((select number from public.issues where title = 'Second'), 2, 'second issue is #2');
select tests.assert_eq(
  (select s.name from public.issues i join public.workflow_states s on s.id = i.state_id where i.title = 'First'),
  'Backlog', 'new issues default to Backlog');
select tests.assert_eq(
  (select i.workspace_id = p.workspace_id from public.issues i join public.projects p on p.id = i.project_id where i.title = 'First'),
  true, 'issue workspace_id inherited from project');
select tests.assert_eq(
  (select reporter_id from public.issues where title = 'First'),
  '00000000-0000-0000-0000-00000000000a'::uuid, 'reporter defaults to current user');

-- completed_at follows the state category
update public.issues set state_id = (
  select s.id from public.workflow_states s join public.projects p on p.id = s.project_id
  where p.key = 'APP' and s.name = 'Done') where title = 'First';
select tests.assert_eq((select completed_at is not null from public.issues where title = 'First'), true, 'completed_at set on Done');
update public.issues set state_id = (
  select s.id from public.workflow_states s join public.projects p on p.id = s.project_id
  where p.key = 'APP' and s.name = 'Todo') where title = 'First';
select tests.assert_eq((select completed_at is null from public.issues where title = 'First'), true, 'completed_at cleared on reopen');

select tests.assert_eq(
  (select count(*) from public.issue_activity a join public.issues i on i.id = a.issue_id where i.title = 'First' and a.field = 'state'),
  2::bigint, 'state changes are logged to activity');

-- Integrity
select tests.assert_fails(
  $$update public.issues set number = 99 where title = 'First'$$, '23514', 'issues cannot be renumbered');
select tests.assert_fails(
  $$update public.issues set parent_id = id where title = 'First'$$, '23514', 'issue cannot be its own parent');
update public.issues set parent_id = (select id from public.issues where title = 'First') where title = 'Second';
select tests.assert_fails(
  $$update public.issues set parent_id = (select id from public.issues where title = 'Second') where title = 'First'$$,
  '23514', 'parent cycles are rejected');

insert into public.issue_dependencies (predecessor_id, successor_id)
select a.id, b.id from public.issues a, public.issues b where a.title = 'First' and b.title = 'Second';
select tests.assert_fails(
  $$insert into public.issue_dependencies (predecessor_id, successor_id)
    select a.id, b.id from public.issues a, public.issues b where a.title = 'Second' and b.title = 'First'$$,
  '23514', 'dependency cycles are rejected');

-- Membership: add bob as viewer; admins can't be created by non-owners (checked below)
insert into public.workspace_members (workspace_id, user_id, role)
select id, '00000000-0000-0000-0000-00000000000b', 'viewer' from public.workspaces where slug = 'acme';

insert into public.comments (issue_id, body) select id, 'Looks good' from public.issues where title = 'First';
select tests.assert_eq((select count(*) from public.comments), 1::bigint, 'member can comment');

select tests.logout();

-- ---------------------------------------------------------------- bob (viewer)
select tests.login('00000000-0000-0000-0000-00000000000b');

select tests.assert_eq((select count(*) from public.issues), 2::bigint, 'viewer can read issues');
select tests.assert_eq((select count(*) from public.profiles), 2::bigint, 'viewer sees profiles of co-members only');
select tests.assert_fails(
  $$insert into public.issues (project_id, title) select id, 'Nope' from public.projects where key = 'APP'$$,
  '42501', 'viewer cannot create issues');
select tests.assert_fails(
  $$insert into public.workspace_members (workspace_id, user_id, role)
    select id, '00000000-0000-0000-0000-00000000000c', 'owner' from public.workspaces where slug = 'acme'$$,
  '42501', 'viewer cannot add members');

-- RLS hides rows from UPDATE silently: verify nothing changed.
update public.issues set title = 'Hacked' where title = 'First';
select tests.logout();
select tests.assert_eq((select count(*) from public.issues where title = 'Hacked'), 0::bigint, 'viewer update is a no-op');

-- ---------------------------------------------------------------- mallory (outsider)
select tests.login('00000000-0000-0000-0000-00000000000c');

select tests.assert_eq((select count(*) from public.workspaces), 0::bigint, 'outsider sees no workspaces');
select tests.assert_eq((select count(*) from public.issues), 0::bigint, 'outsider sees no issues');
select tests.assert_eq((select count(*) from public.workspace_members), 0::bigint, 'outsider sees no members');
select tests.assert_eq((select count(*) from public.issue_activity), 0::bigint, 'outsider sees no activity');

select public.create_workspace('Evil', 'evil');
insert into public.projects (workspace_id, key, name) select id, 'EVL', 'Evil' from public.workspaces where slug = 'evil';
insert into public.issues (project_id, title) select id, 'Mine' from public.projects where key = 'EVL';

select tests.assert_eq((select count(*) from public.issues), 1::bigint, 'outsider sees only own tenant issues');

select tests.logout();

-- Cross-tenant writes with ids leaked from another tenant (resolved as superuser,
-- replayed as mallory) must fail even though she is a writer in her own workspace.
select set_config('test.acme_project', (select id::text from public.projects where key = 'APP'), false);
select set_config('test.acme_issue', (select id::text from public.issues where title = 'First'), false);
select set_config('test.acme_ws', (select id::text from public.workspaces where slug = 'acme'), false);

select tests.login('00000000-0000-0000-0000-00000000000c');
select tests.assert_fails(
  $$insert into public.issues (project_id, title) values (current_setting('test.acme_project')::uuid, 'Injected')$$,
  '42501', 'cannot create an issue in another tenant''s project');
insert into public.issues (workspace_id, project_id, title)
select current_setting('test.acme_ws')::uuid, id, 'Forged' from public.projects where key = 'EVL';
select tests.assert_eq(
  (select w.slug from public.issues i join public.workspaces w on w.id = i.workspace_id where i.title = 'Forged'),
  'evil', 'forged workspace_id is overwritten from the project, not trusted');
select tests.assert_fails(
  $$insert into public.comments (issue_id, body) values (current_setting('test.acme_issue')::uuid, 'spam')$$,
  '42501', 'cannot comment on another tenant''s issue');
select tests.assert_fails(
  $$update public.issues set parent_id = current_setting('test.acme_issue')::uuid where title = 'Mine'$$,
  '23514', 'cannot parent an issue under another tenant''s issue');
select tests.assert_fails(
  $$insert into public.workspace_members (workspace_id, user_id, role)
    values (current_setting('test.acme_ws')::uuid, auth.uid(), 'owner')$$,
  '42501', 'cannot add self to another tenant');
select tests.logout();

-- ---------------------------------------------------------------- anonymous
select tests.login(null);
select tests.assert_eq((select count(*) from public.issues), 0::bigint, 'anonymous sees nothing');
select tests.assert_fails($$select public.create_workspace('Anon', 'anon')$$, '42501', 'anonymous cannot create workspaces');
select tests.logout();
