-- SEC-01 (#3), task T2: comments/labels/counter/reporter/person columns/profiles/
-- grants, plus decisions D1 (project delete) and D2 (members_insert).
-- See specs/3-tenant-repointing-hardening.md.
\set ON_ERROR_STOP on

create function tests.id(name text) returns uuid language sql stable as $$
  select current_setting('test.' || name)::uuid
$$;
grant execute on function tests.id(text) to authenticated, anon;

-- ------------------------------------------------------------------ fixtures
-- alice = Acme owner, dave = Acme admin, erin = Acme member, vera = Acme member
-- later demoted to viewer, xavier = Acme member later removed, ghost = a user
-- with no workspace, mallory = Acme VIEWER and Evil owner, olive = pure outsider
-- (owns Out), trent = writer in Acme and Evil, newbie = fresh account.
do $$
declare n text;
begin
  foreach n in array array[
    'alice','dave','erin','vera','xavier','ghost','mallory','olive','trent','newbie',
    'acme','evil','out',
    'acme_program','acme_project','acme_project_del','acme_project_del2','evil_project',
    'acme_label','acme_label2','evil_label',
    'acme_i1','acme_i2','acme_i3','evil_e1',
    'c_vera','c_xavier','c_erin'
  ] loop
    perform set_config('test.' || n, gen_random_uuid()::text, false);
  end loop;
  foreach n in array array['alice','dave','erin','vera','xavier','ghost','mallory','olive','trent','newbie'] loop
    insert into auth.users (id, email) values (tests.id(n), n || '@t.test');
  end loop;
end $$;

insert into public.workspaces (id, name, slug, created_by) values
  (tests.id('acme'), 'Acme', 'acme', tests.id('alice')),
  (tests.id('evil'), 'Evil', 'evil', tests.id('mallory')),
  (tests.id('out'),  'Out',  'out',  tests.id('olive'));

insert into public.workspace_members (workspace_id, user_id, role) values
  (tests.id('acme'), tests.id('alice'), 'owner'),
  (tests.id('acme'), tests.id('dave'), 'admin'),
  (tests.id('acme'), tests.id('erin'), 'member'),
  (tests.id('acme'), tests.id('vera'), 'member'),
  (tests.id('acme'), tests.id('xavier'), 'member'),
  (tests.id('acme'), tests.id('trent'), 'member'),
  (tests.id('acme'), tests.id('mallory'), 'viewer'),
  (tests.id('evil'), tests.id('mallory'), 'owner'),
  (tests.id('evil'), tests.id('trent'), 'member'),
  (tests.id('out'),  tests.id('olive'), 'owner');

insert into public.programs (id, workspace_id, name) values
  (tests.id('acme_program'), tests.id('acme'), 'Acme prog');

insert into public.projects (id, workspace_id, key, name) values
  (tests.id('acme_project'),      tests.id('acme'), 'APP',  'App'),
  (tests.id('acme_project_del'),  tests.id('acme'), 'DEL',  'Delete me'),
  (tests.id('acme_project_del2'), tests.id('acme'), 'DEL2', 'Delete me too'),
  (tests.id('evil_project'),      tests.id('evil'), 'EVL',  'Evil');

insert into public.labels (id, workspace_id, name) values
  (tests.id('acme_label'),  tests.id('acme'), 'bug'),
  (tests.id('acme_label2'), tests.id('acme'), 'feature'),
  (tests.id('evil_label'),  tests.id('evil'), 'evil-l');

insert into public.issues (id, workspace_id, project_id, title) values
  (tests.id('acme_i1'), tests.id('acme'), tests.id('acme_project'), 'Acme 1'),
  (tests.id('acme_i2'), tests.id('acme'), tests.id('acme_project'), 'Acme 2'),
  (tests.id('acme_i3'), tests.id('acme'), tests.id('acme_project'), 'Acme 3'),
  (tests.id('evil_e1'), tests.id('evil'), tests.id('evil_project'), 'Evil 1');

-- Evil's own link (so the no-WHERE attack has a row to target).
insert into public.issue_labels (issue_id, label_id, workspace_id)
values (tests.id('evil_e1'), tests.id('evil_label'), tests.id('evil'));

insert into public.comments (id, workspace_id, issue_id, author_id, body) values
  (tests.id('c_vera'),   tests.id('acme'), tests.id('acme_i1'), tests.id('vera'),   'vera original'),
  (tests.id('c_xavier'), tests.id('acme'), tests.id('acme_i1'), tests.id('xavier'), 'xavier original'),
  (tests.id('c_erin'),   tests.id('acme'), tests.id('acme_i1'), tests.id('erin'),   'erin original');

-- Vera is demoted to viewer, Xavier is removed from the workspace.
update public.workspace_members set role = 'viewer'
 where workspace_id = tests.id('acme') and user_id = tests.id('vera');
delete from public.workspace_members
 where workspace_id = tests.id('acme') and user_id = tests.id('xavier');

-- ------------------------------------------------------------- AC22 comments
select tests.login(tests.id('vera'));
update public.comments set body = 'vera hacked' where id = tests.id('c_vera');
select tests.logout();
select tests.assert_eq((select body from public.comments where id = tests.id('c_vera')),
  'vera original', 'comments: viewer cannot edit own comment');

select tests.login(tests.id('vera'));
delete from public.comments where id = tests.id('c_vera');
select tests.logout();
select tests.assert_eq((select count(*) from public.comments where id = tests.id('c_vera')),
  1::bigint, 'comments: viewer cannot delete own comment');

select tests.login(tests.id('xavier'));
update public.comments set body = 'xavier hacked' where id = tests.id('c_xavier');
select tests.logout();
select tests.assert_eq((select body from public.comments where id = tests.id('c_xavier')),
  'xavier original', 'comments: ex-member cannot edit own comment');

select tests.login(tests.id('xavier'));
delete from public.comments where id = tests.id('c_xavier');
select tests.logout();
select tests.assert_eq((select count(*) from public.comments where id = tests.id('c_xavier')),
  1::bigint, 'comments: ex-member cannot delete own comment');

select tests.login(tests.id('erin'));
update public.comments set body = 'erin edited' where id = tests.id('c_erin');
select tests.logout();
select tests.assert_eq((select body from public.comments where id = tests.id('c_erin')),
  'erin edited', 'comments: writer author can edit own comment');

-- Admins can still moderate (delete) comments.
select tests.login(tests.id('dave'));
delete from public.comments where id = tests.id('c_xavier');
select tests.logout();
select tests.assert_eq((select count(*) from public.comments where id = tests.id('c_xavier')),
  0::bigint, 'comments: admin can still delete a comment');

-- ---------------------------------------------------------- AC23 issue_labels
-- Mallory (Evil writer) tries to squat Acme's primary key with a no-WHERE update.
select tests.login(tests.id('mallory'));
update public.issue_labels set issue_id = tests.id('acme_i1'), label_id = tests.id('acme_label');
select tests.logout();
select tests.assert_eq(
  (select count(*) from public.issue_labels
    where issue_id = tests.id('evil_e1') and label_id = tests.id('evil_label')),
  1::bigint, 'issue_labels: client update is a no-op');
select tests.assert_eq(
  (select count(*) from public.issue_labels where issue_id = tests.id('acme_i1')),
  0::bigint, 'issue_labels: no squatted link on the victim issue');

select tests.login(tests.id('alice'));
insert into public.issue_labels (issue_id, label_id, workspace_id)
values (tests.id('acme_i1'), tests.id('acme_label'), tests.id('acme'));
select tests.logout();
select tests.assert_eq(
  (select count(*) from public.issue_labels
    where issue_id = tests.id('acme_i1') and label_id = tests.id('acme_label')),
  1::bigint, 'issue_labels: victim can still label own issue');

select tests.login(tests.id('erin'));
delete from public.issue_labels
 where issue_id = tests.id('acme_i1') and label_id = tests.id('acme_label');
insert into public.issue_labels (issue_id, label_id, workspace_id)
values (tests.id('acme_i1'), tests.id('acme_label2'), tests.id('acme'));
select tests.logout();
select tests.assert_eq(
  (select array_agg(label_id) from public.issue_labels where issue_id = tests.id('acme_i1')),
  array[tests.id('acme_label2')], 'issue_labels: relabel via delete and insert');

select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$insert into public.issue_labels (issue_id, label_id, workspace_id)
    values (tests.id('acme_i2'), tests.id('acme_label'), tests.id('acme'))$$,
  '42501', 'issue_labels: viewer cannot insert a link');
