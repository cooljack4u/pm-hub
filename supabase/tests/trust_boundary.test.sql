-- Repair loop 1 (#3): the role-based trust boundary must not break legitimate
-- writers. Pairs with the F1/F2/F3 findings in qa_adversarial.test.sql.
\set ON_ERROR_STOP on

create function tests.tb(name text) returns uuid language sql stable as $$
  select current_setting('test.tb_' || name)::uuid
$$;
grant execute on function tests.tb(text) to authenticated, anon;
do $$
declare n text;
begin
  foreach n in array array['owner','heir','member','leaver','ws','ws2','proj','solo_owner','newbie'] loop
    perform set_config('test.tb_' || n, gen_random_uuid()::text, false);
  end loop;
  foreach n in array array['owner','heir','member','leaver','solo_owner'] loop
    insert into auth.users (id, email) values (tests.tb(n), n || '@tb.test');
  end loop;
end $$;

-- handle_new_user (SECURITY DEFINER) still populates profiles.email.
select tests.assert_eq((select email from public.profiles where id = tests.tb('owner')), 'owner@tb.test',
  'handle_new_user populates profiles.email');
insert into auth.users (id, email) values (tests.tb('newbie'), 'newbie@tb.test');
select tests.assert_eq((select email from public.profiles where id = tests.tb('newbie')), 'newbie@tb.test',
  'handle_new_user populates profiles.email for a later signup');

-- A workspace created by 'leaver' (attribution) that 'owner' owns.
insert into public.workspaces (id, name, slug, created_by) values
  (tests.tb('ws'), 'TB', 'tb', tests.tb('leaver')),
  (tests.tb('ws2'), 'TB2', 'tb2', tests.tb('solo_owner'));
insert into public.workspace_members (workspace_id, user_id, role) values
  (tests.tb('ws'), tests.tb('owner'), 'owner'),
  (tests.tb('ws'), tests.tb('heir'), 'member'),
  (tests.tb('ws'), tests.tb('member'), 'member'),
  (tests.tb('ws'), tests.tb('leaver'), 'member'),
  (tests.tb('ws2'), tests.tb('solo_owner'), 'owner');
insert into public.projects (id, workspace_id, key, name) values (tests.tb('proj'), tests.tb('ws'), 'TB', 'TB');

-- Issue numbering (issues_before_write bumps projects.issue_counter as definer)
-- still works for a client writer, and the client cannot touch the counter.
select tests.login(tests.tb('leaver'));
insert into public.issues (project_id, title) values (tests.tb('proj'), 'one'), (tests.tb('proj'), 'two');
insert into public.issues (project_id, title) values (tests.tb('proj'), 'three');
select tests.assert_eq((select array_agg(number order by number) from public.issues where project_id = tests.tb('proj')),
  array[1,2,3], 'issue numbers still allocate 1,2,3 for a client writer');
select tests.assert_fails($$update public.projects set issue_counter = 0 where id = tests.tb('proj')$$, '23514',
  'client still cannot reset issue_counter');
insert into public.comments (issue_id, body)
  select id, 'hi' from public.issues where project_id = tests.tb('proj') and number = 1;
select tests.logout();
select tests.assert_eq((select issue_counter from public.projects where id = tests.tb('proj')), 3,
  'issue_counter is 3 after three inserts');
select tests.assert_eq((select count(*) from public.issues where reporter_id = tests.tb('leaver')), 3::bigint,
  'fixture: leaver is reporter of three issues');
select tests.assert_eq((select count(*) from public.issue_activity where actor_id = tests.tb('leaver')) > 0, true,
  'fixture: leaver has activity rows');

-- Deleting an auth user: FK ON DELETE SET NULL actions (run as the table owner)
-- still clear every attribution column despite the client-role NULL ban.
delete from auth.users where id = tests.tb('leaver');
select tests.assert_eq((select count(*) from public.issues where project_id = tests.tb('proj') and reporter_id is null), 3::bigint,
  'user deletion nulls issues.reporter_id');
select tests.assert_eq((select created_by from public.workspaces where id = tests.tb('ws')), null::uuid,
  'user deletion nulls workspaces.created_by');
select tests.assert_eq((select count(*) from public.comments where workspace_id = tests.tb('ws') and author_id is null), 1::bigint,
  'user deletion nulls comments.author_id');
select tests.assert_eq((select count(*) from public.issue_activity where workspace_id = tests.tb('ws') and actor_id is not null), 0::bigint,
  'user deletion nulls issue_activity.actor_id');
select tests.assert_eq((select count(*) from public.profiles where id = tests.tb('leaver')), 0::bigint,
  'user deletion cascades to the profile');

-- Sole owner's user cannot be deleted (strict last-owner rule, Gate 1 Q1).
select tests.assert_fails($$delete from auth.users where id = tests.tb('solo_owner'); set constraints all immediate$$, '23514',
  'deleting the sole owner user is still blocked');

-- Legitimate ownership transfer in one transaction commits.
select tests.login(tests.tb('owner'));
begin;
update public.workspace_members set role = 'owner' where workspace_id = tests.tb('ws') and user_id = tests.tb('heir');
update public.workspace_members set role = 'member' where workspace_id = tests.tb('ws') and user_id = tests.tb('owner');
commit;
select tests.logout();
select tests.assert_eq((select array_agg(user_id) from public.workspace_members where workspace_id = tests.tb('ws') and role = 'owner'),
  array[tests.tb('heir')], 'ownership transfer committed: heir is the sole owner');

-- Without the transfer's second half, the demotion is rejected at commit.
select tests.login(tests.tb('heir'));
select tests.assert_fails($$set constraints all immediate; update public.workspace_members set role = 'member'
  where workspace_id = tests.tb('ws') and user_id = tests.tb('heir')$$, '23514', 'sole owner cannot self-demote');
select tests.logout();

-- Workspace delete cascade is exempt from the last-owner rule (and the lock).
delete from public.workspaces where id = tests.tb('ws');
select tests.assert_eq((select count(*) from public.workspace_members where workspace_id = tests.tb('ws')), 0::bigint,
  'workspace delete cascades through members without tripping the owner rule');
select tests.assert_eq((select count(*) from public.projects where workspace_id = tests.tb('ws')), 0::bigint,
  'workspace delete cascades to projects');
