-- SEC-01 (#3), task T1: UPDATE cannot re-point rows across tenants; membership
-- escalation and last-owner protections. See specs/3-tenant-repointing-hardening.md.
\set ON_ERROR_STOP on

-- Look up a fixture id captured with set_config('test.<name>', ...). Used inside
-- dynamic SQL so attacks can replay ids they learned as a superuser.
create function tests.id(name text) returns uuid language sql stable as $$
  select current_setting('test.' || name)::uuid
$$;
grant execute on function tests.id(text) to authenticated, anon;

-- ------------------------------------------------------------------ fixtures
-- Users: alice/carol = Acme owners, dave = Acme admin, erin = Acme member
-- (comment author), mallory = Acme VIEWER and Evil owner, sam = her sock account
-- (Evil admin), trent = writer in Acme and Evil, frank = Acme member (deleted in
-- AC18), olive = pure outsider (owns only Out), quinn/rita = tmp workspace.
do $$
declare n text;
begin
  foreach n in array array[
    'alice','carol','dave','erin','mallory','sam','trent','frank','olive','quinn','rita',
    'acme','evil','out','tmp',
    'acme_program','acme_project','acme_project2','acme_cycle','acme_label','acme_label2',
    'acme_i1','acme_i2','acme_i3','acme_dep','acme_comment',
    'evil_program','evil_project','evil_cycle','evil_label','evil_e1','evil_e2','evil_dep','evil_comment',
    'out_program','out_project','out_label','out_cycle'
  ] loop
    perform set_config('test.' || n, gen_random_uuid()::text, false);
  end loop;
  foreach n in array array['alice','carol','dave','erin','mallory','sam','trent','frank','olive','quinn','rita'] loop
    insert into auth.users (id, email) values (tests.id(n), n || '@t.test');
  end loop;
end $$;

insert into public.workspaces (id, name, slug, created_by) values
  (tests.id('acme'), 'Acme', 'acme', tests.id('alice')),
  (tests.id('evil'), 'Evil', 'evil', tests.id('mallory')),
  (tests.id('out'),  'Out',  'out',  tests.id('olive')),
  (tests.id('tmp'),  'Tmp',  'tmp',  tests.id('quinn'));

insert into public.workspace_members (workspace_id, user_id, role) values
  (tests.id('acme'), tests.id('alice'), 'owner'),
  (tests.id('acme'), tests.id('carol'), 'owner'),
  (tests.id('acme'), tests.id('dave'), 'admin'),
  (tests.id('acme'), tests.id('erin'), 'member'),
  (tests.id('acme'), tests.id('frank'), 'member'),
  (tests.id('acme'), tests.id('trent'), 'member'),
  (tests.id('acme'), tests.id('mallory'), 'viewer'),
  (tests.id('evil'), tests.id('mallory'), 'owner'),
  (tests.id('evil'), tests.id('sam'), 'admin'),
  (tests.id('evil'), tests.id('trent'), 'member'),
  (tests.id('out'),  tests.id('olive'), 'owner'),
  (tests.id('tmp'),  tests.id('quinn'), 'owner'),
  (tests.id('tmp'),  tests.id('rita'), 'member');

insert into public.programs (id, workspace_id, name) values
  (tests.id('acme_program'), tests.id('acme'), 'Acme prog'),
  (tests.id('evil_program'), tests.id('evil'), 'Evil prog'),
  (tests.id('out_program'),  tests.id('out'),  'Out prog');

insert into public.projects (id, workspace_id, key, name) values
  (tests.id('acme_project'),  tests.id('acme'), 'APP',  'App'),
  (tests.id('acme_project2'), tests.id('acme'), 'APP2', 'App 2'),
  (tests.id('evil_project'),  tests.id('evil'), 'EVL',  'Evil'),
  (tests.id('out_project'),   tests.id('out'),  'OUT',  'Out');

select set_config('test.acme_state',
  (select id::text from public.workflow_states where project_id = tests.id('acme_project') and name = 'Backlog'), false);
select set_config('test.evil_state',
  (select id::text from public.workflow_states where project_id = tests.id('evil_project') and name = 'Backlog'), false);

insert into public.cycles (id, workspace_id, project_id, name, start_date, end_date) values
  (tests.id('acme_cycle'), tests.id('acme'), tests.id('acme_project'), 'C1', '2026-01-01', '2026-01-14'),
  (tests.id('evil_cycle'), tests.id('evil'), tests.id('evil_project'), 'C1', '2026-01-01', '2026-01-14'),
  (tests.id('out_cycle'),  tests.id('out'),  tests.id('out_project'),  'C1', '2026-01-01', '2026-01-14');

insert into public.labels (id, workspace_id, name) values
  (tests.id('acme_label'),  tests.id('acme'), 'bug'),
  (tests.id('acme_label2'), tests.id('acme'), 'feature'),
  (tests.id('evil_label'),  tests.id('evil'), 'evil-l'),
  (tests.id('out_label'),   tests.id('out'),  'out-l');

insert into public.issues (id, workspace_id, project_id, title) values
  (tests.id('acme_i1'), tests.id('acme'), tests.id('acme_project'), 'Acme 1'),
  (tests.id('acme_i2'), tests.id('acme'), tests.id('acme_project'), 'Acme 2'),
  (tests.id('acme_i3'), tests.id('acme'), tests.id('acme_project'), 'Acme 3'),
  (tests.id('evil_e1'), tests.id('evil'), tests.id('evil_project'), 'Evil 1'),
  (tests.id('evil_e2'), tests.id('evil'), tests.id('evil_project'), 'Evil 2');

insert into public.issue_labels (issue_id, label_id, workspace_id)
values (tests.id('acme_i1'), tests.id('acme_label'), tests.id('acme'));

insert into public.issue_dependencies (id, workspace_id, predecessor_id, successor_id) values
  (tests.id('acme_dep'), tests.id('acme'), tests.id('acme_i1'), tests.id('acme_i2')),
  (tests.id('evil_dep'), tests.id('evil'), tests.id('evil_e1'), tests.id('evil_e2'));

insert into public.comments (id, workspace_id, issue_id, author_id, body) values
  (tests.id('acme_comment'), tests.id('acme'), tests.id('acme_i1'), tests.id('erin'), 'acme comment'),
  (tests.id('evil_comment'), tests.id('evil'), tests.id('evil_e1'), tests.id('mallory'), 'evil comment');

-- Frank leaves traces (reporter, activity actor, comment author) for AC18.
select tests.login(tests.id('frank'));
insert into public.issues (project_id, title) values (tests.id('acme_project'), 'Frank issue');
insert into public.comments (issue_id, body) values (tests.id('acme_i1'), 'frank says hi');
select tests.logout();

-- ------------------------------------------------------------------- AC19 stub
select tests.logout();
select tests.login(tests.id('alice'));
select tests.assert_eq(auth.uid(), tests.id('alice'), 'stub: auth.uid reads the claims');
select tests.assert_eq(auth.jwt() ->> 'sub', tests.id('alice')::text, 'stub: auth.jwt carries the sub claim');
select tests.logout();

-- ----------------------------------------------------------- AC1 / AC2 members
select tests.logout();
select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$update public.workspace_members set workspace_id = tests.id('acme') where user_id = tests.id('sam')$$,
  '23514', 'regression R5: cannot re-point a membership into another workspace');
