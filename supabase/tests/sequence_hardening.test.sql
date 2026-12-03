-- SEC-01 (#3), security repair loop 1: sequences, search_path and schema CREATE.
\set ON_ERROR_STOP on

create function tests.id(name text) returns uuid language sql stable as $$
  select current_setting('test.' || name)::uuid
$$;
grant execute on function tests.id(text) to authenticated, anon;

do $$
declare n text;
begin
  foreach n in array array['alice','acme','acme_project','i_new'] loop
    perform set_config('test.' || n, gen_random_uuid()::text, false);
  end loop;
  insert into auth.users (id, email) values (tests.id('alice'), 'alice@t.test');
end $$;

insert into public.workspaces (id, name, slug, created_by)
values (tests.id('acme'), 'Acme', 'acme', tests.id('alice'));
insert into public.workspace_members (workspace_id, user_id, role)
values (tests.id('acme'), tests.id('alice'), 'owner');
insert into public.projects (id, workspace_id, key, name)
values (tests.id('acme_project'), tests.id('acme'), 'APP', 'App');

-- ------------------------------------------------------------ catalog scan
select tests.assert_eq(
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'S'
      and (has_sequence_privilege(r.rolname, c.oid, 'USAGE')
        or has_sequence_privilege(r.rolname, c.oid, 'SELECT')
        or has_sequence_privilege(r.rolname, c.oid, 'UPDATE'))
  )::int, 0, 'no public sequence grants USAGE/SELECT/UPDATE to ' || r.rolname)
from (values ('anon'), ('authenticated')) r(rolname);

select tests.assert_eq(
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'S')::int > 0, true,
  'sanity: public has at least one sequence (issue_activity_id_seq)');

-- ------------------------------------------------------------ client attacks
select tests.login(tests.id('alice'));
select tests.assert_fails($$select setval('public.issue_activity_id_seq', 9223372036854775807)$$,
  '42501', 'authenticated cannot setval to max');
select tests.assert_fails($$select setval('public.issue_activity_id_seq', 1)$$,
  '42501', 'authenticated cannot setval to 1');
select tests.assert_fails($$select nextval('public.issue_activity_id_seq')$$,
  '42501', 'authenticated cannot nextval');
select tests.assert_fails($$select last_value from public.issue_activity_id_seq$$,
  '42501', 'authenticated cannot read last_value (volume oracle)');
select tests.logout();

select tests.login_anon();
select tests.assert_fails($$select nextval('public.issue_activity_id_seq')$$,
  '42501', 'anon cannot nextval');
select tests.assert_fails($$select last_value from public.issue_activity_id_seq$$,
  '42501', 'anon cannot read last_value');
select tests.logout();

-- ------------------------------------------- new sequences get no client grants
create sequence public.later_seq;
select tests.assert_eq(
  has_sequence_privilege('authenticated', 'public.later_seq', 'USAGE')
  or has_sequence_privilege('authenticated', 'public.later_seq', 'SELECT')
  or has_sequence_privilege('authenticated', 'public.later_seq', 'UPDATE')
  or has_sequence_privilege('anon', 'public.later_seq', 'USAGE')
  or has_sequence_privilege('anon', 'public.later_seq', 'SELECT')
  or has_sequence_privilege('anon', 'public.later_seq', 'UPDATE'),
  false, 'a sequence created later gets no client grants');
create table public.later_serial (id bigserial primary key);
select tests.assert_eq(
  has_sequence_privilege('authenticated', 'public.later_serial_id_seq', 'USAGE'),
  false, 'a serial sequence created later gets no client grants');
drop table public.later_serial;
drop sequence public.later_seq;

-- ------------------------------------------- legitimate paths still work
select tests.login(tests.id('alice'));
insert into public.issues (id, project_id, title)
values (tests.id('i_new'), tests.id('acme_project'), 'first');
update public.issues set title = 'renamed', priority = 2 where id = tests.id('i_new');
select tests.logout();
select tests.assert_eq(
  (select count(*) from public.issue_activity where issue_id = tests.id('i_new') and field = 'created')::int,
  1, 'issue insert by authenticated still logs activity');
select tests.assert_eq(
  (select count(*) from public.issue_activity where issue_id = tests.id('i_new') and field = 'title')::int,
  1, 'issue update by authenticated still logs activity');

-- ------------------------------------------------ L3: definer search_path
select tests.assert_eq(
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef
      and not coalesce(exists (
        select 1 from unnest(p.proconfig) c
        where c like 'search_path=%' and c like '%pg_temp'), false))::int,
  0, 'every SECURITY DEFINER function in public has search_path ending in pg_temp');
select tests.assert_eq(
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef)::int > 0, true,
  'sanity: definer functions exist');

-- ------------------------------------------------ L4: schema CREATE
select tests.assert_eq(has_schema_privilege('authenticated', 'public', 'CREATE'), false,
  'authenticated cannot CREATE in schema public');
select tests.assert_eq(has_schema_privilege('anon', 'public', 'CREATE'), false,
  'anon cannot CREATE in schema public');
select tests.login(tests.id('alice'));
select tests.assert_fails($$create table public.evil_t (id int)$$, '42501',
  'authenticated cannot create a table in public');
select tests.assert_fails($$create function public.evil_f() returns int language sql as 'select 1'$$,
  '42501', 'authenticated cannot create a function in public');
select tests.logout();
