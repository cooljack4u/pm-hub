-- Assertion helpers shared by the *.test.sql files. Loaded after migrations.

create schema tests;
grant usage on schema tests to authenticated;

-- Act as a signed-in user (or anonymous when uid is null) for subsequent statements.
create function tests.login(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  execute 'set role authenticated';
end;
$$;

create function tests.logout() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', '', false);
end;
$$;

create function tests.assert_eq(actual anyelement, expected anyelement, label text) returns void
language plpgsql as $$
begin
  if actual is distinct from expected then
    raise exception 'FAIL: % (expected %, got %)', label, expected, actual;
  end if;
  raise notice 'ok - %', label;
end;
$$;

-- Runs sql as the current role and asserts it fails with the given SQLSTATE.
-- 42501 = insufficient_privilege / RLS violation, 23514 = check violation.
create function tests.assert_fails(sql text, expected_state text, label text) returns void
language plpgsql as $$
begin
  begin
    execute sql;
  exception when others then
    if sqlstate = expected_state then
      raise notice 'ok - %', label;
      return;
    end if;
    raise exception 'FAIL: % (expected SQLSTATE %, got %: %)', label, expected_state, sqlstate, sqlerrm;
  end;
  raise exception 'FAIL: % (statement succeeded, expected SQLSTATE %)', label, expected_state;
end;
$$;

grant execute on all functions in schema tests to authenticated;
