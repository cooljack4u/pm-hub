-- QA (#3): independent adversarial tests for SEC-01. These probe paths the
-- author-written suites (tenant_hardening, write_hardening) do not: UPSERT,
-- multi-statement transactions, DELETE+INSERT combos, NULLing workspace_id,
-- anon on every table, privilege scans, membership-oracle error paths, counter
-- and number manipulation, huge batches, and cross-session races.
--
-- The tests under "FINDINGS" at the end are expected to FAIL against the current
-- migrations: each one demonstrates a real defect and must stay until the
-- production SQL is fixed. They are last so every earlier test still runs.
\set ON_ERROR_STOP on

create function tests.id(name text) returns uuid language sql stable as $$
  select current_setting('test.' || name)::uuid
$$;

-- Error text of a statement ('OK' if it succeeds), for comparing error paths.
create function tests.qa_err(sql text) returns text language plpgsql as $$
begin
  execute sql;
  return 'OK';
exception when others then
  return sqlstate || ': ' || sqlerrm;
end;
$$;

-- Like assert_fails but accepts any of several SQLSTATEs.
create function tests.qa_assert_denied(sql text, states text[], label text) returns void
language plpgsql as $$
begin
  begin
    execute sql;
  exception when others then
    if sqlstate = any (states) then
      raise notice 'ok - %', label;
      return;
    end if;
    raise exception 'FAIL: % (expected one of %, got %: %)', label, states, sqlstate, sqlerrm;
  end;
  raise exception 'FAIL: % (statement succeeded, expected one of %)', label, states;
end;
$$;
grant execute on all functions in schema tests to authenticated, anon;

-- ------------------------------------------------------------------ fixtures
do $$
declare n text;
begin
  foreach n in array array[
    'alice','carol','dave','erin','mallory','sam','trent','olive','solo','duo1','duo2','duo3','ghost',
    'acme','evil','out','solo_ws','duo_ws',
    'acme_program','acme_project','evil_program','evil_project','out_project',
    'acme_cycle','evil_cycle','acme_label','evil_label',
    'acme_i1','acme_i2','evil_e1','evil_e2','out_i1',
    'acme_dep','evil_dep','acme_comment','evil_comment'
  ] loop
    perform set_config('test.' || n, gen_random_uuid()::text, false);
  end loop;
  foreach n in array array['alice','carol','dave','erin','mallory','sam','trent','olive','solo','duo1','duo2','duo3'] loop
    insert into auth.users (id, email) values (tests.id(n), n || '@t.test');
  end loop;
end $$;

insert into public.workspaces (id, name, slug, created_by) values
  (tests.id('acme'), 'Acme', 'acme', tests.id('alice')),
  (tests.id('evil'), 'Evil', 'evil', tests.id('mallory')),
  (tests.id('out'), 'Out', 'out', tests.id('olive')),
  (tests.id('solo_ws'), 'Solo', 'solo', tests.id('solo')),
  (tests.id('duo_ws'), 'Duo', 'duo', tests.id('duo1'));

insert into public.workspace_members (workspace_id, user_id, role) values
  (tests.id('acme'), tests.id('alice'), 'owner'),
  (tests.id('acme'), tests.id('carol'), 'owner'),
  (tests.id('acme'), tests.id('dave'), 'admin'),
  (tests.id('acme'), tests.id('erin'), 'member'),
  (tests.id('acme'), tests.id('trent'), 'member'),
  (tests.id('acme'), tests.id('mallory'), 'viewer'),
  (tests.id('evil'), tests.id('mallory'), 'owner'),
  (tests.id('evil'), tests.id('sam'), 'admin'),
  (tests.id('evil'), tests.id('trent'), 'member'),
  (tests.id('out'), tests.id('olive'), 'owner'),
  (tests.id('solo_ws'), tests.id('solo'), 'owner'),
  (tests.id('duo_ws'), tests.id('duo1'), 'owner'),
  (tests.id('duo_ws'), tests.id('duo2'), 'owner'),
  (tests.id('duo_ws'), tests.id('duo3'), 'member');

insert into public.programs (id, workspace_id, name) values
  (tests.id('acme_program'), tests.id('acme'), 'Acme prog'),
  (tests.id('evil_program'), tests.id('evil'), 'Evil prog');

insert into public.projects (id, workspace_id, key, name) values
  (tests.id('acme_project'), tests.id('acme'), 'APP', 'App'),
  (tests.id('evil_project'), tests.id('evil'), 'EVL', 'Evil'),
  (tests.id('out_project'), tests.id('out'), 'OUT', 'Out');

insert into public.cycles (id, workspace_id, project_id, name, start_date, end_date) values
  (tests.id('acme_cycle'), tests.id('acme'), tests.id('acme_project'), 'C1', '2026-01-01', '2026-01-14'),
  (tests.id('evil_cycle'), tests.id('evil'), tests.id('evil_project'), 'C1', '2026-01-01', '2026-01-14');

insert into public.labels (id, workspace_id, name) values
  (tests.id('acme_label'), tests.id('acme'), 'bug'),
  (tests.id('evil_label'), tests.id('evil'), 'evil-l');

-- Issues are created as real users so reporter_id is populated (superuser inserts
-- leave it null, and the guards then forbid setting it).
select tests.login(tests.id('alice'));
insert into public.issues (id, project_id, title) values
  (tests.id('acme_i1'), tests.id('acme_project'), 'Acme one'),
  (tests.id('acme_i2'), tests.id('acme_project'), 'Acme two');
select tests.logout();
select tests.login(tests.id('mallory'));
insert into public.issues (id, project_id, title) values
  (tests.id('evil_e1'), tests.id('evil_project'), 'Evil one'),
  (tests.id('evil_e2'), tests.id('evil_project'), 'Evil two');
select tests.logout();
select tests.login(tests.id('olive'));
insert into public.issues (id, project_id, title) values (tests.id('out_i1'), tests.id('out_project'), 'Out one');
select tests.logout();

insert into public.issue_labels (issue_id, label_id) values
  (tests.id('acme_i1'), tests.id('acme_label')),
  (tests.id('evil_e1'), tests.id('evil_label'));
insert into public.issue_dependencies (id, predecessor_id, successor_id) values
  (tests.id('acme_dep'), tests.id('acme_i1'), tests.id('acme_i2')),
  (tests.id('evil_dep'), tests.id('evil_e1'), tests.id('evil_e2'));
insert into public.comments (id, issue_id, author_id, body) values
  (tests.id('acme_comment'), tests.id('acme_i1'), tests.id('erin'), 'erin on acme'),
  (tests.id('evil_comment'), tests.id('evil_e1'), tests.id('trent'), 'trent on evil');

select tests.assert_eq((select reporter_id from public.issues where id = tests.id('acme_i1')),
  tests.id('alice'), 'fixture: reporter populated');

-- ===================================================================== UPSERT
-- Q1. A foreign admin cannot upsert themselves into Acme (INSERT check fails
-- before ON CONFLICT is considered).
select tests.login(tests.id('sam'));
select tests.assert_fails($$insert into public.workspace_members (workspace_id, user_id, role)
  values (tests.id('acme'), tests.id('sam'), 'admin')
  on conflict (workspace_id, user_id) do update set role = excluded.role$$,
  '42501', 'upsert: foreign admin cannot upsert into acme');
-- Q2. ON CONFLICT DO UPDATE cannot be used to re-point a membership.
select tests.assert_fails($$insert into public.workspace_members (workspace_id, user_id, role)
  values (tests.id('evil'), tests.id('sam'), 'admin')
  on conflict (workspace_id, user_id) do update set workspace_id = tests.id('acme')$$,
  '23514', 'upsert: membership workspace_id cannot be re-pointed via DO UPDATE');
select tests.logout();
select tests.assert_eq((select count(*) from public.workspace_members
  where workspace_id = tests.id('acme') and user_id = tests.id('sam')), 0::bigint, 'upsert: sam still not in acme');

-- Q3. An admin cannot rewrite an owner row through upsert.
select tests.login(tests.id('dave'));
select tests.assert_fails($$insert into public.workspace_members (workspace_id, user_id, role)
  values (tests.id('acme'), tests.id('alice'), 'member')
  on conflict (workspace_id, user_id) do update set role = excluded.role$$,
  '42501', 'upsert: admin cannot demote an owner via DO UPDATE');
-- Q4. An admin cannot upsert themselves to owner.
select tests.assert_fails($$insert into public.workspace_members (workspace_id, user_id, role)
  values (tests.id('acme'), tests.id('dave'), 'owner')
  on conflict (workspace_id, user_id) do update set role = excluded.role$$,
  '42501', 'upsert: admin cannot self-promote to owner via upsert');
select tests.logout();
select tests.assert_eq((select role::text from public.workspace_members
  where workspace_id = tests.id('acme') and user_id = tests.id('alice')), 'owner', 'upsert: alice still owner');
select tests.assert_eq((select role::text from public.workspace_members
  where workspace_id = tests.id('acme') and user_id = tests.id('dave')), 'admin', 'upsert: dave still admin');

-- Q5. Dual writer cannot re-point a comment with ON CONFLICT (id) DO UPDATE.
select tests.login(tests.id('trent'));
select tests.assert_fails($$insert into public.comments (id, issue_id, body)
  values (tests.id('evil_comment'), tests.id('acme_i1'), 'moved')
  on conflict (id) do update set issue_id = excluded.issue_id, workspace_id = excluded.workspace_id$$,
  '23514', 'upsert: comment cannot be re-pointed via DO UPDATE');
select tests.logout();
select tests.assert_eq((select issue_id from public.comments where id = tests.id('evil_comment')),
  tests.id('evil_e1'), 'upsert: comment still on its evil issue');

-- Q6. issue_labels has no UPDATE policy, so DO UPDATE is denied; DO NOTHING is harmless.
select tests.login(tests.id('trent'));
select tests.assert_fails($$insert into public.issue_labels (issue_id, label_id)
  values (tests.id('evil_e1'), tests.id('evil_label'))
  on conflict (issue_id, label_id) do update set label_id = excluded.label_id$$,
  '42501', 'upsert: issue_labels DO UPDATE is denied');
-- Cross-tenant pair is rejected on the INSERT side before conflict handling.
select tests.assert_fails($$insert into public.issue_labels (issue_id, label_id)
  values (tests.id('acme_i1'), tests.id('evil_label')) on conflict do nothing$$,
  '23514', 'upsert: cross-tenant label link rejected even with DO NOTHING');
select tests.logout();

-- Q7. projects: DO UPDATE cannot reset the counter or move the project.
select tests.login(tests.id('trent'));
select tests.assert_fails($$insert into public.projects (workspace_id, key, name)
  values (tests.id('acme'), 'APP', 'dup')
  on conflict (workspace_id, key) do update set issue_counter = 0$$,
  '23514', 'upsert: projects DO UPDATE cannot reset issue_counter');
select tests.assert_fails($$insert into public.projects (workspace_id, key, name)
  values (tests.id('acme'), 'APP', 'dup')
  on conflict (workspace_id, key) do update set workspace_id = tests.id('evil')$$,
  '23514', 'upsert: projects DO UPDATE cannot move workspace');
select tests.logout();

-- Q8. An outsider cannot overwrite an Acme issue through ON CONFLICT (id).
select tests.login(tests.id('olive'));
select tests.assert_fails($$insert into public.issues (id, project_id, title)
  values (tests.id('acme_i1'), tests.id('out_project'), 'pwned')
  on conflict (id) do update set title = excluded.title$$,
  '42501', 'upsert: outsider cannot overwrite an acme issue via DO UPDATE');
select tests.logout();
select tests.assert_eq((select title from public.issues where id = tests.id('acme_i1')), 'Acme one', 'upsert: acme issue untouched');

-- Q9. profiles upsert cannot be used to rewrite email (no INSERT policy).
select tests.login(tests.id('trent'));
select tests.assert_fails($$insert into public.profiles (id, email) values (auth.uid(), 'spoof@evil.test')
  on conflict (id) do update set email = excluded.email$$, '42501', 'upsert: profiles email cannot be spoofed');
-- Q10. Clients cannot insert workspaces directly or insert/delete profiles.
select tests.assert_fails($$insert into public.workspaces (name, slug, created_by) values ('x', 'x-direct', auth.uid())$$,
  '42501', 'workspaces: direct client insert denied');
select tests.assert_fails($$insert into public.profiles (id, email) values (gen_random_uuid(), 'x@y')$$,
  '42501', 'profiles: client insert denied');
delete from public.profiles;
select tests.logout();
select tests.assert_eq((select count(*) from public.profiles where id = tests.id('trent')), 1::bigint, 'profiles: client delete is a no-op');

-- ======================================================== multi-statement txs
-- M1. Two owners demoted by one statement.
select tests.login(tests.id('duo1'));
select tests.assert_fails_at_commit(
  $$update public.workspace_members set role = 'member' where workspace_id = tests.id('duo_ws') and role = 'owner'$$,
  '23514', 'last owner: two owners demoted in one statement');
-- M2. Two owners demoted by two statements in one transaction.
select tests.assert_fails_at_commit(
  $$update public.workspace_members set role = 'member' where workspace_id = tests.id('duo_ws') and user_id = tests.id('duo2');
    update public.workspace_members set role = 'member' where workspace_id = tests.id('duo_ws') and user_id = tests.id('duo1')$$,
  '23514', 'last owner: two demotions across statements');
-- M3. Demote the other owner, then leave.
select tests.assert_fails_at_commit(
  $$update public.workspace_members set role = 'admin' where workspace_id = tests.id('duo_ws') and user_id = tests.id('duo2');
    delete from public.workspace_members where workspace_id = tests.id('duo_ws') and user_id = tests.id('duo1')$$,
  '23514', 'last owner: demote other then leave');
-- M4. Delete everyone you can.
select tests.assert_fails_at_commit(
  $$delete from public.workspace_members where workspace_id = tests.id('duo_ws')$$,
  '23514', 'last owner: delete whole roster');
select tests.logout();
select tests.assert_eq((select count(*) from public.workspace_members
  where workspace_id = tests.id('duo_ws') and role = 'owner'), 2::bigint, 'last owner: duo still has two owners');

-- M5. A legitimate multi-statement transfer commits (the rule is judged on the final state).
begin;
select tests.login(tests.id('duo1'));
update public.workspace_members set role = 'owner' where workspace_id = tests.id('duo_ws') and user_id = tests.id('duo3');
update public.workspace_members set role = 'member' where workspace_id = tests.id('duo_ws') and user_id in (tests.id('duo1'), tests.id('duo2'));
set constraints all immediate;
select tests.logout();
select tests.assert_eq((select array_agg(user_id order by user_id::text) from public.workspace_members
  where workspace_id = tests.id('duo_ws') and role = 'owner'), array[tests.id('duo3')], 'last owner: multi-statement transfer commits');
rollback;

-- M6. DELETE + INSERT cannot re-point a membership into Acme.
select tests.login(tests.id('sam'));
select tests.assert_fails(
  $$delete from public.workspace_members where workspace_id = tests.id('evil') and user_id = tests.id('sam');
    insert into public.workspace_members (workspace_id, user_id, role) values (tests.id('acme'), tests.id('sam'), 'admin')$$,
  '42501', 'delete+insert: cannot move membership into acme');
select tests.logout();
select tests.assert_eq((select count(*) from public.workspace_members where user_id = tests.id('sam')), 1::bigint,
  'delete+insert: sam keeps exactly his evil membership (statement rolled back)');

-- M7. Delete + insert re-point of issue_labels across tenants.
select tests.login(tests.id('trent'));
select tests.assert_fails(
  $$delete from public.issue_labels where issue_id = tests.id('evil_e1');
    insert into public.issue_labels (issue_id, label_id) values (tests.id('acme_i1'), tests.id('evil_label'))$$,
  '23514', 'delete+insert: label link cannot cross tenants');
-- In-tenant relabel by delete+insert still works.
delete from public.issue_labels where issue_id = tests.id('evil_e1');
insert into public.issue_labels (issue_id, label_id) values (tests.id('evil_e1'), tests.id('evil_label'));
select tests.logout();
select tests.assert_eq((select count(*) from public.issue_labels where issue_id = tests.id('evil_e1')), 1::bigint,
  'delete+insert: in-tenant relabel works');

-- M8. A viewer cannot escalate her own row (R5 variant, no sock account).
select tests.login(tests.id('mallory'));
update public.workspace_members set role = 'admin' where workspace_id = tests.id('acme') and user_id = auth.uid();
update public.workspace_members set role = 'owner' where workspace_id = tests.id('acme');
select tests.logout();
select tests.assert_eq((select role::text from public.workspace_members
  where workspace_id = tests.id('acme') and user_id = tests.id('mallory')), 'viewer', 'viewer cannot self-promote');
select tests.assert_eq((select count(*) from public.workspace_members
  where workspace_id = tests.id('acme') and role = 'owner'), 2::bigint, 'viewer no-WHERE promote changed nothing');

-- M9. Admin acts on owners with every verb: nothing changes.
select tests.login(tests.id('dave'));
update public.workspace_members set role = 'viewer' where workspace_id = tests.id('acme') and role = 'owner';
delete from public.workspace_members where workspace_id = tests.id('acme') and role = 'owner';
select tests.logout();
select tests.assert_eq((select count(*) from public.workspace_members
  where workspace_id = tests.id('acme') and role = 'owner'), 2::bigint, 'admin cannot touch owners (update+delete)');

-- ================================================ auth user deletion (Q1 strict)
select tests.assert_fails_at_commit($$delete from auth.users where id = tests.id('solo')$$,
  '23514', 'auth delete: sole owner of a workspace cannot be deleted');
select tests.assert_fails_at_commit(
  $$delete from auth.users where id in (tests.id('duo1'), tests.id('duo2'))$$,
  '23514', 'auth delete: deleting every owner in one statement is refused');
select tests.assert_fails_at_commit(
  $$delete from auth.users where id = tests.id('duo1'); delete from auth.users where id = tests.id('duo2')$$,
  '23514', 'auth delete: deleting every owner across statements is refused');
select tests.assert_eq((select count(*) from auth.users where id in (tests.id('solo'), tests.id('duo1'), tests.id('duo2'))),
  3::bigint, 'auth delete: refused deletes rolled back');
begin;
delete from auth.users where id = tests.id('duo1');
set constraints all immediate;
select tests.assert_eq((select count(*) from public.workspace_members where workspace_id = tests.id('duo_ws') and role = 'owner'),
  1::bigint, 'auth delete: co-owner can be deleted while another owner remains');
rollback;
begin;
delete from public.workspaces where id = tests.id('solo_ws');
delete from auth.users where id = tests.id('solo');
set constraints all immediate;
select tests.assert_eq((select count(*) from auth.users where id = tests.id('solo')), 0::bigint,
  'auth delete: sole owner can be deleted after the workspace is deleted');
rollback;

-- ============================================================== NULL workspace_id
select tests.login(tests.id('trent'));
select tests.qa_assert_denied(format('update public.%I set workspace_id = null', t), array['23514','23502'],
  t || ': workspace_id = NULL rejected')
from unnest(array['programs','projects','workflow_states','cycles','labels','issues','issue_dependencies','comments']) t;
-- issue_labels has no UPDATE policy, so the same statement is a 0-row no-op.
update public.issue_labels set workspace_id = null;
select tests.logout();
select tests.login(tests.id('alice'));
select tests.qa_assert_denied('update public.workspace_members set workspace_id = null', array['23514','23502'],
  'workspace_members: workspace_id = NULL rejected');
select tests.logout();
select tests.qa_assert_denied('update public.issue_activity set workspace_id = null', array['23514','23502'],
  'issue_activity: workspace_id = NULL rejected (superuser, trigger binds everyone)');
select tests.assert_eq((select count(*) from public.issues where workspace_id is null), 0::bigint, 'no null workspace issues');
select tests.assert_eq((select count(*) from public.issue_labels where workspace_id is null), 0::bigint, 'no null workspace issue_labels');

-- Forged / NULL workspace_id on INSERT is replaced by the derived value.
select tests.login(tests.id('trent'));
insert into public.comments (id, issue_id, workspace_id, body)
  values (gen_random_uuid(), tests.id('evil_e1'), tests.id('acme'), 'forged ws');
insert into public.issues (project_id, workspace_id, title) values (tests.id('evil_project'), null, 'null ws');
insert into public.workflow_states (project_id, workspace_id, name, category)
  values (tests.id('evil_project'), tests.id('acme'), 'Forged', 'started');
insert into public.cycles (project_id, workspace_id, name, start_date, end_date)
  values (tests.id('evil_project'), tests.id('acme'), 'Forged', '2026-02-01', '2026-02-02');
insert into public.issue_dependencies (predecessor_id, successor_id, workspace_id)
  values (tests.id('evil_e2'), (select id from public.issues where title = 'null ws'), tests.id('acme'));
select tests.logout();
select tests.assert_eq((select count(*) from public.comments where body = 'forged ws' and workspace_id = tests.id('evil')), 1::bigint,
  'insert: forged comment workspace_id replaced by derived');
select tests.assert_eq((select count(*) from public.issues where title = 'null ws' and workspace_id = tests.id('evil')), 1::bigint,
  'insert: NULL issue workspace_id replaced by derived');
select tests.assert_eq((select count(*) from public.workflow_states where name = 'Forged' and workspace_id = tests.id('evil')), 1::bigint,
  'insert: forged workflow_state workspace_id replaced by derived');
select tests.assert_eq((select count(*) from public.cycles where name = 'Forged' and workspace_id = tests.id('evil')), 1::bigint,
  'insert: forged cycle workspace_id replaced by derived');
select tests.assert_eq((select count(*) from public.issue_dependencies where workspace_id = tests.id('evil')
  and predecessor_id = tests.id('evil_e2')), 1::bigint, 'insert: forged dependency workspace_id replaced by derived');

-- ============================================== dual-writer parent re-pointing
select tests.login(tests.id('trent'));
select tests.assert_fails($$update public.projects set program_id = tests.id('evil_program') where id = tests.id('acme_project')$$,
  '23514', 'projects: program from another tenant is rejected (update)');
select tests.assert_fails($$insert into public.projects (workspace_id, key, name, program_id)
  values (tests.id('acme'), 'NEWP', 'n', tests.id('evil_program'))$$,
  '23514', 'projects: program from another tenant is rejected (insert)');
select tests.assert_fails($$update public.issues set parent_id = tests.id('evil_e1') where id = tests.id('acme_i1')$$,
  '23514', 'issues: parent in another tenant is rejected (update)');
select tests.assert_fails($$insert into public.issues (project_id, title, parent_id)
  values (tests.id('acme_project'), 'child', tests.id('evil_e1'))$$,
  '23514', 'issues: parent in another tenant is rejected (insert)');
select tests.assert_fails($$update public.issues set cycle_id = tests.id('evil_cycle') where id = tests.id('acme_i1')$$,
  '23514', 'issues: cycle in another tenant is rejected');
select tests.assert_fails($$update public.issues set assignee_id = tests.id('sam') where id = tests.id('acme_i1')$$,
  '23514', 'issues: assignee who only belongs to another tenant is rejected');
-- issue_dependencies: both ways to cross tenants.
select tests.assert_fails($$update public.issue_dependencies set successor_id = tests.id('evil_e1') where id = tests.id('acme_dep')$$,
  '23514', 'dependencies: successor re-pointed across tenants rejected');
select tests.assert_fails($$update public.issue_dependencies set predecessor_id = tests.id('evil_e2') where id = tests.id('acme_dep')$$,
  '23514', 'dependencies: predecessor re-pointed across tenants rejected');
select tests.assert_fails($$insert into public.issue_dependencies (predecessor_id, successor_id) values (tests.id('acme_i1'), tests.id('evil_e1'))$$,
  '23514', 'dependencies: insert across tenants rejected');
select tests.assert_fails($$update public.issue_dependencies set workspace_id = tests.id('evil') where id = tests.id('acme_dep')$$,
  '23514', 'dependencies: workspace_id forged on update rejected');
select tests.logout();
select tests.assert_eq((select predecessor_id::text || successor_id::text from public.issue_dependencies where id = tests.id('acme_dep')),
  tests.id('acme_i1')::text || tests.id('acme_i2')::text, 'dependencies: acme dependency unchanged');

-- ======================================================= membership-oracle paths
-- An outsider (and a viewer) get the same error for member, non-member and
-- nonexistent person ids: nothing reveals who belongs to Acme.
select tests.login(tests.id('olive'));
select tests.assert_eq(
  (select count(distinct e) from (values
    (tests.qa_err(format($q$insert into public.issues (project_id, title, assignee_id) values (%L, 'x', %L)$q$, tests.id('acme_project'), tests.id('alice')))),
    (tests.qa_err(format($q$insert into public.issues (project_id, title, assignee_id) values (%L, 'x', %L)$q$, tests.id('acme_project'), tests.id('sam')))),
    (tests.qa_err(format($q$insert into public.issues (project_id, title, assignee_id) values (%L, 'x', %L)$q$, tests.id('acme_project'), tests.id('ghost'))))
  ) v(e)), 1::bigint, 'oracle: outsider issue assignee error identical for member/non-member/nonexistent');
select tests.assert_eq(
  left(tests.qa_err(format($q$insert into public.issues (project_id, title, assignee_id) values (%L, 'x', %L)$q$, tests.id('acme_project'), tests.id('alice'))), 5),
  '42501', 'oracle: outsider issue insert is 42501');
select tests.assert_eq(
  (select count(distinct e) from (values
    (tests.qa_err(format($q$insert into public.projects (workspace_id, key, name, lead_id) values (%L, 'ZZ', 'z', %L)$q$, tests.id('acme'), tests.id('alice')))),
    (tests.qa_err(format($q$insert into public.projects (workspace_id, key, name, lead_id) values (%L, 'ZZ', 'z', %L)$q$, tests.id('acme'), tests.id('ghost'))))
  ) v(e)), 1::bigint, 'oracle: outsider project lead error identical for member/nonexistent');
select tests.assert_eq(
  (select count(distinct e) from (values
    (tests.qa_err(format($q$insert into public.programs (workspace_id, name, owner_id) values (%L, 'z', %L)$q$, tests.id('acme'), tests.id('alice')))),
    (tests.qa_err(format($q$insert into public.programs (workspace_id, name, owner_id) values (%L, 'z', %L)$q$, tests.id('acme'), tests.id('ghost'))))
  ) v(e)), 1::bigint, 'oracle: outsider program owner error identical for member/nonexistent');
select tests.logout();

select tests.login(tests.id('mallory'));   -- Acme viewer: can read, cannot write
select tests.assert_eq(
  (select count(distinct e) from (values
    (tests.qa_err(format($q$insert into public.issues (project_id, title, assignee_id) values (%L, 'x', %L)$q$, tests.id('acme_project'), tests.id('alice')))),
    (tests.qa_err(format($q$insert into public.issues (project_id, title, assignee_id) values (%L, 'x', %L)$q$, tests.id('acme_project'), tests.id('olive'))))
  ) v(e)), 1::bigint, 'oracle: viewer issue assignee error identical for member/non-member');
-- Viewer UPDATE is a silent 0-row no-op whatever the assignee is.
select tests.assert_eq(
  tests.qa_err(format($q$update public.issues set assignee_id = %L where id = %L$q$, tests.id('olive'), tests.id('acme_i1'))),
  'OK', 'oracle: viewer update of assignee to non-member is a silent no-op');
select tests.logout();

-- A writer learns only "not a member of MY workspace", and the same for a
-- nonexistent id, so user existence is not revealed either.
select tests.login(tests.id('erin'));
select tests.assert_eq(
  (select count(distinct e) from (values
    (tests.qa_err(format($q$update public.issues set assignee_id = %L where id = %L$q$, tests.id('olive'), tests.id('acme_i1')))),
    (tests.qa_err(format($q$update public.issues set assignee_id = %L where id = %L$q$, tests.id('ghost'), tests.id('acme_i1'))))
  ) v(e)), 1::bigint, 'oracle: writer error identical for existing outsider and nonexistent user');
select tests.assert_eq(left(tests.qa_err(format($q$update public.issues set assignee_id = %L where id = %L$q$, tests.id('ghost'), tests.id('acme_i1'))), 5),
  '23514', 'oracle: writer gets 23514 for a non-member assignee');
select tests.logout();

-- An outsider sees no Acme profiles or rosters.
select tests.login(tests.id('olive'));
select tests.assert_eq((select count(*) from public.profiles), 1::bigint, 'outsider sees only own profile');
select tests.assert_eq((select count(*) from public.workspace_members), 1::bigint, 'outsider sees only own membership');
select tests.logout();

-- ===================================== security-definer helpers and RPC surface
select tests.login(tests.id('olive'));
select tests.assert_eq(public.is_workspace_member(tests.id('acme')), false, 'helper: is_workspace_member(other tenant) = false');
select tests.assert_eq(public.has_workspace_role(tests.id('acme'),
  array['owner','admin','member','viewer']::public.member_role[]), false, 'helper: has_workspace_role(other tenant) = false');
select tests.assert_eq(public.can_write_workspace(tests.id('acme')), false, 'helper: can_write_workspace(other tenant) = false');
select tests.assert_eq(public.is_workspace_member(null), false, 'helper: is_workspace_member(null) = false');
select tests.assert_eq(public.is_workspace_member(gen_random_uuid()), false, 'helper: unknown workspace = false');
-- Slug collision is the only cross-tenant signal and it never changes state.
select tests.assert_fails($$select public.create_workspace('Mine', 'acme')$$, '23505', 'create_workspace: slug collision');
select tests.assert_fails($$select public.create_workspace('Mine', '  ACME ')$$, '23505', 'create_workspace: collision is case/space-insensitive');
select tests.assert_fails($$select public.create_workspace('Mine', null)$$, '23502', 'create_workspace: null slug');
select tests.assert_fails($$select public.create_workspace(null, 'nullname')$$, '23502', 'create_workspace: null name');
select tests.assert_fails($$select public.create_workspace('   ', 'blank-name')$$, '23514', 'create_workspace: blank name');
select tests.assert_fails($$select public.create_workspace('x', '-bad-')$$, '23514', 'create_workspace: invalid slug');
select tests.assert_fails($$select public.create_workspace(repeat('n', 101), 'long-name')$$, '23514', 'create_workspace: overlong name');
select tests.logout();
select tests.assert_eq((select count(*) from public.workspaces), 5::bigint, 'create_workspace: failures left no workspaces behind');
select tests.assert_eq((select count(*) from public.workspace_members where user_id = tests.id('olive')), 1::bigint,
  'create_workspace: failures left no memberships behind');
select tests.login(tests.id('olive'));
select public.create_workspace('Olive Two', 'olive-two');
select tests.logout();
select tests.assert_eq((select role::text || created_by::text from public.workspace_members m
  join public.workspaces w on w.id = m.workspace_id where w.slug = 'olive-two' and m.user_id = tests.id('olive')),
  'owner' || tests.id('olive')::text, 'create_workspace: caller is owner and created_by');
select tests.assert_eq((select count(*) from public.workspace_members m join public.workspaces w on w.id = m.workspace_id
  where w.slug = 'olive-two'), 1::bigint, 'create_workspace: only the caller is a member');

-- Privilege scan: no function in public is executable by PUBLIC or anon; only
-- the four documented helpers are executable by authenticated.
select tests.assert_eq((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and exists (
    select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where a.grantee = 0 and a.privilege_type = 'EXECUTE')), 0::bigint, 'scan: no public function executable by PUBLIC');
select tests.assert_eq((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')), 0::bigint, 'scan: no public function executable by anon');
select tests.assert_eq((select array_agg(p.proname::text order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and has_function_privilege('authenticated', p.oid, 'execute')),
  array['can_write_workspace','create_workspace','has_workspace_role','is_workspace_member'],
  'scan: authenticated can execute exactly the four documented functions');
select tests.login(tests.id('olive'));
select tests.assert_fails($$select public.check_person_columns()$$, '42501', 'direct call of definer trigger fn denied (check_person_columns)');
select tests.assert_fails($$select public.issues_before_write()$$, '42501', 'direct call of definer trigger fn denied (issues_before_write)');
select tests.assert_fails($$select public.workspace_members_keep_owner()$$, '42501', 'direct call of definer trigger fn denied (keep_owner)');
select tests.assert_fails($$select public.handle_new_user()$$, '42501', 'direct call of definer trigger fn denied (handle_new_user)');
select tests.logout();

-- Table privilege scan across every public table and both client roles.
select tests.assert_eq((select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
  cross join unnest(array['anon','authenticated']) r
  cross join unnest(array['TRUNCATE','TRIGGER','REFERENCES']) p
  where n.nspname = 'public' and c.relkind = 'r' and has_table_privilege(r, c.oid, p)), 0::bigint,
  'scan: no TRUNCATE/TRIGGER/REFERENCES on any table for anon/authenticated');
select tests.login(tests.id('trent'));
select tests.qa_assert_denied('truncate public.' || t, array['42501'], t || ': authenticated cannot truncate')
from unnest(array['profiles','workspaces','workspace_members','programs','projects','workflow_states','cycles','labels',
  'issues','issue_labels','issue_dependencies','comments','issue_activity']) t;
-- Clients cannot create objects in public or triggers on tenant tables.
select tests.assert_fails($$create table public.qa_evil (x int)$$, '42501', 'authenticated cannot create tables in public');
select tests.assert_fails($$create function public.qa_evil() returns int language sql as 'select 1'$$, '42501', 'authenticated cannot create functions in public');
select tests.assert_fails($$create trigger qa_evil before update on public.projects for each row execute function public.touch_updated_at()$$,
  '42501', 'authenticated cannot create triggers on tenant tables');
select tests.logout();

-- ================================================= anon on every table
-- The stub grants anon nothing; real Supabase grants anon the table privileges,
-- so simulate that and rely on RLS alone.
grant select, insert, update, delete on all tables in schema public to anon;
select tests.login_anon();
do $$
declare
  t text;
  col text;
  n bigint;
begin
  for t in select c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace
           where s.nspname = 'public' and c.relkind = 'r' order by 1 loop
    execute format('select count(*) from public.%I', t) into n;
    if n <> 0 then raise exception 'FAIL: anon can read % (% rows)', t, n; end if;
    select column_name into col from information_schema.columns
      where table_schema = 'public' and table_name = t and is_identity = 'NO' order by ordinal_position limit 1;
    execute format('update public.%1$I set %2$I = %2$I', t, col);
    get diagnostics n = row_count;
    if n <> 0 then raise exception 'FAIL: anon updated % rows of %', n, t; end if;
    execute format('delete from public.%I', t);
    get diagnostics n = row_count;
    if n <> 0 then raise exception 'FAIL: anon deleted % rows of %', n, t; end if;
    raise notice 'ok - anon: % is invisible and immutable', t;
  end loop;
end $$;
select tests.assert_fails($$insert into public.workspaces (name, slug) values ('anon', 'anon-ws')$$, '42501', 'anon: cannot insert workspaces');
select tests.assert_fails($$insert into public.workspace_members (workspace_id, user_id, role) values (tests.id('acme'), gen_random_uuid(), 'owner')$$,
  '42501', 'anon: cannot insert members');
select tests.assert_fails($$insert into public.profiles (id, email) values (gen_random_uuid(), 'a@b')$$, '42501', 'anon: cannot insert profiles');
select tests.assert_fails($$insert into public.issues (project_id, title) values (tests.id('acme_project'), 'anon issue')$$, '42501', 'anon: cannot insert issues');
select tests.assert_fails($$insert into public.comments (issue_id, body) values (tests.id('acme_i1'), 'anon comment')$$, '42501', 'anon: cannot insert comments');
select tests.assert_fails($$select public.create_workspace('x', 'anon-rpc')$$, '42501', 'anon: cannot call create_workspace');
select tests.assert_fails($$select public.is_workspace_member(tests.id('acme'))$$, '42501', 'anon: cannot call is_workspace_member');
select tests.assert_fails($$select public.has_workspace_role(tests.id('acme'), array['owner']::public.member_role[])$$, '42501', 'anon: cannot call has_workspace_role');
select tests.assert_fails($$select public.can_write_workspace(tests.id('acme'))$$, '42501', 'anon: cannot call can_write_workspace');
select tests.assert_fails($$truncate public.issues$$, '42501', 'anon: cannot truncate');
-- An anon request carrying a forged sub claim still gets nothing (policies are TO authenticated).
select set_config('request.jwt.claim.sub', tests.id('alice')::text, false);
select set_config('request.jwt.claims', jsonb_build_object('sub', tests.id('alice'), 'role', 'authenticated')::text, false);
select tests.assert_eq((select count(*) from public.issues), 0::bigint, 'anon with forged alice sub still reads nothing');
select tests.assert_fails($$insert into public.issues (project_id, title) values (tests.id('acme_project'), 'forged')$$, '42501',
  'anon with forged alice sub cannot write');
select tests.logout();

-- ====================================================== sort_order / number
select tests.login(tests.id('erin'));
-- Explicit number is ignored: the next counter value is assigned, no 23505.
insert into public.issues (id, project_id, title, number) values (gen_random_uuid(), tests.id('acme_project'), 'numbered', 1);
select tests.assert_fails($$update public.issues set number = number + 1 where id = tests.id('acme_i1')$$, '23514', 'issues: number cannot be shifted');
select tests.assert_fails($$update public.issues set number = (select max(number) + 100 from public.issues) where id = tests.id('acme_i2')$$,
  '23514', 'issues: number cannot be set past the counter');
select tests.assert_fails($$update public.issues set number = 2 where id = tests.id('acme_i1')$$, '23514', 'issues: number cannot be swapped');
update public.issues set number = number where id = tests.id('acme_i1');   -- unchanged value allowed
update public.projects set issue_counter = issue_counter where id = tests.id('acme_project');   -- unchanged value allowed
-- sort_order is a free field.
update public.issues set sort_order = 1e9 where id = tests.id('acme_i1');
update public.issues set sort_order = -1e9 where id = tests.id('acme_i2');
-- completed_at is derived from the state; a client cannot forge it.
update public.issues set completed_at = now() where id = tests.id('acme_i1');
insert into public.issues (project_id, title, completed_at) values (tests.id('acme_project'), 'forged done', now());
select tests.logout();
select tests.assert_eq((select number from public.issues where title = 'numbered'), 3,
  'issues: explicit number replaced by next counter value (acme_i1=1, acme_i2=2)');
select tests.assert_eq((select count(*) from public.issues where project_id = tests.id('acme_project') and title = 'numbered' and number = 1),
  0::bigint, 'issues: explicit number 1 not honoured');
select tests.assert_eq((select count(*) from public.issues where completed_at is not null and project_id = tests.id('acme_project')),
  0::bigint, 'issues: completed_at cannot be forged on non-closed states');
-- Counter integrity: a failed insert does not consume a number.
select tests.assert_eq((select issue_counter from public.projects where id = tests.id('acme_project')),
  (select max(number) from public.issues where project_id = tests.id('acme_project')), 'counter equals max(number)');
select tests.login(tests.id('erin'));
select tests.assert_fails($$insert into public.issues (project_id, title) values (tests.id('acme_project'), '')$$, '23514', 'issues: blank title rejected');
select tests.assert_fails($$insert into public.issues (project_id, title) values (tests.id('acme_project'), repeat('t', 501))$$, '23514', 'issues: 501-char title rejected');
select tests.assert_fails($$insert into public.comments (issue_id, body) values (tests.id('acme_i1'), repeat('c', 20001))$$, '23514', 'comments: 20001-char body rejected');
select tests.assert_fails($$insert into public.comments (issue_id, body) values (tests.id('acme_i1'), '   ')$$, '23514', 'comments: blank body rejected');
select tests.logout();
select tests.assert_eq((select issue_counter from public.projects where id = tests.id('acme_project')),
  (select max(number) from public.issues where project_id = tests.id('acme_project')), 'counter unchanged by failed inserts');

-- Huge batch: 3000 issues in one statement get dense, unique numbers.
select tests.login(tests.id('erin'));
insert into public.issues (project_id, title) select tests.id('acme_project'), 'bulk ' || g from generate_series(1, 3000) g;
select tests.logout();
select tests.assert_eq((select count(distinct number) from public.issues where project_id = tests.id('acme_project') and title like 'bulk %'),
  3000::bigint, 'bulk insert: 3000 unique numbers');
select tests.assert_eq((select issue_counter from public.projects where id = tests.id('acme_project')),
  (select count(*)::int from public.issues where project_id = tests.id('acme_project')), 'bulk insert: counter equals row count (dense)');
-- A bulk no-WHERE re-point attempt over many rows is rejected as a whole.
select tests.login(tests.id('trent'));
select tests.assert_fails($$update public.issues set project_id = tests.id('evil_project')$$, '23514', 'bulk: no-WHERE project move rejected');
select tests.assert_fails($$update public.issues set workspace_id = tests.id('evil')$$, '23514', 'bulk: no-WHERE workspace move rejected');
select tests.logout();
select tests.assert_eq((select count(*) from public.issues where project_id = tests.id('evil_project') and workspace_id = tests.id('acme')),
  0::bigint, 'bulk: nothing moved');

-- Profiles: only display_name is client-editable, and only on one's own row.
select tests.login(tests.id('erin'));
update public.profiles set display_name = 'Erin!';
select tests.assert_fails($$update public.profiles set email = 'x@y.z'$$, '23514', 'profiles: email stays client-read-only');
select tests.logout();
select tests.assert_eq((select count(*) from public.profiles where display_name = 'Erin!'), 1::bigint, 'profiles: no-WHERE update touched only caller');

-- ============================================================== FINDINGS
-- Everything below is expected to FAIL until production SQL is fixed.

-- F1. pg_trigger_depth() trust boundary is forgeable: a client can create a
-- TEMP table with a trigger of its own (TEMP is granted to PUBLIC; TRIGGER on
-- tenant tables being revoked does not matter), and an UPDATE issued from that
-- trigger runs at depth 2, bypassing forbid_client_column_changes. Spec risk
-- note: "Clients cannot create triggers" is false for temp tables.
select tests.login(tests.id('trent'));
create temp table qa_tt (x int);
create function pg_temp.qa_reset() returns trigger language plpgsql as $$
begin
  update public.profiles set email = 'spoof@evil.test' where id = auth.uid();
  update public.projects set issue_counter = 0 where id = current_setting('test.acme_project')::uuid;
  return new;
end $$;
create trigger qa_reset after insert on qa_tt for each row execute function pg_temp.qa_reset();
select tests.qa_assert_denied($$insert into qa_tt values (1)$$, array['23514'],
  'FINDING F1: the client-made temp trigger is rejected by the role check');
select tests.logout();
select tests.assert_eq((select email from public.profiles where id = tests.id('trent')), 'trent@t.test',
  'FINDING F1: profiles.email survives a depth-2 update from a client-made temp trigger');
select tests.assert_eq((select issue_counter > 0 from public.projects where id = tests.id('acme_project')), true,
  'FINDING F1: issue_counter survives a depth-2 update from a client-made temp trigger');

-- F2. Attribution can be erased: the reassignment guard deliberately allows
-- NULL (for FK SET NULL), so any writer can wipe issues.reporter_id and any
-- admin can wipe workspaces.created_by with an ordinary UPDATE.
select tests.login(tests.id('erin'));
select tests.qa_assert_denied($$update public.issues set reporter_id = null where id = tests.id('acme_i1')$$, array['23514','42501'],
  'FINDING F2: a writer cannot erase issues.reporter_id');
select tests.logout();
select tests.login(tests.id('dave'));
select tests.qa_assert_denied($$update public.workspaces set created_by = null where id = tests.id('acme')$$, array['23514','42501'],
  'FINDING F2: an admin cannot erase workspaces.created_by');
select tests.logout();

-- F3. Last-owner rule is a write-skew race. The deferred check reads a snapshot
-- that cannot see the other transaction's uncommitted demotion, so two owners
-- demoting each other concurrently both pass and the workspace ends ownerless.
create extension if not exists dblink;
-- Admin connection string comes from scripts/test-db.sh (PGOPTIONS -c test.admin_dsn=...),
-- so this works over a unix socket locally and over TCP with a password in CI.
select dblink_connect('qa1', current_setting('test.admin_dsn'));
select dblink_connect('qa2', current_setting('test.admin_dsn'));
select dblink_exec('qa1', 'begin');
select dblink_exec('qa1', 'set role authenticated');
select dblink_exec('qa1', format('set request.jwt.claim.sub = %L', tests.id('duo1')));
select dblink_exec('qa1', format($q$update public.workspace_members set role = 'member' where workspace_id = %L and user_id = %L$q$,
  tests.id('duo_ws'), tests.id('duo2')));
select dblink_exec('qa1', 'set constraints all immediate');     -- duo1's check: sees himself as owner, passes
select dblink_exec('qa2', 'begin');
select dblink_exec('qa2', 'set role authenticated');
select dblink_exec('qa2', format('set request.jwt.claim.sub = %L', tests.id('duo2')));
select dblink_exec('qa2', format($q$update public.workspace_members set role = 'member' where workspace_id = %L and user_id = %L$q$,
  tests.id('duo_ws'), tests.id('duo1')));
-- duo2's check runs asynchronously: with the per-workspace lock it must wait for qa1
-- (a synchronous call here would deadlock this single test session against itself).
select dblink_send_query('qa2', 'set constraints all immediate');
select pg_sleep(0.5);
select dblink_exec('qa1', 'commit');
do $$
begin
  perform * from dblink_get_result('qa2') as t(r text);
  raise exception 'FAIL: FINDING F3: second concurrent demotion was not rejected';
exception when others then
  -- dblink re-raises remote errors under its own SQLSTATE, so match on the message.
  if sqlerrm like '%a workspace must keep at least one owner%' then
    raise notice 'ok - FINDING F3: second concurrent demotion is rejected after the lock wait';
  else
    raise;
  end if;
end $$;
select dblink_disconnect('qa1');
select dblink_disconnect('qa2');
select tests.assert_eq((select count(*) > 0 from public.workspace_members where workspace_id = tests.id('duo_ws') and role = 'owner'),
  true, 'FINDING F3: two owners demoting each other concurrently cannot leave the workspace ownerless');

-- ============================================================== QA re-run
-- Repair loop 1 re-run (#3): attempts to bypass the role-based trust boundary
-- (current_user in 'authenticated','anon') added by migration 20261202000300.
-- Everything here is expected to PASS; each case would fail if the matching
-- production guard were removed or weakened.

-- Production shape: the connection user ("authenticator") is NOT a superuser and
-- only holds the client roles, so SET ROLE / SET SESSION AUTHORIZATION limits
-- are the real ones. (Plain `set role` as the superuser test session proves nothing.)
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'qa_authenticator') then create role qa_authenticator nologin; end if;
end $$;
grant authenticated to qa_authenticator;
grant anon to qa_authenticator;

create function tests.qa_pgrst(uid uuid) returns void language plpgsql as $$
begin
  execute 'set session authorization qa_authenticator';
  perform set_config('request.jwt.claim.sub', uid::text, false);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', uid, 'role', 'authenticated')::text, false);
  execute 'set role authenticated';
end $$;
create function tests.qa_pgrst_end() returns void language plpgsql as $$
begin
  execute 'reset role';
  execute 'reset session authorization';
  perform set_config('request.jwt.claim.sub', '', false);
  perform set_config('request.jwt.claims', '', false);
end $$;
-- The session user is now the connection role: it needs access to the helpers.
grant usage on schema tests to qa_authenticator;
grant execute on all functions in schema tests to qa_authenticator, authenticated, anon;
-- (tests.qa_pgrst itself is run as the superuser before switching.)

-- R1. A client cannot become any non-client role. (SET SESSION AUTHORIZATION is not
-- testable here: it is judged against the harness superuser connection, not the role.)
select tests.qa_pgrst(tests.id('trent'));
select tests.qa_assert_denied($$set role postgres$$, array['42501'], 'R1: authenticated cannot SET ROLE postgres');
select tests.qa_assert_denied($$set role service_role$$, array['42501'], 'R1: authenticated cannot SET ROLE service_role');
select tests.qa_assert_denied($$create role qa_evil superuser$$, array['42501'], 'R1: client cannot create roles');
select tests.qa_assert_denied($$grant postgres to authenticated$$, array['42501'], 'R1: client cannot grant itself role membership');
select tests.qa_assert_denied($$set session_replication_role = replica$$, array['42501'], 'R1: client cannot disable triggers via session_replication_role');
select tests.qa_assert_denied($$alter table public.profiles disable trigger all$$, array['42501'], 'R1: client cannot disable guard triggers');
select tests.qa_assert_denied($$drop trigger profiles_zz_client_readonly on public.profiles$$, array['42501'], 'R1: client cannot drop guard triggers');
select tests.qa_assert_denied($$create or replace function public.forbid_client_column_changes() returns trigger language plpgsql as 'begin return new; end'$$,
  array['42501'], 'R1: client cannot replace the guard function');
select tests.qa_assert_denied($$create function public.qa_evil() returns int language sql as 'select 1'$$, array['42501'], 'R1: client cannot create functions in public');
select tests.qa_assert_denied($$select public.forbid_client_column_changes()$$, array['42501'], 'R1: guard trigger functions are not callable');
select tests.qa_assert_denied($$select public.workspace_members_keep_owner()$$, array['42501'], 'R1: keep-owner trigger function is not callable');
select tests.qa_pgrst_end();

-- R2. Client-made objects that RUN AS the client stay untrusted: a temp
-- SECURITY DEFINER function (definer = the client), a temp view, a nested chain.
select tests.qa_pgrst(tests.id('trent'));
create function pg_temp.qa_def() returns void language plpgsql security definer as $$
begin
  update public.profiles set email = 'definer@evil.test' where id = auth.uid();
end $$;
select tests.qa_assert_denied($$select pg_temp.qa_def()$$, array['23514'], 'R2: client-owned SECURITY DEFINER function cannot change profiles.email');
create temp view qa_pv as select * from public.profiles;
select tests.qa_assert_denied($$update qa_pv set email = 'view@evil.test' where id = auth.uid()$$, array['23514'],
  'R2: updating profiles.email through a temp view is rejected');
create temp view qa_pv2 with (security_invoker = true) as select * from public.projects;
select tests.qa_assert_denied($$update qa_pv2 set issue_counter = 0 where id = tests.id('acme_project')$$, array['23514'],
  'R2: updating issue_counter through a security_invoker temp view is rejected');
create temp table qa_t2 (x int);
create function pg_temp.qa_inner() returns trigger language plpgsql as $$
begin
  update public.issues set reporter_id = null where id = tests.id('acme_i1');
  return new;
end $$;
create function pg_temp.qa_outer() returns trigger language plpgsql as $$
begin insert into qa_t2 values (2); return new; end $$;
create temp table qa_t1 (x int);
create trigger qa_inner_trg after insert on qa_t2 for each row execute function pg_temp.qa_inner();
create trigger qa_outer_trg after insert on qa_t1 for each row execute function pg_temp.qa_outer();
select tests.qa_assert_denied($$insert into qa_t1 values (1)$$, array['23514'], 'R2: depth-3 client trigger chain cannot clear reporter_id');
select tests.qa_pgrst_end();
select tests.assert_eq((select email from public.profiles where id = tests.id('trent')), 'trent@t.test', 'R2: email unchanged');
select tests.assert_eq((select reporter_id from public.issues where id = tests.id('acme_i1')), tests.id('alice'), 'R2: reporter_id unchanged');

-- R3. Legit SECURITY DEFINER entry point create_workspace: attribution is
-- written once and cannot be erased or reassigned afterwards by the creator.
select tests.qa_pgrst(tests.id('trent'));
select slug from public.create_workspace('QA Re-run', 'qa-rerun');
select tests.qa_assert_denied($$update public.workspaces set created_by = null where slug = 'qa-rerun'$$, array['23514', '42501'],
  'R3: creator/owner cannot null workspaces.created_by');
select tests.qa_assert_denied($$update public.workspaces set created_by = tests.id('erin') where slug = 'qa-rerun'$$, array['23514', '42501'],
  'R3: creator/owner cannot reassign workspaces.created_by');
select tests.qa_assert_denied($$update public.workspaces set name = 'x', created_by = null where slug = 'qa-rerun'$$, array['23514', '42501'],
  'R3: nulling created_by cannot hide inside a multi-column update');
select tests.qa_pgrst_end();
select tests.assert_eq((select created_by from public.workspaces where slug = 'qa-rerun'), tests.id('trent'), 'R3: created_by intact');

-- R4. INSERT / ON CONFLICT paths onto protected columns.
select tests.qa_pgrst(tests.id('trent'));
-- project insert cannot preload the counter; numbering still starts at 1
insert into public.projects (id, workspace_id, key, name, issue_counter)
  values ('00000000-0000-0000-0000-0000000000a1', tests.id('acme'), 'QAR', 'QA rerun', 999);
select tests.assert_eq((select issue_counter from public.projects where id = '00000000-0000-0000-0000-0000000000a1'), 0, 'R4: project INSERT cannot preload issue_counter');
insert into public.issues (project_id, title) values ('00000000-0000-0000-0000-0000000000a1', 'first');
select tests.assert_eq((select number from public.issues where project_id = '00000000-0000-0000-0000-0000000000a1'), 1, 'R4: first issue is number 1');
-- ON CONFLICT DO UPDATE on the counter, the email and the reporter
select tests.qa_assert_denied($$insert into public.projects (id, workspace_id, key, name)
  values (tests.id('acme_project'), tests.id('acme'), 'APP', 'App')
  on conflict (id) do update set issue_counter = 0$$, array['23514', '42501'], 'R4: upsert cannot reset issue_counter');
select tests.qa_assert_denied($$insert into public.profiles (id, email) values (auth.uid(), 'upsert@evil.test')
  on conflict (id) do update set email = excluded.email$$, array['23514', '42501'], 'R4: profile upsert cannot change email');
select tests.qa_assert_denied($$insert into public.profiles (id, email) values (gen_random_uuid(), 'new@evil.test')$$, array['42501'],
  'R4: client cannot INSERT profiles at all');
select tests.qa_assert_denied($$insert into public.issues (id, project_id, title, reporter_id)
  values (tests.id('acme_i1'), tests.id('acme_project'), 't', null)
  on conflict (id) do update set reporter_id = excluded.reporter_id$$, array['23514', '42501'], 'R4: issue upsert cannot clear reporter_id');
-- forged reporter on INSERT is overwritten with the caller
insert into public.issues (id, project_id, title, reporter_id)
  values ('00000000-0000-0000-0000-0000000000a2', tests.id('acme_project'), 'forged', tests.id('alice'));
select tests.assert_eq((select reporter_id from public.issues where id = '00000000-0000-0000-0000-0000000000a2'), tests.id('trent'), 'R4: forged reporter_id on INSERT is replaced by caller');
select tests.qa_pgrst_end();
select tests.assert_eq((select issue_counter > 0 from public.projects where id = tests.id('acme_project')), true, 'R4: acme counter intact');
select tests.assert_eq((select email from public.profiles where id = tests.id('trent')), 'trent@t.test', 'R4: email intact');

-- R5. Non-client roles are trusted to clear (FK SET NULL) but NOT to reassign.
-- service_role is not client-reachable (needs the service key); this documents it.
grant usage on schema tests to service_role;
grant execute on all functions in schema tests to service_role;
set role service_role;
select tests.qa_assert_denied($$update public.issues set reporter_id = tests.id('erin') where id = tests.id('acme_i1')$$, array['23514'],
  'R5: even a trusted role cannot reassign a non-null attribution column');
reset role;

-- R6. Legitimate role-based exemptions still work end to end after the attacks.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000b1', 'newbie@t.test');
select tests.assert_eq((select email from public.profiles where id = '00000000-0000-0000-0000-0000000000b1'), 'newbie@t.test', 'R6: signup trigger populates profile email');
delete from auth.users where id = tests.id('erin');
select tests.assert_eq((select count(*) from public.comments where id = tests.id('acme_comment') and author_id is null), 1::bigint, 'R6: user deletion nulls comment attribution');

-- Roles are cluster-wide: clean up so reruns and other test files see no leftovers.
drop owned by qa_authenticator;
drop role qa_authenticator;