select tests.logout();

-- ---------------------------------------------------------- AC24 issue_counter
select tests.login(tests.id('alice'));
select tests.assert_fails(
  $$update public.projects set issue_counter = 0 where id = tests.id('acme_project')$$,
  '23514', 'projects: issue_counter is not client-writable');
select tests.assert_fails(
  $$update public.projects set issue_counter = 0$$,
  '23514', 'projects: issue_counter no-WHERE reset is rejected');
-- A full-row payload with the counter unchanged still works.
update public.projects set name = 'App renamed', issue_counter = issue_counter
 where id = tests.id('acme_project');
insert into public.issues (project_id, title) values (tests.id('acme_project'), 'After attempt');
select tests.logout();
select tests.assert_eq(
  (select number from public.issues where title = 'After attempt'),
  4, 'projects: issue numbering continues after attempt');
select tests.assert_eq(
  (select name from public.projects where id = tests.id('acme_project')),
  'App renamed', 'projects: full-row update with unchanged counter still works');

select tests.login(tests.id('alice'));
insert into public.projects (id, workspace_id, key, name, issue_counter)
values (gen_random_uuid(), tests.id('acme'), 'CNT', 'Counter', 500);
select tests.logout();
select tests.assert_eq(
  (select issue_counter from public.projects where key = 'CNT' and workspace_id = tests.id('acme')),
  0, 'projects: issue_counter starts at 0');

