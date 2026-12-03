-- SEC-01 (#3), security repair loop 1. See specs/3-tenant-repointing-hardening.md
-- and ADR-0016.
--
-- NOTE (L6): the header of 20261202000200_harden_writes.sql describes a
-- pg_trigger_depth() trust model. That model is SUPERSEDED by
-- 20261202000300_harden_trust_boundary.sql (executing-role trust boundary).
-- Committed migrations are immutable, so the stale comment stays; ADR-0016
-- item 8 is the source of truth.

-- ---------------------------------------------------------------------------
-- S1 (blocker). Client roles must not touch sequences. Supabase default
-- privileges grant authenticated/anon ALL on sequences in public, so any client
-- could setval('public.issue_activity_id_seq', max) and break every issue write
-- for every tenant, or read last_value as a cross-tenant volume oracle. Triggers
-- that call nextval() are SECURITY DEFINER or run as the table owner, so no
-- client grant is needed.
-- ---------------------------------------------------------------------------
revoke all on all sequences in schema public from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;

-- ---------------------------------------------------------------------------
-- L1. Last-owner check: lock the workspace row with FOR NO KEY UPDATE. It still
-- serializes concurrent checks per workspace (self-conflicting), but no longer
-- conflicts with the FOR KEY SHARE locks child inserts take through foreign
-- keys. The re-count after the lock is unchanged. The check relies on READ
-- COMMITTED: the count after the lock takes a fresh snapshot and sees what the
-- previous lock holder committed. Clients cannot change the isolation level
-- through PostgREST.
-- ---------------------------------------------------------------------------
create or replace function public.workspace_members_keep_owner() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  ws uuid;
begin
  if old.role <> 'owner' then
    return null;
  end if;
  select id into ws from public.workspaces where id = old.workspace_id for no key update;
  if ws is not null
     and not exists (select 1 from public.workspace_members
                     where workspace_id = old.workspace_id and role = 'owner')
  then
    raise exception 'a workspace must keep at least one owner' using errcode = '23514';
  end if;
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- L3. Every SECURITY DEFINER function in public gets search_path = public,
-- pg_temp (pg_temp last, so temp objects can never shadow public ones).
-- Found via the catalog; ALTER avoids re-creating them.
-- ---------------------------------------------------------------------------
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef
  loop
    execute format('alter function %s set search_path = public, pg_temp', f.sig);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- L4. Nobody but the migration role creates objects in public.
-- ---------------------------------------------------------------------------
revoke create on schema public from public, anon, authenticated;
