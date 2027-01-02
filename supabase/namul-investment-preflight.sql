-- NAMUL INVESTMENT LAB production preflight
-- READ ONLY: run in the existing Supabase SQL Editor before applying
-- namul-investment-lab.sql. This does not modify or expose user balances.

-- 1) Existing public tables whose names suggest legacy investment data.
select table_name, table_type
from information_schema.tables
where table_schema='public'
  and table_type='BASE TABLE'
  and table_name ~* '(stock|invest|portfolio|holding|trade|market|broker|order|finance)'
order by table_name;

-- 2) Columns in those tables. This helps identify undocumented legacy schemas.
select table_name, column_name, data_type, is_nullable
from information_schema.columns
where table_schema='public'
  and table_name ~* '(stock|invest|portfolio|holding|trade|market|broker|order|finance)'
order by table_name, ordinal_position;

-- 3) Existing public functions/RPCs with investment-related names.
select
  n.nspname as schema_name,
  p.proname as function_name,
  pg_get_function_identity_arguments(p.oid) as arguments,
  pg_get_function_result(p.oid) as return_type
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and p.proname ~* '(stock|invest|portfolio|holding|trade|market|broker|order|finance)'
order by p.proname, arguments;

-- 4) Policies attached to any likely legacy investment tables.
select schemaname, tablename, policyname, roles, cmd
from pg_policies
where schemaname='public'
  and tablename ~* '(stock|invest|portfolio|holding|trade|market|broker|order|finance)'
order by tablename, policyname;

-- 5) Game-save keys that may contain an old investment save.
-- Only key names and row counts are returned; payloads are intentionally not selected.
select save_key, count(*) as saved_rows, max(updated_at) as most_recent_update
from public.game_saves
where save_key ~* '(stock|invest|portfolio|holding|trade|finance)'
group by save_key
order by save_key;

-- 6) Confirm the existing account/admin functions that the new system will reuse.
select
  to_regprocedure('public.namul_is_admin()') as existing_admin_check,
  to_regclass('public.profiles') as existing_profiles_table,
  to_regclass('public.game_saves') as existing_game_saves_table,
  to_regclass('public.namul_coin_ledger') as existing_coin_ledger_table;