-- ------------------------------------------------------------ AC25 reporter
select tests.login(tests.id('mallory'));
insert into public.issues (id, project_id, title, reporter_id)
values (gen_random_uuid(), tests.id('evil_project'), 'Forged reporter', tests.id('alice'));
select tests.logout();
select tests.assert_eq(
  (select reporter_id from public.issues where title = 'Forged reporter'),
  tests.id('mallory'), 'issues: reporter_id is forced to the caller on insert');

select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$update public.issues set reporter_id = tests.id('alice') where title = 'Forged reporter'$$,
  '23514', 'issues: reporter_id cannot be reassigned');
select tests.logout();

-- ------------------------------------------------------- AC26 person columns
select tests.login(tests.id('alice'));
select tests.assert_fails(
  $$insert into public.issues (project_id, title, assignee_id)
    values (tests.id('acme_project'), 'x', tests.id('ghost'))$$,
  '23514', 'issues: assignee must be a workspace member (insert)');
select tests.assert_fails(
  $$update public.issues set assignee_id = tests.id('ghost') where id = tests.id('acme_i2')$$,
  '23514', 'issues: assignee must be a workspace member');
select tests.assert_fails(
  $$insert into public.projects (workspace_id, key, name, lead_id)
    values (tests.id('acme'), 'LEAD', 'Lead', tests.id('ghost'))$$,
  '23514', 'projects: lead must be a workspace member (insert)');
select tests.assert_fails(
  $$update public.projects set lead_id = tests.id('ghost') where id = tests.id('acme_project')$$,
  '23514', 'projects: lead must be a workspace member');
select tests.assert_fails(
  $$insert into public.programs (workspace_id, name, owner_id)
    values (tests.id('acme'), 'P', tests.id('ghost'))$$,
  '23514', 'programs: owner must be a workspace member (insert)');
select tests.assert_fails(
  $$update public.programs set owner_id = tests.id('ghost') where id = tests.id('acme_program')$$,
  '23514', 'programs: owner must be a workspace member');

update public.issues set assignee_id = tests.id('erin') where id = tests.id('acme_i2');
update public.projects set lead_id = tests.id('erin') where id = tests.id('acme_project');
update public.programs set owner_id = tests.id('erin') where id = tests.id('acme_program');
insert into public.issues (project_id, title, assignee_id)
values (tests.id('acme_project'), 'Assigned on insert', tests.id('erin'));
select tests.logout();
select tests.assert_eq((select assignee_id from public.issues where id = tests.id('acme_i2')),
  tests.id('erin'), 'person columns: members are accepted');
select tests.assert_eq((select assignee_id from public.issues where title = 'Assigned on insert'),
  tests.id('erin'), 'person columns: assignee member accepted on insert');
select tests.assert_eq((select lead_id from public.projects where id = tests.id('acme_project')),
  tests.id('erin'), 'person columns: lead member accepted');
select tests.assert_eq((select owner_id from public.programs where id = tests.id('acme_program')),
  tests.id('erin'), 'person columns: program owner member accepted');