select tests.logout();
select tests.assert_eq(
  (select count(*) from public.workspace_members where workspace_id = tests.id('acme') and user_id = tests.id('sam')),
  0::bigint, 'regression R5: sock account is not an acme member');
select tests.assert_eq(
  (select role::text from public.workspace_members where workspace_id = tests.id('acme') and user_id = tests.id('mallory')),
  'viewer', 'regression R5: attacker is still an acme viewer');

select tests.login(tests.id('olive'));
select tests.assert_fails(
  $$update public.workspace_members set workspace_id = tests.id('acme'), role = 'admin'$$,
  '23514', 'members: outsider no-WHERE re-point is rejected');
select tests.logout();
select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$update public.workspace_members set user_id = tests.id('alice') where workspace_id = tests.id('evil') and user_id = tests.id('sam')$$,
  '23514', 'members: user_id is immutable');
select tests.logout();

-- --------------------------------------------------------- AC3 / AC4 comments
select tests.logout();
select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$update public.comments set issue_id = tests.id('acme_i1'), workspace_id = tests.id('acme')$$,
  '23514', 'regression #3: no-WHERE comment re-point is rejected');
select tests.assert_fails(
  $$update public.comments set issue_id = tests.id('acme_i1'), workspace_id = tests.id('acme') where id = tests.id('evil_comment')$$,
  '23514', 'regression #3: WHERE-form comment re-point is rejected');
select tests.logout();
select tests.login(tests.id('alice'));
select tests.assert_eq(
  (select count(*) from public.comments where author_id = tests.id('mallory')),
  0::bigint, 'regression #3: acme owner sees no planted comment');
