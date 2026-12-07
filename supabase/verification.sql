-- Atlas Bank: read-only verification for the DEVELOPMENT demo schema.
-- Run after both migrations in Supabase SQL Editor.
-- This script checks database objects and grants; it does not test user isolation.
-- Do not run with real customer data.

do $$
declare
  required_table text;
begin
  foreach required_table in array array['profiles','demo_accounts','demo_transactions'] loop
    if to_regclass('public.' || required_table) is null then
      raise exception 'Missing table: public.%', required_table;
    end if;
  end loop;

  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = 'profiles' and c.relrowsecurity
  ) or not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = 'demo_accounts' and c.relrowsecurity
  ) or not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = 'demo_transactions' and c.relrowsecurity
  ) then
    raise exception 'RLS is not enabled on every required table';
  end if;

  if to_regprocedure('public.atlas_simulate_debit(uuid,numeric,text,uuid)') is null then
    raise exception 'Missing RPC public.atlas_simulate_debit(uuid,numeric,text,uuid)';
  end if;

  if not has_function_privilege('anon', 'public.atlas_simulate_debit(uuid,numeric,text,uuid)', 'EXECUTE')
     = false then
    raise exception 'anon must not have EXECUTE on atlas_simulate_debit';
  end if;

  if not has_function_privilege('authenticated', 'public.atlas_simulate_debit(uuid,numeric,text,uuid)', 'EXECUTE') then
    raise exception 'authenticated must have EXECUTE on atlas_simulate_debit';
  end if;

  if not exists (
    select 1 from pg_trigger
    where tgname = 'atlas_on_auth_user_created' and not tgisinternal
  ) then
    raise exception 'Missing auth user creation trigger';
  end if;
end;
$$;

-- Review the effective RLS policies:
select schemaname, tablename, policyname, roles, cmd, qual, with_check
from pg_policies
where schemaname = 'public'
  and tablename in ('profiles','demo_accounts','demo_transactions')
order by tablename, policyname;

-- Confirm table RLS flags:
select n.nspname as schema_name, c.relname as table_name,
       c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as force_rls
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in ('profiles','demo_accounts','demo_transactions')
order by c.relname;

-- IMPORTANT: still test with two separate authenticated test users.
-- Each user must only see their own profile, demo account and transactions.
-- The anon role must not execute the debit RPC. A repeated idempotency key
-- with identical inputs must not create a second transaction.