-- Stale value: ghost is a member, gets assigned, then leaves; unrelated edits work.
insert into public.workspace_members (workspace_id, user_id, role)
values (tests.id('acme'), tests.id('ghost'), 'member');
update public.issues set assignee_id = tests.id('ghost') where id = tests.id('acme_i3');
delete from public.workspace_members where workspace_id = tests.id('acme') and user_id = tests.id('ghost');
select tests.login(tests.id('alice'));
update public.issues set title = 'Acme 3 retitled' where id = tests.id('acme_i3');
select tests.logout();
select tests.assert_eq(
  (select title || '/' || (assignee_id = tests.id('ghost'))::text from public.issues where id = tests.id('acme_i3')),
  'Acme 3 retitled/true', 'person columns: stale value does not block other edits');

-- ------------------------------------------------- AC27 no membership oracle
-- olive is a pure outsider; mallory is only a viewer. Neither can write to Acme,
-- so the answer is 42501 whether or not the person is a member (erin is, ghost is not).
do $$
declare
  actor text;
  person text;
begin
  foreach actor in array array['olive','mallory'] loop
    foreach person in array array['erin','ghost'] loop
      perform tests.login(tests.id(actor));
      perform tests.assert_fails(
        format($f$insert into public.issues (project_id, title, assignee_id)
                  values (tests.id('acme_project'), 'oracle', tests.id(%L))$f$, person),
        '42501', format('person columns: %s gets 42501 for issue assignee %s', actor, person));
      perform tests.assert_fails(
        format($f$insert into public.projects (workspace_id, key, name, lead_id)
                  values (tests.id('acme'), 'ORCL', 'o', tests.id(%L))$f$, person),
        '42501', format('person columns: %s gets 42501 for project lead %s', actor, person));
      perform tests.assert_fails(
        format($f$insert into public.programs (workspace_id, name, owner_id)
                  values (tests.id('acme'), 'o', tests.id(%L))$f$, person),
        '42501', format('person columns: %s gets 42501 for program owner %s', actor, person));
      perform tests.logout();
    end loop;
  end loop;
end $$;
select tests.assert_eq(true, true, 'person columns: outsider gets 42501 regardless of membership');

-- ------------------------------------------------------------ AC28 profiles
select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$update public.profiles set email = 'x@y' where id = tests.id('mallory')$$,
  '23514', 'profiles: email is not client-updatable');
update public.profiles set display_name = 'Mal', avatar_url = 'http://a/b.png' where id = tests.id('mallory');
select tests.logout();
select tests.assert_eq(
  (select display_name || '|' || avatar_url from public.profiles where id = tests.id('mallory')),
  'Mal|http://a/b.png', 'profiles: display_name is editable');
select tests.assert_eq(
  (select email from public.profiles where id = tests.id('mallory')),
  'mallory@t.test', 'profiles: email unchanged after attempt');

-- ---------------------------------------------------------------- AC29 grants
select tests.assert_eq(has_table_privilege('authenticated', 'public.issues', 'TRUNCATE'),
  false, 'grants: authenticated has no TRUNCATE privilege');
select tests.assert_eq(
  (select count(*) from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
      and (has_table_privilege('authenticated', c.oid, 'TRUNCATE')
        or has_table_privilege('authenticated', c.oid, 'TRIGGER')
        or has_table_privilege('authenticated', c.oid, 'REFERENCES')
        or has_table_privilege('anon', c.oid, 'TRUNCATE')
        or has_table_privilege('anon', c.oid, 'TRIGGER')
        or has_table_privilege('anon', c.oid, 'REFERENCES'))),
  0::bigint, 'grants: no table has TRUNCATE/TRIGGER/REFERENCES for client roles');

select tests.login(tests.id('olive'));
select tests.assert_fails($$truncate public.issues$$, '42501', 'grants: authenticated cannot truncate');
select tests.logout();
select tests.login_anon();
select tests.assert_fails($$truncate public.issues$$, '42501', 'grants: anon cannot truncate');
select tests.assert_fails($$select public.is_workspace_member(tests.id('acme'))$$,
  '42501', 'grants: anon cannot execute definer helpers');
select tests.assert_fails($$select public.create_workspace('Anon', 'anon-ws')$$,
  '42501', 'grants: anon cannot create workspaces');
select tests.logout();
select tests.assert_eq((select count(*) from public.issues where title = 'Acme 1'),
  1::bigint, 'grants: issues survived the truncate attempts');

