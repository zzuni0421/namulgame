-- NAMUL INVESTMENT LAB post-migration validation
-- READ ONLY. Run only after namul-investment-lab.sql has been applied.
-- Returns a JSON report. A false check must be resolved before production use.

with checks as (
  select
    to_regclass('public.namul_investment_accounts') is not null as accounts_table,
    to_regclass('public.namul_investment_positions') is not null as positions_table,
    to_regclass('public.namul_investment_orders') is not null as orders_table,
    to_regclass('public.namul_investment_ledger') is not null as ledger_table,
    to_regclass('public.namul_investment_dividend_events') is not null as dividends_table,
    to_regclass('public.namul_investment_competitions') is not null as competitions_table,
    to_regprocedure('public.namul_investment_place_order(text,text,text,numeric,numeric,uuid,uuid)') is not null as place_order_rpc,
    to_regprocedure('public.namul_investment_cancel_order(uuid)') is not null as cancel_order_rpc,
    to_regprocedure('public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid)') is not null as idempotent_admin_cash_rpc,
    to_regprocedure('public.namul_investment_admin_pay_dividend(text,numeric,text,uuid)') is not null as idempotent_dividend_rpc,
    to_regprocedure('public.namul_investment_settle_competition_pending(uuid)') is not null as competition_settlement_rpc,
    exists(select 1 from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='namul_investment_competitions' and t.tgname='namul_investment_competition_end_settlement' and not t.tgisinternal) as settlement_trigger
),
rls as (
  select
    bool_and(c.relrowsecurity) filter (where c.relname in (
      'namul_investment_accounts','namul_investment_positions',
      'namul_investment_orders','namul_investment_ledger'
    )) as financial_rls_enabled
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public'
),
permissions as (
  select
    not has_table_privilege('anon','public.namul_investment_accounts','insert')
      and not has_table_privilege('anon','public.namul_investment_accounts','update')
      and not has_table_privilege('authenticated','public.namul_investment_accounts','insert')
      and not has_table_privilege('authenticated','public.namul_investment_accounts','update')
      and not has_table_privilege('anon','public.namul_investment_positions','insert')
      and not has_table_privilege('authenticated','public.namul_investment_positions','insert')
      and not has_table_privilege('anon','public.namul_investment_orders','insert')
      and not has_table_privilege('authenticated','public.namul_investment_orders','insert')
      and not has_table_privilege('anon','public.namul_investment_ledger','insert')
      and not has_table_privilege('authenticated','public.namul_investment_ledger','insert')
      and not has_table_privilege('anon','public.namul_investment_assets','insert')
      and not has_table_privilege('authenticated','public.namul_investment_assets','insert')
      and not has_table_privilege('anon','public.namul_investment_quotes','update')
      and not has_table_privilege('authenticated','public.namul_investment_quotes','update')
      and not has_table_privilege('anon','public.namul_investment_competitions','insert')
      and not has_table_privilege('authenticated','public.namul_investment_competitions','insert')
      as no_direct_financial_writes,
    has_function_privilege('authenticated',
      'public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid)','execute')
      as admin_cash_rpc_executable,
    not has_function_privilege('anon',
      'public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid)','execute')
      as admin_cash_rpc_not_public
),
idempotency as (
  select
    exists(select 1 from pg_indexes where schemaname='public'
      and indexname='namul_investment_ledger_idempotency_unique') as ledger_key_unique,
    exists(select 1 from pg_indexes where schemaname='public'
      and indexname='namul_investment_dividend_idempotency_unique') as dividend_key_unique
)
select jsonb_build_object(
  'objects',(select to_jsonb(checks) from checks),
  'security',(select to_jsonb(rls) from rls),
  'permissions',(select to_jsonb(permissions) from permissions),
  'idempotency',(select to_jsonb(idempotency) from idempotency),
  'namul_coin_ledger_exists',to_regclass('public.namul_coin_ledger') is not null,
  'admin_check_exists',to_regprocedure('public.namul_is_admin()') is not null
) as namul_investment_postflight;