select tests.logout();

select tests.login(tests.id('erin'));
select tests.assert_fails(
  $$update public.comments set issue_id = tests.id('acme_i2') where id = tests.id('acme_comment')$$,
  '23514', 'comments: issue_id is immutable');
select tests.assert_fails(
  $$update public.comments set workspace_id = tests.id('evil') where id = tests.id('acme_comment')$$,
  '23514', 'comments: workspace_id is immutable');
select tests.assert_fails(
  $$update public.comments set author_id = tests.id('carol') where id = tests.id('acme_comment')$$,
  '23514', 'comments: author_id cannot be reassigned');
select tests.logout();

-- ----------------------------------------------------------- AC5 issue_labels
-- Superuser: the client UPDATE policy goes away in T2, so test the guard directly.
select tests.logout();
select tests.assert_fails(
  $$update public.issue_labels set issue_id = tests.id('acme_i2') where issue_id = tests.id('acme_i1')$$,
  '23514', 'issue_labels: issue_id is immutable');
select tests.assert_fails(
  $$update public.issue_labels set label_id = tests.id('acme_label2') where issue_id = tests.id('acme_i1')$$,
  '23514', 'issue_labels: label_id is immutable');
select tests.assert_fails(
  $$update public.issue_labels set workspace_id = tests.id('evil') where issue_id = tests.id('acme_i1')$$,
  '23514', 'issue_labels: workspace_id is immutable');

-- ------------------------------------------------- AC6 workflow_states / cycles
select tests.logout();
select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$update public.workflow_states set project_id = tests.id('acme_project')$$,
  '23514', 'workflow_states: project_id is immutable');
select tests.assert_fails(
  $$update public.cycles set project_id = tests.id('acme_project')$$,
  '23514', 'cycles: project_id is immutable');
select tests.logout();
select tests.login(tests.id('alice'));
select tests.assert_fails(
  $$update public.workflow_states set project_id = tests.id('acme_project2') where id = tests.id('acme_state')$$,
  '23514', 'workflow_states: in-tenant move to another project is rejected');
select tests.assert_fails(
  $$update public.cycles set project_id = tests.id('acme_project2') where id = tests.id('acme_cycle')$$,
  '23514', 'cycles: in-tenant move to another project is rejected');
select tests.logout();
select tests.login(tests.id('trent'));
select tests.assert_fails(
  $$update public.workflow_states set workspace_id = tests.id('evil') where id = tests.id('acme_state')$$,
  '23514', 'workflow_states: workspace_id is immutable (dual writer)');
select tests.assert_fails(
  $$update public.cycles set workspace_id = tests.id('evil') where id = tests.id('acme_cycle')$$,
  '23514', 'cycles: workspace_id is immutable (dual writer)');
select tests.logout();

-- ------------------------------------------- AC7 programs / projects / labels
select tests.logout();
select tests.login(tests.id('olive'));
select tests.assert_fails($$update public.programs set workspace_id = tests.id('acme')$$,
  '23514', 'programs: workspace_id is immutable (outsider)');
select tests.assert_fails($$update public.projects set workspace_id = tests.id('acme')$$,
  '23514', 'projects: workspace_id is immutable (outsider)');
select tests.assert_fails($$update public.labels set workspace_id = tests.id('acme')$$,
  '23514', 'labels: workspace_id is immutable (outsider)');
select tests.logout();
select tests.login(tests.id('trent'));
select tests.assert_fails(
  $$update public.programs set workspace_id = tests.id('evil') where id = tests.id('acme_program')$$,
  '23514', 'programs: workspace_id is immutable (dual writer)');
select tests.assert_fails(
  $$update public.projects set workspace_id = tests.id('evil') where id = tests.id('acme_project2')$$,
  '23514', 'projects: workspace_id is immutable (dual writer)');
select tests.assert_fails(
  $$update public.labels set workspace_id = tests.id('evil') where id = tests.id('acme_label')$$,
  '23514', 'labels: workspace_id is immutable (dual writer)');
select tests.logout();

-- ------------------------------------------------------------------ AC8 issues
select tests.logout();
select tests.login(tests.id('alice'));
select tests.assert_fails(
  $$update public.issues set workspace_id = tests.id('evil') where id = tests.id('acme_i1')$$,
  '23514', 'issues: workspace_id is immutable');
select tests.logout();
select tests.login(tests.id('mallory'));
select tests.assert_fails($$update public.issues set project_id = tests.id('acme_project')$$,
  '23514', 'issues: project_id cannot move across tenants');
