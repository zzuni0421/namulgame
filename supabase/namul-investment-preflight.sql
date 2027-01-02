-- NAMUL INVESTMENT LAB production preflight
-- READ ONLY. Run this in Supabase SQL Editor.
-- Returns ONE result row containing all inspection categories.
-- Does not modify tables, accounts, balances, saved payloads, or Namul Coins.
-- Do not apply the new investment schema until these results are reviewed.

with
legacy_tables as (
  select table_name, table_type
  from information_schema.tables
  where table_schema='public'
    and table_type='BASE TABLE'
    and table_name ~* '(stock|invest|portfolio|holding|trade|market|broker|order|finance)'
),
legacy_columns as (
  select c.table_name,c.column_name,c.data_type,c.is_nullable
  from information_schema.columns c
  where c.table_schema='public'
    and c.table_name ~* '(stock|invest|portfolio|holding|trade|market|broker|order|finance)'
),
legacy_functions as (
  select n.nspname as schema_name,p.proname as function_name,
    pg_get_function_identity_arguments(p.oid) as arguments,
    pg_get_function_result(p.oid) as return_type
  from pg_proc p
  join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public'
    and p.proname ~* '(stock|invest|portfolio|holding|trade|market|broker|order|finance)'
),
legacy_policies as (
  select schemaname,tablename,policyname,roles,cmd
  from pg_policies
  where schemaname='public'
    and tablename ~* '(stock|invest|portfolio|holding|trade|market|broker|order|finance)'
),
save_keys as (
  select save_key,count(*) as saved_rows,max(updated_at) as most_recent_update
  from public.game_saves
  where save_key ~* '(stock|invest|portfolio|holding|trade|finance)'
  group by save_key
),
core_objects as (
  select
    to_regprocedure('public.namul_is_admin()')::text as existing_admin_check,
    to_regclass('public.profiles')::text as existing_profiles_table,
    to_regclass('public.game_saves')::text as existing_game_saves_table,
    to_regclass('public.namul_coin_ledger')::text as existing_coin_ledger_table
)
select jsonb_build_object(
  'legacy_investment_tables',
    coalesce((select jsonb_agg(to_jsonb(t) order by t.table_name) from legacy_tables t),'[]'::jsonb),
  'legacy_investment_columns',
    coalesce((select jsonb_agg(to_jsonb(c) order by c.table_name,c.column_name) from legacy_columns c),'[]'::jsonb),
  'legacy_investment_functions',
    coalesce((select jsonb_agg(to_jsonb(f) order by f.function_name,f.arguments) from legacy_functions f),'[]'::jsonb),
  'legacy_investment_policies',
    coalesce((select jsonb_agg(to_jsonb(p) order by p.tablename,p.policyname) from legacy_policies p),'[]'::jsonb),
  'possible_legacy_game_save_keys',
    coalesce((select jsonb_agg(to_jsonb(k) order by k.save_key) from save_keys k),'[]'::jsonb),
  'required_existing_objects',
    (select to_jsonb(c) from core_objects c)
) as namul_investment_preflight;