select tests.login(tests.id('newbie'));
select tests.assert_eq((select (public.create_workspace('Newbie', 'newbie-ws')).name),
  'Newbie', 'grants: authenticated can create workspaces');
select tests.assert_eq(
  public.is_workspace_member((select id from public.workspaces where slug = 'newbie-ws')),
  true, 'grants: authenticated can evaluate RLS helpers');
select tests.logout();

-- Only the RLS helpers and the RPC are callable by clients.
select tests.assert_eq(
  (select count(*) from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and has_function_privilege('anon', p.oid, 'EXECUTE')),
  0::bigint, 'grants: anon can execute no public function');
select tests.assert_eq(
  (select array_agg(p.proname::text order by p.proname) from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and has_function_privilege('authenticated', p.oid, 'EXECUTE')),
  array['can_write_workspace','create_workspace','has_workspace_role','is_workspace_member'],
  'grants: authenticated can execute only helpers and RPCs');

-- Defaults hold for objects created later (as the migration role).
create function public.zz_future_fn() returns int language sql as $$ select 1 $$;
create table public.zz_future_tbl (id int);
select tests.assert_eq(has_function_privilege('anon', 'public.zz_future_fn()', 'EXECUTE'),
  false, 'grants: new functions are not executable by anon by default');
select tests.assert_eq(has_function_privilege('authenticated', 'public.zz_future_fn()', 'EXECUTE'),
  false, 'grants: new functions are not executable by authenticated by default');
select tests.assert_eq(has_table_privilege('authenticated', 'public.zz_future_tbl', 'TRUNCATE'),
  false, 'grants: new tables have no TRUNCATE for authenticated by default');
drop function public.zz_future_fn();
drop table public.zz_future_tbl;

-- ----------------------------------------------------------------- AC30 D1
select tests.login(tests.id('erin'));
delete from public.projects where id = tests.id('acme_project_del');
select tests.logout();
select tests.assert_eq((select count(*) from public.projects where id = tests.id('acme_project_del')),
  1::bigint, 'projects: member delete is a no-op');

select tests.login(tests.id('mallory'));
delete from public.projects where id = tests.id('acme_project_del');
select tests.logout();
select tests.assert_eq((select count(*) from public.projects where id = tests.id('acme_project_del')),
  1::bigint, 'projects: viewer delete is a no-op');

select tests.login(tests.id('olive'));
delete from public.projects where id = tests.id('acme_project_del');
select tests.logout();
select tests.assert_eq((select count(*) from public.projects where id = tests.id('acme_project_del')),
  1::bigint, 'projects: outsider delete is a no-op');

select tests.login(tests.id('dave'));
delete from public.projects where id = tests.id('acme_project_del');
select tests.logout();
select tests.assert_eq((select count(*) from public.projects where id = tests.id('acme_project_del')),
  0::bigint, 'projects: admin can delete a project');

select tests.login(tests.id('alice'));
delete from public.projects where id = tests.id('acme_project_del2');
select tests.logout();
select tests.assert_eq((select count(*) from public.projects where id = tests.id('acme_project_del2')),
  0::bigint, 'projects: owner can delete a project');

-- ----------------------------------------------------------------- AC31 D2
select tests.login(tests.id('dave'));
select tests.assert_fails(
  $$insert into public.workspace_members (workspace_id, user_id, role)
    values (tests.id('acme'), tests.id('newbie'), 'owner')$$,
  '42501', 'members: admin cannot insert an owner');
insert into public.workspace_members (workspace_id, user_id, role)
values (tests.id('acme'), tests.id('newbie'), 'member');
select tests.logout();
select tests.assert_eq(
  (select role::text from public.workspace_members where workspace_id = tests.id('acme') and user_id = tests.id('newbie')),
  'member', 'members: admin can add a member');

select tests.login(tests.id('olive'));
select tests.assert_fails(
  $$insert into public.workspace_members (workspace_id, user_id, role)
    values (tests.id('acme'), tests.id('olive'), 'member')$$,
  '42501', 'members: outsider cannot insert into another workspace');
select tests.logout();

select tests.login(tests.id('mallory'));
select tests.assert_fails(
  $$insert into public.workspace_members (workspace_id, user_id, role)
    values (tests.id('acme'), tests.id('ghost'), 'member')$$,
  '42501', 'members: viewer cannot insert a member');
select tests.logout();