select tests.assert_fails($$update public.issues set state_id = tests.id('acme_state')$$,
  '23514', 'issues: state from another tenant is rejected');
select tests.assert_fails($$update public.issues set cycle_id = tests.id('acme_cycle')$$,
  '23514', 'issues: cycle from another tenant is rejected');
select tests.logout();

-- ------------------------------------------------------ AC9 issue_dependencies
select tests.logout();
select tests.login(tests.id('mallory'));
select tests.assert_fails($$update public.issue_dependencies set successor_id = tests.id('acme_i2')$$,
  '23514', 'issue_dependencies: cannot point at another tenant''s issue');
select tests.logout();
select tests.login(tests.id('trent'));
select tests.assert_fails(
  $$update public.issue_dependencies set predecessor_id = tests.id('acme_i2'), successor_id = tests.id('acme_i3')
    where id = tests.id('evil_dep')$$,
  '23514', 'issue_dependencies: dual writer cannot move a dependency across tenants');
select tests.logout();
select tests.login(tests.id('alice'));
update public.issue_dependencies set successor_id = tests.id('acme_i3') where id = tests.id('acme_dep');
select tests.logout();
select tests.assert_eq(
  (select successor_id from public.issue_dependencies where id = tests.id('acme_dep')),
  tests.id('acme_i3'), 'issue_dependencies: in-tenant re-point still allowed');

-- ------------------------------------------------------------ AC10 issue_activity
select tests.logout();
select tests.login(tests.id('alice'));
update public.issue_activity set field = 'hacked';
select tests.logout();
select tests.assert_eq((select count(*) from public.issue_activity where field = 'hacked'),
  0::bigint, 'issue_activity: client update is a no-op');
select tests.login(tests.id('alice'));
delete from public.issue_activity;
select tests.logout();
select tests.assert_eq((select count(*) > 0 from public.issue_activity),
  true, 'issue_activity: client delete is a no-op');
select tests.login(tests.id('alice'));
select tests.assert_fails(
  $$insert into public.issue_activity (workspace_id, issue_id, field) values (tests.id('acme'), tests.id('acme_i1'), 'x')$$,
  '42501', 'issue_activity: client insert is denied');
select tests.logout();

-- --------------------------------------------------------------- AC11 workspaces
select tests.logout();
select tests.login(tests.id('alice'));
select tests.assert_fails(
  $$update public.workspaces set created_by = tests.id('carol') where id = tests.id('acme')$$,
  '23514', 'workspaces: created_by cannot be reassigned');
select tests.assert_fails(
  $$update public.workspaces set id = gen_random_uuid() where id = tests.id('acme')$$,
  '23514', 'workspaces: id is immutable');
select tests.logout();
select tests.login(tests.id('mallory'));
update public.workspaces set name = 'Renamed';
select tests.logout();
select tests.assert_eq((select array_agg(name order by name) from public.workspaces where name = 'Renamed'),
  array['Renamed'], 'workspaces: no-WHERE update stays in own tenant');
select tests.assert_eq((select name from public.workspaces where id = tests.id('acme')),
  'Acme', 'workspaces: acme untouched by outsider no-WHERE update');

-- ---------------------------------------------------------------- AC12 profiles
select tests.logout();
select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$update public.profiles set id = tests.id('alice') where id = tests.id('mallory')$$,
  '23514', 'profiles: id is immutable');
update public.profiles set display_name = 'pwned';
select tests.logout();
select tests.assert_eq(
  (select array_agg(id) from public.profiles where display_name = 'pwned'),
  array[tests.id('mallory')], 'profiles: no-WHERE update touches only own profile');

-- ------------------------------------------------- AC13 admin vs owner rows
select tests.logout();
begin;
select tests.login(tests.id('dave'));
update public.workspace_members set role = 'member'
 where workspace_id = tests.id('acme') and user_id = tests.id('carol');
select tests.logout();
select tests.assert_eq(
  (select role::text from public.workspace_members where workspace_id = tests.id('acme') and user_id = tests.id('carol')),
  'owner', 'members: admin cannot demote an owner');
rollback;

begin;
select tests.login(tests.id('dave'));
update public.workspace_members set role = 'member';
select tests.logout();
select tests.assert_eq(
  (select count(*) from public.workspace_members where workspace_id = tests.id('acme') and role = 'owner'),
  2::bigint, 'members: admin no-WHERE demotion leaves owners untouched');
rollback;

begin;
select tests.login(tests.id('dave'));
delete from public.workspace_members where workspace_id = tests.id('acme') and user_id = tests.id('carol');
select tests.logout();
select tests.assert_eq(
  (select count(*) from public.workspace_members where workspace_id = tests.id('acme') and user_id = tests.id('carol')),
  1::bigint, 'members: admin cannot remove an owner');
rollback;

-- ------------------------------------------------------------- AC14 grant owner
select tests.logout();
select tests.login(tests.id('dave'));
select tests.assert_fails(
  $$update public.workspace_members set role = 'owner' where workspace_id = tests.id('acme') and user_id = tests.id('erin')$$,
  '42501', 'members: admin cannot promote a member to owner');
select tests.assert_fails(
  $$update public.workspace_members set role = 'owner' where workspace_id = tests.id('acme') and user_id = tests.id('dave')$$,
  '42501', 'members: admin cannot promote self to owner');
select tests.logout();

-- ------------------------------------------------------------ AC15 owner powers
begin;
select tests.login(tests.id('alice'));
update public.workspace_members set role = 'member'
 where workspace_id = tests.id('acme') and user_id = tests.id('carol');
select tests.logout();
select tests.assert_eq(
  (select role::text from public.workspace_members where workspace_id = tests.id('acme') and user_id = tests.id('carol')),
  'member', 'members: owner can demote another owner');
rollback;

-- Ownership transfer in Evil, where mallory is the sole owner: promote sam, then
-- demote herself; the deferred check must pass when forced.
begin;
select tests.login(tests.id('mallory'));
update public.workspace_members set role = 'owner' where workspace_id = tests.id('evil') and user_id = tests.id('sam');
update public.workspace_members set role = 'member' where workspace_id = tests.id('evil') and user_id = tests.id('mallory');
set constraints all immediate;
select tests.logout();
select tests.assert_eq(
  (select role::text from public.workspace_members where workspace_id = tests.id('evil') and user_id = tests.id('sam')),
  'owner', 'members: ownership transfer succeeds');
select tests.assert_eq(
  (select role::text from public.workspace_members where workspace_id = tests.id('evil') and user_id = tests.id('mallory')),
  'member', 'members: ownership transfer demoted the old owner');
rollback;

-- --------------------------------------------------------- AC16 last owner (Evil)
select tests.logout();
select tests.login(tests.id('mallory'));
select tests.assert_fails_at_commit(
  $$update public.workspace_members set role = 'member' where workspace_id = tests.id('evil') and user_id = tests.id('mallory')$$,
  '23514', 'members: last owner cannot demote self');
select tests.assert_fails_at_commit(
  $$delete from public.workspace_members where workspace_id = tests.id('evil') and user_id = tests.id('mallory')$$,
  '23514', 'members: last owner cannot leave');
select tests.assert_fails_at_commit(
  $$update public.workspace_members set role = 'member'$$,
  '23514', 'members: last owner cannot demote everyone at once');
select tests.assert_fails_at_commit(
  $$delete from public.workspace_members$$,
  '23514', 'members: last owner cannot delete all members');
select tests.logout();
select tests.assert_eq(
  (select count(*) from public.workspace_members where workspace_id = tests.id('evil') and role = 'owner'),
  1::bigint, 'members: sole owner is still present after the failed attempts');

-- ------------------------------------------------------------ AC17 deferred
begin;
select tests.login(tests.id('mallory'));
update public.workspace_members set role = 'member' where workspace_id = tests.id('evil') and user_id = tests.id('mallory');
select tests.assert_fails('set constraints workspace_members_keep_owner immediate', '23514',
  'members: owner check is deferred to commit');
rollback;

-- ------------------------------------------------------------ AC18 cascades
select tests.logout();
begin;
select tests.login(tests.id('quinn'));
delete from public.workspaces where id = tests.id('tmp');
set constraints all immediate;
select tests.logout();
select tests.assert_eq(
  (select count(*) from public.workspace_members where workspace_id = tests.id('tmp')),
  0::bigint, 'members: workspace delete still cascades');
rollback;

begin;
delete from auth.users where id = tests.id('frank');
set constraints all immediate;
select tests.assert_eq(
  (select count(*) from public.comments where body = 'frank says hi' and author_id is null),
  1::bigint, 'guards: deleting a user nulls author_id and actor_id');
select tests.assert_eq(
  (select count(*) from public.issue_activity a join public.issues i on i.id = a.issue_id
    where i.title = 'Frank issue' and a.actor_id is null and i.reporter_id is null),
  1::bigint, 'guards: deleting a user nulls actor_id and reporter_id');
rollback;
