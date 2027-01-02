-- NAMUL INVESTMENT LAB
-- Additive migration only. Does not alter profiles, Namul Coins, game saves, or existing admin tables.
-- Apply in Supabase SQL Editor after reviewing the production schema.
-- All balances are virtual; no real-money deposits or withdrawals are supported.

create extension if not exists pgcrypto;

create table if not exists public.namul_investment_competitions (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  period_type text not null check (period_type in ('daily','weekly','monthly','seasonal')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  starting_cash_krw numeric(24,2) not null default 10000000 check (starting_cash_krw > 0),
  status text not null default 'scheduled' check (status in ('scheduled','active','ended','cancelled')),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);

create table if not exists public.namul_investment_assets (
  asset_key text primary key,
  symbol text not null unique,
  name text not null,
  market text not null check (market in ('KOSPI','KOSDAQ','NYSE','NASDAQ','GLOBAL_ETF','CRYPTO','NAMUL_SIM')),
  exchange text not null,
  currency text not null check (currency in ('KRW','USD')),
  asset_type text not null check (asset_type in ('stock','etf','crypto','simulated')),
  is_simulated boolean not null default false,
  provider_code text,
  provider_symbol text,
  is_active boolean not null default true,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.namul_investment_quotes (
  asset_key text primary key references public.namul_investment_assets(asset_key) on delete restrict,
  price numeric(28,10) not null check (price > 0),
  price_krw numeric(28,6) not null check (price_krw > 0),
  previous_close numeric(28,10),
  change_percent numeric(14,6),
  source text not null,
  quote_kind text not null check (quote_kind in ('real','simulated')),
  status text not null default 'live' check (status in ('live','stale','unavailable')),
  source_timestamp timestamptz not null,
  received_at timestamptz not null default now(),
  metadata jsonb not null default '{}'::jsonb
);

create table if not exists public.namul_investment_price_history (
  id bigint generated always as identity primary key,
  asset_key text not null references public.namul_investment_assets(asset_key) on delete cascade,
  price numeric(28,10) not null check (price > 0),
  price_krw numeric(28,6) not null check (price_krw > 0),
  quote_kind text not null check (quote_kind in ('real','simulated')),
  source text not null,
  source_timestamp timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists namul_investment_price_history_asset_time
  on public.namul_investment_price_history(asset_key, source_timestamp desc);

create table if not exists public.namul_investment_fx_rates (
  currency_pair text primary key check (currency_pair = 'USD_KRW'),
  rate numeric(20,8) not null check (rate > 0),
  source text not null,
  source_timestamp timestamptz not null,
  received_at timestamptz not null default now(),
  status text not null default 'live' check (status in ('live','stale','unavailable'))
);

create table if not exists public.namul_investment_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  account_type text not null check (account_type in ('personal','competition')),
  competition_id uuid references public.namul_investment_competitions(id) on delete restrict,
  cash_krw numeric(24,2) not null default 0 check (cash_krw >= 0),
  cash_usd numeric(24,8) not null default 0 check (cash_usd >= 0),
  reserved_krw numeric(24,2) not null default 0 check (reserved_krw >= 0),
  reserved_usd numeric(24,8) not null default 0 check (reserved_usd >= 0),
  initial_capital_krw numeric(24,2) not null default 10000000 check (initial_capital_krw > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (account_type = 'personal' and competition_id is null)
    or (account_type = 'competition' and competition_id is not null)
  )
);

create unique index if not exists namul_investment_personal_account_unique
  on public.namul_investment_accounts(user_id)
  where account_type = 'personal';

create unique index if not exists namul_investment_competition_account_unique
  on public.namul_investment_accounts(user_id, competition_id)
  where account_type = 'competition';

create table if not exists public.namul_investment_positions (
  account_id uuid not null references public.namul_investment_accounts(id) on delete cascade,
  asset_key text not null references public.namul_investment_assets(asset_key) on delete restrict,
  quantity numeric(24,8) not null default 0 check (quantity >= 0),
  reserved_quantity numeric(24,8) not null default 0 check (reserved_quantity >= 0),
  average_price numeric(28,10) not null default 0,
  average_cost_krw numeric(28,6) not null default 0,
  realized_pnl_krw numeric(24,2) not null default 0,
  updated_at timestamptz not null default now(),
  primary key (account_id, asset_key),
  check (reserved_quantity <= quantity)
);

create table if not exists public.namul_investment_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  account_id uuid not null references public.namul_investment_accounts(id) on delete cascade,
  asset_key text not null references public.namul_investment_assets(asset_key) on delete restrict,
  side text not null check (side in ('buy','sell')),
  order_type text not null check (order_type in ('market','limit')),
  quantity numeric(24,8) not null check (quantity > 0),
  limit_price numeric(28,10),
  status text not null default 'pending' check (status in ('pending','filled','cancelled','rejected')),
  filled_quantity numeric(24,8) not null default 0,
  fill_price numeric(28,10),
  fee numeric(24,8) not null default 0,
  currency text not null check (currency in ('KRW','USD')),
  reserved_cash numeric(28,8) not null default 0,
  reserved_quantity numeric(24,8) not null default 0,
  idempotency_key uuid not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, idempotency_key)
);

create index if not exists namul_investment_orders_user_recent
  on public.namul_investment_orders(user_id, created_at desc);

create index if not exists namul_investment_orders_pending
  on public.namul_investment_orders(status, asset_key, created_at)
  where status = 'pending';

create table if not exists public.namul_investment_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete restrict,
  account_id uuid not null references public.namul_investment_accounts(id) on delete restrict,
  order_id uuid references public.namul_investment_orders(id) on delete restrict,
  asset_key text references public.namul_investment_assets(asset_key) on delete restrict,
  event_type text not null check (event_type in ('initial_funding','buy','sell','fee','fx','admin_adjustment','dividend')),
  idempotency_key uuid,
  currency text not null check (currency in ('KRW','USD')),
  quantity numeric(24,8) not null default 0,
  price numeric(28,10) not null default 0,
  gross_amount numeric(28,8) not null default 0,
  fee numeric(28,8) not null default 0,
  cash_delta numeric(28,8) not null default 0,
  realized_pnl_krw numeric(24,2) not null default 0,
  memo text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists namul_investment_ledger_account_recent
  on public.namul_investment_ledger(account_id, created_at desc, id desc);
create unique index if not exists namul_investment_ledger_idempotency_unique
  on public.namul_investment_ledger(user_id,idempotency_key)
  where idempotency_key is not null;

create or replace function public.namul_investment_prevent_ledger_mutation()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $function$
begin
  raise exception 'INVESTMENT_LEDGER_IMMUTABLE';
end;
$function$;

drop trigger if exists namul_investment_ledger_immutable on public.namul_investment_ledger;
create trigger namul_investment_ledger_immutable
before update or delete on public.namul_investment_ledger
for each row execute function public.namul_investment_prevent_ledger_mutation();

create table if not exists public.namul_investment_watchlist (
  user_id uuid not null references auth.users(id) on delete cascade,
  asset_key text not null references public.namul_investment_assets(asset_key) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, asset_key)
);

create table if not exists public.namul_investment_dividend_events (
  id uuid primary key default gen_random_uuid(),
  asset_key text not null references public.namul_investment_assets(asset_key) on delete restrict,
  amount_per_share numeric(28,10) not null check (amount_per_share > 0),
  currency text not null check (currency in ('KRW','USD')),
  record_at timestamptz not null default now(),
  paid_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.namul_investment_admin_audit (
  id bigint generated always as identity primary key,
  actor_id uuid references auth.users(id) on delete set null,
  action text not null,
  target_user_id uuid references auth.users(id) on delete set null,
  account_id uuid references public.namul_investment_accounts(id) on delete set null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.namul_investment_hall_of_fame (
  competition_id uuid not null references public.namul_investment_competitions(id) on delete restrict,
  final_rank integer not null,
  user_id uuid not null references auth.users(id) on delete restrict,
  nickname text not null,
  total_value_krw numeric(24,2) not null,
  initial_capital_krw numeric(24,2) not null,
  return_percent numeric(14,4) not null,
  finalized_at timestamptz not null default now(),
  primary key (competition_id, user_id),
  unique (competition_id, final_rank)
);
create index if not exists namul_investment_hall_recent
  on public.namul_investment_hall_of_fame(finalized_at desc, final_rank);

create table if not exists public.namul_investment_market_state (
  singleton boolean primary key default true check (singleton),
  last_simulation_tick_at timestamptz,
  last_provider_refresh_at timestamptz,
  last_krx_refresh_at timestamptz,
  last_crypto_refresh_at timestamptz,
  last_fx_refresh_at timestamptz
);
alter table public.namul_investment_market_state
  add column if not exists last_krx_refresh_at timestamptz,
  add column if not exists last_crypto_refresh_at timestamptz,
  add column if not exists last_fx_refresh_at timestamptz;
insert into public.namul_investment_market_state(singleton,last_simulation_tick_at,last_provider_refresh_at)
values(true,null,null) on conflict(singleton) do nothing;

create or replace function public.namul_investment_claim_market_refresh(
  p_provider text default 'crypto',
  p_min_interval_seconds integer default 60
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_claimed integer;
  v_provider text := lower(coalesce(p_provider,''));
  v_interval integer := greatest(15,least(coalesce(p_min_interval_seconds,60),604800));
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_provider not in ('krx','crypto','fx') then raise exception 'INVALID_MARKET_PROVIDER'; end if;

  update public.namul_investment_market_state
    set last_krx_refresh_at=case when v_provider='krx' then now() else last_krx_refresh_at end,
        last_crypto_refresh_at=case when v_provider='crypto' then now() else last_crypto_refresh_at end,
        last_fx_refresh_at=case when v_provider='fx' then now() else last_fx_refresh_at end,
        last_provider_refresh_at=now()
    where singleton=true
      and case v_provider
        when 'krx' then last_krx_refresh_at is null
          or last_krx_refresh_at < now()-make_interval(secs=>v_interval)
        when 'crypto' then last_crypto_refresh_at is null
          or last_crypto_refresh_at < now()-make_interval(secs=>v_interval)
        when 'fx' then last_fx_refresh_at is null
          or last_fx_refresh_at < now()-make_interval(secs=>v_interval)
        else false
      end;

  get diagnostics v_claimed = row_count;
  return v_claimed = 1;
end;
$function$;

-- RLS: market reference data is readable; user financial records are private.
alter table public.namul_investment_competitions enable row level security;
alter table public.namul_investment_assets enable row level security;
alter table public.namul_investment_quotes enable row level security;
alter table public.namul_investment_price_history enable row level security;
alter table public.namul_investment_fx_rates enable row level security;
alter table public.namul_investment_accounts enable row level security;
alter table public.namul_investment_positions enable row level security;
alter table public.namul_investment_orders enable row level security;
alter table public.namul_investment_ledger enable row level security;
alter table public.namul_investment_watchlist enable row level security;
alter table public.namul_investment_dividend_events enable row level security;
alter table public.namul_investment_admin_audit enable row level security;
alter table public.namul_investment_hall_of_fame enable row level security;
alter table public.namul_investment_market_state enable row level security;

drop policy if exists namul_investment_market_read on public.namul_investment_assets;
create policy namul_investment_market_read on public.namul_investment_assets
  for select to anon, authenticated using (is_active = true);

drop policy if exists namul_investment_quotes_read on public.namul_investment_quotes;
create policy namul_investment_quotes_read on public.namul_investment_quotes
  for select to anon, authenticated using (true);

drop policy if exists namul_investment_price_history_read on public.namul_investment_price_history;
create policy namul_investment_price_history_read on public.namul_investment_price_history
  for select to anon, authenticated using (true);

drop policy if exists namul_investment_fx_read on public.namul_investment_fx_rates;
create policy namul_investment_fx_read on public.namul_investment_fx_rates
  for select to anon, authenticated using (true);

drop policy if exists namul_investment_competitions_read on public.namul_investment_competitions;
create policy namul_investment_competitions_read on public.namul_investment_competitions
  for select to anon, authenticated using (status in ('scheduled','active','ended'));

drop policy if exists namul_investment_accounts_read_own on public.namul_investment_accounts;
create policy namul_investment_accounts_read_own on public.namul_investment_accounts
  for select to authenticated using (user_id = auth.uid());

drop policy if exists namul_investment_positions_read_own on public.namul_investment_positions;
create policy namul_investment_positions_read_own on public.namul_investment_positions
  for select to authenticated using (
    exists (select 1 from public.namul_investment_accounts a
      where a.id = account_id and a.user_id = auth.uid())
  );

drop policy if exists namul_investment_orders_read_own on public.namul_investment_orders;
create policy namul_investment_orders_read_own on public.namul_investment_orders
  for select to authenticated using (user_id = auth.uid());

drop policy if exists namul_investment_ledger_read_own on public.namul_investment_ledger;
create policy namul_investment_ledger_read_own on public.namul_investment_ledger
  for select to authenticated using (user_id = auth.uid());

drop policy if exists namul_investment_watchlist_own on public.namul_investment_watchlist;
create policy namul_investment_watchlist_own on public.namul_investment_watchlist
  for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists namul_investment_dividends_read on public.namul_investment_dividend_events;
create policy namul_investment_dividends_read on public.namul_investment_dividend_events
  for select to authenticated using (true);

-- Do not grant authenticated users direct writes to balances, positions, orders, or ledger.
revoke all on public.namul_investment_accounts from anon, authenticated;
revoke all on public.namul_investment_positions from anon, authenticated;
revoke all on public.namul_investment_orders from anon, authenticated;
revoke all on public.namul_investment_ledger from anon, authenticated;
revoke all on public.namul_investment_admin_audit from anon, authenticated;
revoke all on public.namul_investment_hall_of_fame from anon, authenticated;
revoke all on public.namul_investment_market_state from anon, authenticated;
grant select on public.namul_investment_accounts to authenticated;
grant select on public.namul_investment_positions to authenticated;
grant select on public.namul_investment_orders to authenticated;
grant select on public.namul_investment_ledger to authenticated;
grant select on public.namul_investment_assets to anon, authenticated;
grant select on public.namul_investment_quotes to anon, authenticated;
grant select on public.namul_investment_price_history to authenticated;
grant select on public.namul_investment_fx_rates to anon, authenticated;
grant select on public.namul_investment_competitions to anon, authenticated;
grant select on public.namul_investment_dividend_events to authenticated;
grant select, insert, delete on public.namul_investment_watchlist to authenticated;

-- Initial catalog. Real-market quote rows are intentionally NOT fabricated here.
insert into public.namul_investment_assets
(asset_key,symbol,name,market,exchange,currency,asset_type,is_simulated,provider_code,provider_symbol)
values
('kr-samsung','005930','삼성전자','KOSPI','KRX','KRW','stock',false,'DATA_GO_KR','005930'),
('kr-sk-hynix','000660','SK하이닉스','KOSPI','KRX','KRW','stock',false,'DATA_GO_KR','000660'),
('kr-naver','035420','NAVER','KOSPI','KRX','KRW','stock',false,'DATA_GO_KR','035420'),
('kr-kakao','035720','카카오','KOSPI','KRX','KRW','stock',false,'DATA_GO_KR','035720'),
('kr-ecopro','086520','에코프로','KOSDAQ','KRX','KRW','stock',false,'DATA_GO_KR','086520'),
('us-apple','AAPL','Apple','NASDAQ','NASDAQ','USD','stock',false,'US_PROVIDER','AAPL'),
('us-microsoft','MSFT','Microsoft','NASDAQ','NASDAQ','USD','stock',false,'US_PROVIDER','MSFT'),
('us-nvidia','NVDA','NVIDIA','NASDAQ','NASDAQ','USD','stock',false,'US_PROVIDER','NVDA'),
('us-coca-cola','KO','Coca-Cola','NYSE','NYSE','USD','stock',false,'US_PROVIDER','KO'),
('us-visa','V','Visa','NYSE','NYSE','USD','stock',false,'US_PROVIDER','V'),
('etf-spy','SPY','SPDR S&P 500 ETF','GLOBAL_ETF','NYSE ARCA','USD','etf',false,'US_PROVIDER','SPY'),
('etf-qqq','QQQ','Invesco QQQ ETF','GLOBAL_ETF','NASDAQ','USD','etf',false,'US_PROVIDER','QQQ'),
('crypto-btc','BTCUSDT','Bitcoin','CRYPTO','BINANCE','USD','crypto',false,'BINANCE','BTCUSDT'),
('crypto-eth','ETHUSDT','Ethereum','CRYPTO','BINANCE','USD','crypto',false,'BINANCE','ETHUSDT'),
('sim-namul','NAMUL','NAMUL LAB','NAMUL_SIM','NAMUL EXCHANGE','KRW','simulated',true,'NAMUL_SIM',null),
('sim-sprout','SPROUT','SPROUT TECH','NAMUL_SIM','NAMUL EXCHANGE','KRW','simulated',true,'NAMUL_SIM',null),
('sim-leaf','LEAF','GREEN LEAF','NAMUL_SIM','NAMUL EXCHANGE','KRW','simulated',true,'NAMUL_SIM',null),
('sim-root','ROOT','ROOT ENERGY','NAMUL_SIM','NAMUL EXCHANGE','KRW','simulated',true,'NAMUL_SIM',null)
on conflict (asset_key) do nothing;

insert into public.namul_investment_quotes
(asset_key,price,price_krw,previous_close,change_percent,source,quote_kind,status,source_timestamp,received_at)
values
('sim-namul',12500,12500,12500,0,'NAMUL SIMULATED MARKET','simulated','live',now(),now()),
('sim-sprout',8400,8400,8400,0,'NAMUL SIMULATED MARKET','simulated','live',now(),now()),
('sim-leaf',23000,23000,23000,0,'NAMUL SIMULATED MARKET','simulated','live',now(),now()),
('sim-root',5700,5700,5700,0,'NAMUL SIMULATED MARKET','simulated','live',now(),now())
on conflict (asset_key) do nothing;

create or replace function public.namul_investment_capture_hall_of_fame(p_competition_id uuid)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_inserted integer;
begin
  perform pg_advisory_xact_lock(hashtext(p_competition_id::text));
  if not exists (
    select 1 from public.namul_investment_competitions
    where id=p_competition_id and status='ended'
  ) then
    raise exception 'COMPETITION_NOT_ENDED';
  end if;

  with fx as (
    select rate from public.namul_investment_fx_rates
    where currency_pair='USD_KRW' and status='live'
      and source_timestamp >= now()-interval '5 days'
    order by source_timestamp desc limit 1
  ),
  totals as (
    select a.user_id,coalesce(p.nickname,'닉네임 없음') as nickname,
      a.initial_capital_krw,
      a.cash_krw+(a.cash_usd*coalesce((select rate from fx),0))
        +coalesce(sum(case
          when q.status='live' and q.source_timestamp>=now()-interval '5 days'
          then pos.quantity*q.price_krw else 0 end),0) as total_value
    from public.namul_investment_accounts a
    left join public.profiles p on p.user_id=a.user_id
    left join public.namul_investment_positions pos on pos.account_id=a.id
    left join public.namul_investment_quotes q on q.asset_key=pos.asset_key
    where a.account_type='competition' and a.competition_id=p_competition_id
    group by a.user_id,p.nickname,a.initial_capital_krw,a.cash_krw,a.cash_usd
  ),
  ranked as (
    select row_number() over(order by total_value desc,user_id) as final_rank,
      user_id,nickname,initial_capital_krw,total_value
    from totals
  )
  insert into public.namul_investment_hall_of_fame(
    competition_id,final_rank,user_id,nickname,total_value_krw,
    initial_capital_krw,return_percent
  )
  select p_competition_id,final_rank,user_id,nickname,round(total_value,2),
    initial_capital_krw,round(((total_value/initial_capital_krw)-1)*100,4)
  from ranked
  on conflict (competition_id,user_id) do nothing;

  get diagnostics v_inserted = row_count;
  return v_inserted;
end;
$function$;

create or replace function public.namul_investment_get_or_create_account(p_competition_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_user uuid := auth.uid();
  v_account public.namul_investment_accounts%rowtype;
  v_start numeric(24,2) := 10000000;
  v_created integer := 0;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;

  update public.namul_investment_competitions
    set status='ended'
    where status in ('active','scheduled') and ends_at<=now();
  perform public.namul_investment_capture_hall_of_fame(c.id)
    from public.namul_investment_competitions c
    where c.status='ended'
      and not exists (
        select 1 from public.namul_investment_hall_of_fame h where h.competition_id=c.id
      );
  update public.namul_investment_competitions
    set status='active'
    where status='scheduled' and starts_at<=now() and ends_at>now();

  if p_competition_id is null then
    insert into public.namul_investment_accounts(user_id,account_type,cash_krw,initial_capital_krw)
    values(v_user,'personal',10000000,10000000)
    on conflict (user_id) where account_type = 'personal' do nothing;
    get diagnostics v_created = row_count;
    select * into v_account from public.namul_investment_accounts
      where user_id=v_user and account_type='personal' for update;
    if v_created=1 then
      insert into public.namul_investment_ledger(user_id,account_id,event_type,currency,cash_delta,memo)
      values(v_user,v_account.id,'initial_funding','KRW',v_account.initial_capital_krw,'개인 모의투자 초기 자본');
    end if;
  else
    select starting_cash_krw into v_start
      from public.namul_investment_competitions
      where id=p_competition_id and status='active'
        and now() between starts_at and ends_at
      for update;
    if not found then raise exception 'COMPETITION_NOT_ACTIVE'; end if;

    insert into public.namul_investment_accounts(user_id,account_type,competition_id,cash_krw,initial_capital_krw)
    values(v_user,'competition',p_competition_id,v_start,v_start)
    on conflict (user_id,competition_id) where account_type = 'competition' do nothing;
    get diagnostics v_created = row_count;
    select * into v_account from public.namul_investment_accounts
      where user_id=v_user and account_type='competition' and competition_id=p_competition_id for update;
    if v_created=1 then
      insert into public.namul_investment_ledger(user_id,account_id,event_type,currency,cash_delta,memo,metadata)
      values(v_user,v_account.id,'initial_funding','KRW',v_account.initial_capital_krw,'대회 모의투자 초기 자본',jsonb_build_object('competition_id',p_competition_id));
    end if;
  end if;

  return jsonb_build_object(
    'account_id',v_account.id,
    'account_type',v_account.account_type,
    'competition_id',v_account.competition_id,
    'cash_krw',v_account.cash_krw,
    'cash_usd',v_account.cash_usd,
    'reserved_krw',v_account.reserved_krw,
    'reserved_usd',v_account.reserved_usd,
    'initial_capital_krw',v_account.initial_capital_krw
  );
end;
$function$;

create or replace function public.namul_investment_tick_simulated_market()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_count integer;
  v_last_tick timestamptz;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;

  select last_simulation_tick_at into v_last_tick
    from public.namul_investment_market_state
    where singleton=true
    for update;

  if v_last_tick is not null and v_last_tick > now()-interval '15 seconds' then
    return 0;
  end if;

  update public.namul_investment_market_state
    set last_simulation_tick_at=now()
    where singleton=true;

  with changes as materialized (
    select q.asset_key, q.price as old_price,
      greatest(1,round(q.price * (1 + ((random()-0.5)*0.03)),2)) as new_price
    from public.namul_investment_quotes q
    join public.namul_investment_assets a on a.asset_key=q.asset_key
    where a.is_simulated=true and a.is_active=true
  )
  update public.namul_investment_quotes q
    set previous_close=changes.old_price,
        price=changes.new_price,
        price_krw=changes.new_price,
        change_percent=round(((changes.new_price/changes.old_price)-1)*100,4),
        source='NAMUL SIMULATED MARKET',
        quote_kind='simulated',
        status='live',
        source_timestamp=now(),
        received_at=now()
  from changes
  where q.asset_key=changes.asset_key;

  get diagnostics v_count = row_count;

  insert into public.namul_investment_price_history(
    asset_key,price,price_krw,quote_kind,source,source_timestamp
  )
  select q.asset_key,q.price,q.price_krw,'simulated',q.source,q.source_timestamp
  from public.namul_investment_quotes q
  join public.namul_investment_assets a on a.asset_key=q.asset_key
  where a.is_simulated=true
    and q.received_at >= now()-interval '2 seconds';

  return v_count;
end;
$function$;

create or replace function public.namul_investment_process_pending_orders(p_asset_key text default null)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  o record;
  v_quote record;
  v_account record;
  v_comp record;
  p record;
  v_gross numeric(28,8);
  v_fee numeric(28,8);
  v_realized numeric(24,2);
  v_remaining numeric(24,8);
  v_filled integer := 0;
  v_currency text;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;

  update public.namul_investment_competitions
    set status='ended'
    where status in ('active','scheduled') and ends_at<=now();
  perform public.namul_investment_capture_hall_of_fame(c.id)
    from public.namul_investment_competitions c
    where c.status='ended'
      and not exists (select 1 from public.namul_investment_hall_of_fame h where h.competition_id=c.id);
  update public.namul_investment_competitions
    set status='active'
    where status='scheduled' and starts_at<=now() and ends_at>now();

  for o in
    select * from public.namul_investment_orders
    where user_id=auth.uid() and status='pending'
      and (p_asset_key is null or asset_key=p_asset_key)
    order by created_at
    for update skip locked
  loop
    select account_type,competition_id into v_account
      from public.namul_investment_accounts
      where id=o.account_id and user_id=auth.uid()
      for update;
    if not found then
      update public.namul_investment_orders set status='rejected',updated_at=now() where id=o.id;
      continue;
    end if;

    if v_account.account_type='competition' then
      select status,starts_at,ends_at into v_comp
        from public.namul_investment_competitions
        where id=v_account.competition_id
        for share;
      if not found or v_comp.status<>'active' or now()<v_comp.starts_at or now()>=v_comp.ends_at then
        if o.side='buy' then
          if o.currency='KRW' then
            update public.namul_investment_accounts
              set reserved_krw=greatest(0,reserved_krw-o.reserved_cash),updated_at=now()
              where id=o.account_id;
          else
            update public.namul_investment_accounts
              set reserved_usd=greatest(0,reserved_usd-o.reserved_cash),updated_at=now()
              where id=o.account_id;
          end if;
        elsif o.reserved_quantity>0 then
          update public.namul_investment_positions
            set reserved_quantity=greatest(0,reserved_quantity-o.reserved_quantity),updated_at=now()
            where account_id=o.account_id and asset_key=o.asset_key;
        end if;
        update public.namul_investment_orders set status='cancelled',updated_at=now() where id=o.id;
        continue;
      end if;
    end if;

    select a.currency,a.asset_type,q.price,q.price_krw,q.status,q.quote_kind,q.source_timestamp
      into v_quote
      from public.namul_investment_assets a
      join public.namul_investment_quotes q on q.asset_key=a.asset_key
      where a.asset_key=o.asset_key and a.is_active=true;
    if not found or v_quote.status <> 'live' then continue; end if;
    if (v_quote.quote_kind='real' and (
          (v_quote.asset_type='crypto' and v_quote.source_timestamp < now()-interval '15 minutes')
          or (v_quote.asset_type<>'crypto' and v_quote.source_timestamp < now()-interval '5 days')
        ))
       or (v_quote.quote_kind='simulated' and v_quote.source_timestamp < now()-interval '15 minutes') then
      continue;
    end if;

    if o.order_type='limit' then
      if o.side='buy' and v_quote.price > o.limit_price then continue; end if;
      if o.side='sell' and v_quote.price < o.limit_price then continue; end if;
    end if;

    v_currency := o.currency;
    v_gross := v_quote.price * o.quantity;
    v_fee := round(v_gross * 0.001,8);

    if o.side='buy' then
      if v_currency='KRW' then
        update public.namul_investment_accounts
          set reserved_krw=greatest(0,reserved_krw-o.reserved_cash),
              cash_krw=cash_krw-(v_gross+v_fee),updated_at=now()
          where id=o.account_id;
      else
        update public.namul_investment_accounts
          set reserved_usd=greatest(0,reserved_usd-o.reserved_cash),
              cash_usd=cash_usd-(v_gross+v_fee),updated_at=now()
          where id=o.account_id;
      end if;

      insert into public.namul_investment_positions(account_id,asset_key,quantity,average_price,average_cost_krw)
      values(o.account_id,o.asset_key,o.quantity,v_quote.price,round(v_quote.price_krw*1.001,6))
      on conflict(account_id,asset_key) do update
      set average_price=(
            (public.namul_investment_positions.average_price * public.namul_investment_positions.quantity)
            + (excluded.average_price * excluded.quantity)
          ) / nullif(public.namul_investment_positions.quantity + excluded.quantity,0),
          average_cost_krw=(
            (public.namul_investment_positions.average_cost_krw * public.namul_investment_positions.quantity)
            + (excluded.average_cost_krw * excluded.quantity)
          ) / nullif(public.namul_investment_positions.quantity + excluded.quantity,0),
          quantity=public.namul_investment_positions.quantity+excluded.quantity,
          updated_at=now();

      insert into public.namul_investment_ledger(
        user_id,account_id,order_id,asset_key,event_type,currency,quantity,price,gross_amount,fee,cash_delta,realized_pnl_krw
      ) values (
        o.user_id,o.account_id,o.id,o.asset_key,'buy',v_currency,o.quantity,v_quote.price,v_gross,v_fee,-(v_gross+v_fee),0
      );
    else
      select * into p from public.namul_investment_positions
        where account_id=o.account_id and asset_key=o.asset_key for update;
      if not found or p.quantity < o.quantity or p.reserved_quantity < o.reserved_quantity then
        if found and o.reserved_quantity > 0 then
          update public.namul_investment_positions
            set reserved_quantity=greatest(0,reserved_quantity-o.reserved_quantity),updated_at=now()
            where account_id=o.account_id and asset_key=o.asset_key;
        end if;
        update public.namul_investment_orders set status='rejected',updated_at=now() where id=o.id;
        continue;
      end if;

      v_realized := round((v_quote.price_krw*0.999-p.average_cost_krw)*o.quantity,2);
      v_remaining := p.quantity-o.quantity;

      if v_currency='KRW' then
        update public.namul_investment_accounts
          set reserved_krw=greatest(0,reserved_krw-o.reserved_cash),
              cash_krw=cash_krw+(v_gross-v_fee),updated_at=now()
          where id=o.account_id;
      else
        update public.namul_investment_accounts
          set reserved_usd=greatest(0,reserved_usd-o.reserved_cash),
              cash_usd=cash_usd+(v_gross-v_fee),updated_at=now()
          where id=o.account_id;
      end if;

      if v_remaining=0 and p.reserved_quantity-o.reserved_quantity=0 then
        delete from public.namul_investment_positions
          where account_id=o.account_id and asset_key=o.asset_key;
      else
        update public.namul_investment_positions
          set quantity=v_remaining,
              reserved_quantity=greatest(0,reserved_quantity-o.reserved_quantity),
              realized_pnl_krw=realized_pnl_krw+v_realized,
              updated_at=now()
          where account_id=o.account_id and asset_key=o.asset_key;
      end if;

      insert into public.namul_investment_ledger(
        user_id,account_id,order_id,asset_key,event_type,currency,quantity,price,gross_amount,fee,cash_delta,realized_pnl_krw
      ) values (
        o.user_id,o.account_id,o.id,o.asset_key,'sell',v_currency,-o.quantity,v_quote.price,v_gross,v_fee,(v_gross-v_fee),v_realized
      );
    end if;

    update public.namul_investment_orders
      set status='filled',filled_quantity=o.quantity,fill_price=v_quote.price,fee=v_fee,updated_at=now()
      where id=o.id;
    v_filled := v_filled+1;
  end loop;

  return v_filled;
end;
$function$;

create or replace function public.namul_investment_place_order(
  p_asset_key text,
  p_side text,
  p_order_type text,
  p_quantity numeric,
  p_limit_price numeric default null,
  p_idempotency_key uuid default gen_random_uuid(),
  p_competition_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_user uuid := auth.uid();
  v_account jsonb;
  v_account_id uuid;
  v_asset public.namul_investment_assets%rowtype;
  v_quote public.namul_investment_quotes%rowtype;
  v_cash numeric(28,8);
  v_reserved numeric(28,8);
  v_reserve numeric(28,8) := 0;
  v_limit numeric(28,10);
  v_position public.namul_investment_positions%rowtype;
  v_order_id uuid;
  v_existing public.namul_investment_orders%rowtype;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_quantity is null or p_quantity <= 0 or p_quantity > 100000000 then raise exception 'INVALID_QUANTITY'; end if;
  if p_side not in ('buy','sell') then raise exception 'INVALID_SIDE'; end if;
  if p_order_type not in ('market','limit') then raise exception 'INVALID_ORDER_TYPE'; end if;
  if p_order_type='limit' and (p_limit_price is null or p_limit_price <= 0) then raise exception 'INVALID_LIMIT_PRICE'; end if;
  if p_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_idempotency_key::text));

  select * into v_existing from public.namul_investment_orders
    where user_id=v_user and idempotency_key=p_idempotency_key;
  if found then
    return jsonb_build_object('ok',true,'order_id',v_existing.id,'status',v_existing.status,'duplicate',true);
  end if;

  v_account := public.namul_investment_get_or_create_account(p_competition_id);
  v_account_id := (v_account->>'account_id')::uuid;

  select * into v_asset from public.namul_investment_assets
    where asset_key=p_asset_key and is_active=true;
  if not found then raise exception 'ASSET_UNAVAILABLE'; end if;
  if v_asset.asset_type in ('stock','etf') and p_quantity <> trunc(p_quantity) then
    raise exception 'WHOLE_SHARES_REQUIRED';
  end if;

  select * into v_quote from public.namul_investment_quotes
    where asset_key=p_asset_key for update;
  if not found or v_quote.status <> 'live' then raise exception 'QUOTE_UNAVAILABLE'; end if;
  if (v_quote.quote_kind='real' and (
        (v_asset.asset_type='crypto' and v_quote.source_timestamp < now()-interval '15 minutes')
        or (v_asset.asset_type<>'crypto' and v_quote.source_timestamp < now()-interval '5 days')
      ))
     or (v_quote.quote_kind='simulated' and v_quote.source_timestamp < now()-interval '15 minutes') then
    raise exception 'QUOTE_STALE';
  end if;

  v_limit := case when p_order_type='market' then v_quote.price else p_limit_price end;

  perform 1 from public.namul_investment_accounts
    where id=v_account_id and user_id=v_user for update;

  if p_side='buy' then
    v_reserve := round(v_limit*p_quantity*1.001,8);
    if v_asset.currency='KRW' then
      select cash_krw,reserved_krw into v_cash,v_reserved
        from public.namul_investment_accounts where id=v_account_id;
      if v_cash-v_reserved < v_reserve then raise exception 'INSUFFICIENT_CASH'; end if;
      update public.namul_investment_accounts set reserved_krw=reserved_krw+v_reserve,updated_at=now() where id=v_account_id;
    else
      select cash_usd,reserved_usd into v_cash,v_reserved
        from public.namul_investment_accounts where id=v_account_id;
      if v_cash-v_reserved < v_reserve then raise exception 'INSUFFICIENT_CASH'; end if;
      update public.namul_investment_accounts set reserved_usd=reserved_usd+v_reserve,updated_at=now() where id=v_account_id;
    end if;
  else
    select * into v_position from public.namul_investment_positions
      where account_id=v_account_id and asset_key=p_asset_key for update;
    if not found or v_position.quantity-v_position.reserved_quantity < p_quantity then raise exception 'INSUFFICIENT_SHARES'; end if;
    update public.namul_investment_positions
      set reserved_quantity=reserved_quantity+p_quantity,updated_at=now()
      where account_id=v_account_id and asset_key=p_asset_key;
  end if;

  insert into public.namul_investment_orders(
    user_id,account_id,asset_key,side,order_type,quantity,limit_price,currency,reserved_cash,reserved_quantity,idempotency_key
  ) values (
    v_user,v_account_id,p_asset_key,p_side,p_order_type,p_quantity,
    case when p_order_type='limit' then p_limit_price else null end,
    v_asset.currency,
    case when p_side='buy' then v_reserve else 0 end,
    case when p_side='sell' then p_quantity else 0 end,
    p_idempotency_key
  ) returning id into v_order_id;

  perform public.namul_investment_process_pending_orders(p_asset_key);

  select * into v_existing from public.namul_investment_orders where id=v_order_id;
  return jsonb_build_object('ok',true,'order_id',v_order_id,'status',v_existing.status,'filled_quantity',v_existing.filled_quantity);
end;
$function$;

create or replace function public.namul_investment_cancel_order(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  o public.namul_investment_orders%rowtype;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into o from public.namul_investment_orders
    where id=p_order_id and user_id=auth.uid() for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if o.status <> 'pending' then raise exception 'ORDER_NOT_PENDING'; end if;

  perform 1 from public.namul_investment_accounts where id=o.account_id for update;
  if o.side='buy' then
    if o.currency='KRW' then
      update public.namul_investment_accounts set reserved_krw=greatest(0,reserved_krw-o.reserved_cash),updated_at=now() where id=o.account_id;
    else
      update public.namul_investment_accounts set reserved_usd=greatest(0,reserved_usd-o.reserved_cash),updated_at=now() where id=o.account_id;
    end if;
  else
    update public.namul_investment_positions
      set reserved_quantity=greatest(0,reserved_quantity-o.reserved_quantity),updated_at=now()
      where account_id=o.account_id and asset_key=o.asset_key;
  end if;
  update public.namul_investment_orders set status='cancelled',updated_at=now() where id=o.id;
  return jsonb_build_object('ok',true,'order_id',o.id,'status','cancelled');
end;
$function$;

create or replace function public.namul_investment_exchange_currency(p_from_currency text,p_amount numeric,p_competition_id uuid default null,p_idempotency_key uuid default gen_random_uuid())
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_account jsonb;
  v_account_id uuid;
  v_rate numeric(20,8);
  v_fee numeric(24,8);
  v_receive numeric(28,8);
  v_prior public.namul_investment_ledger%rowtype;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'INVALID_AMOUNT'; end if;
  if p_from_currency not in ('KRW','USD') then raise exception 'INVALID_CURRENCY'; end if;
  if p_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text || ':' || p_idempotency_key::text));
  select * into v_prior from public.namul_investment_ledger
    where user_id=auth.uid() and idempotency_key=p_idempotency_key;
  if found then
    return jsonb_build_object('ok',true,'duplicate',true,'ledger_id',v_prior.id,'metadata',v_prior.metadata);
  end if;
  v_account := public.namul_investment_get_or_create_account(p_competition_id);
  v_account_id := (v_account->>'account_id')::uuid;

  select rate into v_rate from public.namul_investment_fx_rates
    where currency_pair='USD_KRW' and status='live' and source_timestamp>now()-interval '5 days';
  if not found then raise exception 'FX_RATE_UNAVAILABLE'; end if;

  perform 1 from public.namul_investment_accounts where id=v_account_id for update;
  v_fee := round(p_amount*0.0015,8);

  if p_from_currency='KRW' then
    if (select cash_krw-reserved_krw from public.namul_investment_accounts where id=v_account_id) < p_amount then
      raise exception 'INSUFFICIENT_CASH';
    end if;
    v_receive := round((p_amount-v_fee)/v_rate,8);
    update public.namul_investment_accounts
      set cash_krw=cash_krw-p_amount,cash_usd=cash_usd+v_receive,updated_at=now()
      where id=v_account_id;
    insert into public.namul_investment_ledger(user_id,account_id,event_type,currency,gross_amount,fee,cash_delta,memo,metadata,idempotency_key)
      values(auth.uid(),v_account_id,'fx','KRW',p_amount,v_fee,-p_amount,'KRW to USD',jsonb_build_object('received_currency','USD','received_amount',v_receive,'usd_krw',v_rate),p_idempotency_key);
  else
    if (select cash_usd-reserved_usd from public.namul_investment_accounts where id=v_account_id) < p_amount then
      raise exception 'INSUFFICIENT_CASH';
    end if;
    v_receive := round((p_amount-v_fee)*v_rate,2);
    update public.namul_investment_accounts
      set cash_usd=cash_usd-p_amount,cash_krw=cash_krw+v_receive,updated_at=now()
      where id=v_account_id;
    insert into public.namul_investment_ledger(user_id,account_id,event_type,currency,gross_amount,fee,cash_delta,memo,metadata,idempotency_key)
      values(auth.uid(),v_account_id,'fx','USD',p_amount,v_fee,-p_amount,'USD to KRW',jsonb_build_object('received_currency','KRW','received_amount',v_receive,'usd_krw',v_rate),p_idempotency_key);
  end if;

  return jsonb_build_object('ok',true,'from_currency',p_from_currency,'amount',p_amount,'received_amount',v_receive,'fx_rate',v_rate,'fee',v_fee);
end;
$function$;

create or replace function public.namul_investment_join_competition(p_competition_id uuid)
returns jsonb
language sql
security definer
set search_path = public, pg_temp
as $function$
  select public.namul_investment_get_or_create_account(p_competition_id);
$function$;

create or replace function public.namul_investment_competition_leaderboard(p_competition_id uuid)
returns table(
  rank bigint,
  nickname text,
  total_value_krw numeric,
  return_percent numeric
)
language sql
stable
security definer
set search_path = public, pg_temp
as $function$
  with fx as (
    select rate from public.namul_investment_fx_rates
    where currency_pair='USD_KRW' and status='live' and source_timestamp>=now()-interval '5 days'
    order by source_timestamp desc limit 1
  ),
  totals as (
    select a.user_id,p.nickname,a.initial_capital_krw,
      a.cash_krw + (a.cash_usd * coalesce((select rate from fx),0)) +
      coalesce(sum(case when q.source_timestamp>=now()-interval '5 days' then pos.quantity*q.price_krw else 0 end),0) as total_value
    from public.namul_investment_accounts a
    join public.profiles p on p.user_id=a.user_id
    left join public.namul_investment_positions pos on pos.account_id=a.id
    left join public.namul_investment_quotes q on q.asset_key=pos.asset_key and q.status='live'
    where a.account_type='competition' and a.competition_id=p_competition_id
    group by a.user_id,p.nickname,a.initial_capital_krw,a.cash_krw,a.cash_usd
  )
  select row_number() over(order by total_value desc) as rank,
    nickname,round(total_value,2),
    round(((total_value/initial_capital_krw)-1)*100,4)
  from totals
  order by total_value desc;
$function$;

create or replace function public.namul_investment_admin_adjust_cash(
  p_user_id uuid,p_amount_krw numeric,p_reason text,p_competition_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_account public.namul_investment_accounts%rowtype;
  v_balance numeric(24,2);
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_user_id is null or p_amount_krw is null or p_amount_krw=0 or abs(p_amount_krw)>100000000 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if char_length(btrim(coalesce(p_reason,'')))<2 then raise exception 'INVALID_REASON'; end if;

  select * into v_account from public.namul_investment_accounts
    where user_id=p_user_id
      and ((p_competition_id is null and account_type='personal')
        or (p_competition_id is not null and account_type='competition' and competition_id=p_competition_id))
    for update;
  if not found then raise exception 'ACCOUNT_NOT_FOUND'; end if;
  if v_account.cash_krw + p_amount_krw < v_account.reserved_krw then raise exception 'INSUFFICIENT_BALANCE'; end if;

  update public.namul_investment_accounts
    set cash_krw=cash_krw+p_amount_krw,updated_at=now()
    where id=v_account.id returning cash_krw into v_balance;

  insert into public.namul_investment_ledger(
    user_id,account_id,event_type,currency,cash_delta,memo,metadata
  ) values (
    p_user_id,v_account.id,'admin_adjustment','KRW',p_amount_krw,left(btrim(p_reason),200),
    jsonb_build_object('actor_id',auth.uid())
  );

  insert into public.namul_investment_admin_audit(actor_id,action,target_user_id,account_id,details)
  values(auth.uid(),'cash_adjustment',p_user_id,v_account.id,jsonb_build_object('amount_krw',p_amount_krw,'reason',p_reason));

  return jsonb_build_object('ok',true,'balance_krw',v_balance);
end;
$function$;

create or replace function public.namul_investment_admin_create_competition(
  p_name text,p_period_type text,p_starts_at timestamptz,p_ends_at timestamptz,p_starting_cash_krw numeric default 10000000
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare v_id uuid;
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if char_length(btrim(coalesce(p_name,''))) not between 2 and 60 then raise exception 'INVALID_NAME'; end if;
  if p_period_type not in ('daily','weekly','monthly','seasonal') then raise exception 'INVALID_PERIOD'; end if;
  if p_starts_at is null or p_ends_at is null or p_ends_at<=p_starts_at then raise exception 'INVALID_DATES'; end if;
  if p_starting_cash_krw<=0 or p_starting_cash_krw>1000000000 then raise exception 'INVALID_STARTING_CASH'; end if;

  insert into public.namul_investment_competitions(name,period_type,starts_at,ends_at,starting_cash_krw,status,created_by)
  values(btrim(p_name),p_period_type,p_starts_at,p_ends_at,p_starting_cash_krw,
    case when now() between p_starts_at and p_ends_at then 'active' else 'scheduled' end,auth.uid())
  returning id into v_id;

  insert into public.namul_investment_admin_audit(actor_id,action,details)
  values(auth.uid(),'competition_create',jsonb_build_object('competition_id',v_id,'name',p_name,'period_type',p_period_type));

  return v_id;
end;
$function$;

create or replace function public.namul_investment_hall_of_fame(p_limit integer default 50)
returns table(
  competition_id uuid,
  competition_name text,
  period_type text,
  final_rank integer,
  nickname text,
  total_value_krw numeric,
  return_percent numeric,
  finalized_at timestamptz
)
language sql
stable
security definer
set search_path = public, pg_temp
as $function$
  select h.competition_id,c.name,c.period_type,h.final_rank,h.nickname,
    h.total_value_krw,h.return_percent,h.finalized_at
  from public.namul_investment_hall_of_fame h
  join public.namul_investment_competitions c on c.id=h.competition_id
  order by h.finalized_at desc,h.final_rank
  limit greatest(1,least(coalesce(p_limit,50),200));
$function$;

create or replace function public.namul_investment_account_performance(p_competition_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_account public.namul_investment_accounts%rowtype;
  v_fx numeric(20,8);
  v_position_value numeric(28,8) := 0;
  v_position_cost numeric(28,8) := 0;
  v_stale_positions integer := 0;
  v_realized numeric(24,2) := 0;
  v_dividends numeric(28,8) := 0;
  v_fees numeric(28,8) := 0;
  v_filled_orders bigint := 0;
  v_total numeric(28,8) := 0;
  v_return numeric(14,4) := 0;
  v_recorded_initial numeric(28,8) := 0;
  v_adjustments numeric(28,8) := 0;
  v_capital_base numeric(28,8) := 0;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;

  select * into v_account
  from public.namul_investment_accounts a
  where a.user_id=auth.uid()
    and (
      (p_competition_id is null and a.account_type='personal')
      or (p_competition_id is not null and a.account_type='competition' and a.competition_id=p_competition_id)
    );

  if not found then raise exception 'ACCOUNT_NOT_FOUND'; end if;

  select rate into v_fx
  from public.namul_investment_fx_rates
  where currency_pair='USD_KRW' and status='live'
    and source_timestamp>=now()-interval '5 days'
  order by source_timestamp desc
  limit 1;

  select
    coalesce(sum(case when q.status='live' and q.source_timestamp>=now()-interval '5 days'
      then p.quantity*q.price_krw else 0 end),0),
    coalesce(sum(case when q.status='live' and q.source_timestamp>=now()-interval '5 days'
      then p.quantity*p.average_cost_krw else 0 end),0),
    count(*) filter (where q.asset_key is null or q.status<>'live' or q.source_timestamp<now()-interval '5 days')::integer
  into v_position_value,v_position_cost,v_stale_positions
  from public.namul_investment_positions p
  left join public.namul_investment_quotes q on q.asset_key=p.asset_key
  where p.account_id=v_account.id and p.quantity>0;

  select coalesce(sum(l.realized_pnl_krw),0),
    coalesce(sum(case when l.event_type='dividend'
      then case when l.currency='USD' then l.cash_delta*coalesce(v_fx,0) else l.cash_delta end
      else 0 end),0),
    coalesce(sum(case when l.currency='USD'
      then l.fee*coalesce(v_fx,0) else l.fee end),0)
  into v_realized,v_dividends,v_fees
  from public.namul_investment_ledger l
  where l.account_id=v_account.id;

  select count(*) into v_filled_orders
  from public.namul_investment_orders o
  where o.account_id=v_account.id and o.status='filled';

  v_total := v_account.cash_krw + v_account.cash_usd*coalesce(v_fx,0) + v_position_value;
  select
    coalesce(sum(l.cash_delta) filter (where l.event_type='initial_funding'),0),
    coalesce(sum(l.cash_delta) filter (where l.event_type='admin_adjustment'),0)
  into v_recorded_initial,v_adjustments
  from public.namul_investment_ledger l
  where l.account_id=v_account.id;
  v_capital_base := case when v_recorded_initial>0
    then v_recorded_initial+v_adjustments
    else v_account.initial_capital_krw+v_adjustments
  end;
  if v_capital_base>0 then
    v_return := ((v_total/v_capital_base)-1)*100;
  end if;

  return jsonb_build_object(
    'account_id',v_account.id,
    'cash_krw',v_account.cash_krw,
    'cash_usd',v_account.cash_usd,
    'position_value_krw',round(v_position_value,2),
    'position_cost_krw',round(v_position_cost,2),
    'unrealized_pnl_krw',round(v_position_value-v_position_cost,2),
    'realized_pnl_krw',round(v_realized,2),
    'dividends_krw',round(v_dividends,2),
    'fees_krw',round(v_fees,2),
    'equity_krw',round(v_total,2),
    'initial_capital_krw',round(v_capital_base,2),
    'return_percent',round(v_return,4),
    'filled_orders',v_filled_orders,
    'stale_positions',v_stale_positions,
    'fx_rate_available',v_fx is not null
  );
end;
$function$;

create or replace function public.namul_investment_admin_dashboard_stats()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare v_result jsonb;
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select jsonb_build_object(
    'accounts', (select count(*) from public.namul_investment_accounts),
    'users', (select count(distinct user_id) from public.namul_investment_accounts),
    'orders_24h', (select count(*) from public.namul_investment_orders where created_at>=now()-interval '24 hours'),
    'filled_24h', (select count(*) from public.namul_investment_orders where status='filled' and updated_at>=now()-interval '24 hours'),
    'pending_orders', (select count(*) from public.namul_investment_orders where status='pending'),
    'cash_krw', (select coalesce(sum(cash_krw),0) from public.namul_investment_accounts),
    'cash_usd', (select coalesce(sum(cash_usd),0) from public.namul_investment_accounts),
    'real_quotes', (select count(*) from public.namul_investment_quotes where quote_kind='real' and status='live'),
    'simulated_quotes', (select count(*) from public.namul_investment_quotes where quote_kind='simulated' and status='live'),
    'competitions_active', (select count(*) from public.namul_investment_competitions where status='active')
  ) into v_result;
  return v_result;
end;
$function$;

create or replace function public.namul_investment_admin_anomalies()
returns table(
  severity text,
  user_id uuid,
  nickname text,
  rule_code text,
  detail text,
  detected_at timestamptz
)
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  return query
  with rapid as (
    select o.user_id,count(*)::integer as total
    from public.namul_investment_orders o
    where o.created_at>=now()-interval '60 seconds'
    group by o.user_id
    having count(*)>=10
  ),
  cancelled as (
    select o.user_id,count(*)::integer as total
    from public.namul_investment_orders o
    where o.status='cancelled' and o.updated_at>=now()-interval '1 hour'
    group by o.user_id
    having count(*)>=12
  ),
  historical as (
    select asset_key,avg(quantity) as average_quantity
    from public.namul_investment_orders
    where created_at>=now()-interval '30 days'
      and created_at<now()-interval '1 day'
      and status='filled'
    group by asset_key
  ),
  oversized as (
    select o.user_id,o.asset_key,o.quantity,h.average_quantity,o.created_at
    from public.namul_investment_orders o
    join historical h on h.asset_key=o.asset_key
    where o.created_at>=now()-interval '24 hours'
      and o.status in ('filled','pending')
      and h.average_quantity>0
      and o.quantity>=h.average_quantity*10
  )
  select 'high'::text,r.user_id,coalesce(p.nickname,'닉네임 없음'),
    'RAPID_ORDER_BURST'::text,
    '최근 60초 주문 '||r.total||'건',
    now()
  from rapid r left join public.profiles p on p.user_id=r.user_id
  union all
  select 'medium'::text,c.user_id,coalesce(p.nickname,'닉네임 없음'),
    'EXCESSIVE_CANCELLATIONS'::text,
    '최근 1시간 취소 '||c.total||'건',
    now()
  from cancelled c left join public.profiles p on p.user_id=c.user_id
  union all
  select 'medium'::text,o.user_id,coalesce(p.nickname,'닉네임 없음'),
    'UNUSUALLY_LARGE_ORDER'::text,
    o.asset_key||' 주문수량 '||o.quantity||' / 최근 평균 '||round(o.average_quantity,4),
    o.created_at
  from oversized o left join public.profiles p on p.user_id=o.user_id
  order by detected_at desc;
end;
$function$;

create or replace function public.namul_investment_admin_list_assets()
returns table(
  asset_key text,
  symbol text,
  name text,
  market text,
  currency text,
  is_simulated boolean,
  is_active boolean,
  last_price numeric,
  quote_status text,
  quote_source text
)
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  return query
  select a.asset_key,a.symbol,a.name,a.market,a.currency,a.is_simulated,a.is_active,
    q.price,q.status,q.source
  from public.namul_investment_assets a
  left join public.namul_investment_quotes q on q.asset_key=a.asset_key
  order by a.market,a.symbol;
end;
$function$;

create or replace function public.namul_investment_admin_list_accounts(p_query text default null)
returns table(
  account_id uuid,
  user_id uuid,
  nickname text,
  account_type text,
  competition_id uuid,
  cash_krw numeric,
  cash_usd numeric,
  total_value_krw numeric,
  return_percent numeric
)
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare v_query text := lower(btrim(coalesce(p_query,'')));
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  return query
  with fx as (
    select rate from public.namul_investment_fx_rates
    where currency_pair='USD_KRW' and status='live'
    order by received_at desc limit 1
  ),
  totals as (
    select a.id,a.user_id,coalesce(p.nickname,'닉네임 없음') as nick,
      a.account_type,a.competition_id,a.cash_krw,a.cash_usd,a.initial_capital_krw,
      a.cash_krw+(a.cash_usd*coalesce((select rate from fx),0))
        +coalesce(sum(pos.quantity*q.price_krw),0) as total_value
    from public.namul_investment_accounts a
    left join public.profiles p on p.user_id=a.user_id
    left join public.namul_investment_positions pos on pos.account_id=a.id
    left join public.namul_investment_quotes q on q.asset_key=pos.asset_key and q.status='live'
    group by a.id,a.user_id,p.nickname,a.account_type,a.competition_id,
      a.cash_krw,a.cash_usd,a.initial_capital_krw
  )
  select t.id,t.user_id,t.nick,t.account_type,t.competition_id,t.cash_krw,t.cash_usd,
    round(t.total_value,2),round(((t.total_value/t.initial_capital_krw)-1)*100,4)
  from totals t
  where v_query='' or lower(t.nick) like '%'||v_query||'%' or t.user_id::text like '%'||v_query||'%'
  order by t.total_value desc
  limit 200;
end;
$function$;

create or replace function public.namul_investment_admin_recent_orders(p_limit integer default 100)
returns table(
  order_id uuid,user_id uuid,nickname text,asset_key text,symbol text,
  side text,order_type text,quantity numeric,status text,fill_price numeric,created_at timestamptz
)
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  return query
  select o.id,o.user_id,coalesce(p.nickname,'닉네임 없음'),o.asset_key,a.symbol,
    o.side,o.order_type,o.quantity,o.status,o.fill_price,o.created_at
  from public.namul_investment_orders o
  left join public.profiles p on p.user_id=o.user_id
  left join public.namul_investment_assets a on a.asset_key=o.asset_key
  order by o.created_at desc
  limit greatest(1,least(coalesce(p_limit,100),500));
end;
$function$;

create or replace function public.namul_investment_admin_audit_log(p_limit integer default 100)
returns table(id bigint,actor_id uuid,action text,target_user_id uuid,account_id uuid,details jsonb,created_at timestamptz)
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  return query
  select a.id,a.actor_id,a.action,a.target_user_id,a.account_id,a.details,a.created_at
  from public.namul_investment_admin_audit a
  order by a.created_at desc
  limit greatest(1,least(coalesce(p_limit,100),500));
end;
$function$;

create or replace function public.namul_investment_admin_create_simulated_asset(
  p_asset_key text,
  p_symbol text,
  p_name text,
  p_initial_price numeric
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_key text := lower(btrim(coalesce(p_asset_key,'')));
  v_symbol text := upper(btrim(coalesce(p_symbol,'')));
  v_name text := btrim(coalesce(p_name,''));
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if v_key !~ '^[a-z0-9][a-z0-9_-]{1,39}$' then raise exception 'INVALID_ASSET_KEY'; end if;
  if v_symbol !~ '^[A-Z0-9._-]{1,12}$' then raise exception 'INVALID_SYMBOL'; end if;
  if char_length(v_name) not between 2 and 40 then raise exception 'INVALID_ASSET_NAME'; end if;
  if p_initial_price is null or p_initial_price<=0 or p_initial_price>1000000000000 then raise exception 'INVALID_PRICE'; end if;
  if exists(select 1 from public.namul_investment_assets where asset_key=v_key or symbol=v_symbol) then
    raise exception 'ASSET_ALREADY_EXISTS';
  end if;

  insert into public.namul_investment_assets(
    asset_key,symbol,name,market,exchange,currency,asset_type,is_simulated,
    provider_code,provider_symbol,is_active,metadata
  ) values (
    v_key,v_symbol,v_name,'NAMUL_SIM','NAMUL EXCHANGE','KRW','simulated',true,
    'NAMUL_SIM',null,true,jsonb_build_object('created_by',auth.uid())
  );

  insert into public.namul_investment_quotes(
    asset_key,price,price_krw,previous_close,change_percent,source,
    quote_kind,status,source_timestamp,received_at
  ) values (
    v_key,p_initial_price,p_initial_price,p_initial_price,0,'NAMUL SIMULATED MARKET',
    'simulated','live',now(),now()
  );

  insert into public.namul_investment_price_history(
    asset_key,price,price_krw,quote_kind,source,source_timestamp
  ) values (
    v_key,p_initial_price,p_initial_price,'simulated','NAMUL SIMULATED MARKET',now()
  );

  insert into public.namul_investment_admin_audit(actor_id,action,details)
  values(auth.uid(),'simulated_asset_create',jsonb_build_object(
    'asset_key',v_key,'symbol',v_symbol,'name',v_name,'initial_price',p_initial_price
  ));

  return jsonb_build_object('ok',true,'asset_key',v_key,'symbol',v_symbol);
end;
$function$;

create or replace function public.namul_investment_admin_set_asset_active(p_asset_key text,p_is_active boolean)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  update public.namul_investment_assets
    set is_active=p_is_active,updated_at=now()
    where asset_key=p_asset_key;
  if not found then raise exception 'ASSET_NOT_FOUND'; end if;
  insert into public.namul_investment_admin_audit(actor_id,action,details)
    values(auth.uid(),'asset_status',jsonb_build_object('asset_key',p_asset_key,'is_active',p_is_active));
end;
$function$;

create or replace function public.namul_investment_admin_set_simulated_price(p_asset_key text,p_price numeric)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare v_old_price numeric;
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_price is null or p_price<=0 or p_price>1000000000000 then raise exception 'INVALID_PRICE'; end if;
  if not exists(select 1 from public.namul_investment_assets where asset_key=p_asset_key and is_simulated=true) then
    raise exception 'SIMULATED_ASSET_REQUIRED';
  end if;

  select price into v_old_price from public.namul_investment_quotes
    where asset_key=p_asset_key for update;
  if not found then raise exception 'QUOTE_NOT_FOUND'; end if;

  update public.namul_investment_quotes
    set previous_close=price,price=p_price,price_krw=p_price,
      change_percent=round(((p_price/v_old_price)-1)*100,4),
      source='NAMUL ADMIN SIMULATION',quote_kind='simulated',status='live',
      source_timestamp=now(),received_at=now()
    where asset_key=p_asset_key;

  insert into public.namul_investment_admin_audit(actor_id,action,details)
    values(auth.uid(),'simulated_price_change',jsonb_build_object('asset_key',p_asset_key,'old_price',v_old_price,'new_price',p_price));

  return jsonb_build_object('ok',true,'old_price',v_old_price,'new_price',p_price);
end;
$function$;

create or replace function public.namul_investment_admin_end_competition(p_competition_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  update public.namul_investment_competitions
    set status='ended'
    where id=p_competition_id and status in ('scheduled','active');
  if not found then raise exception 'COMPETITION_NOT_FOUND_OR_ENDED'; end if;
  perform public.namul_investment_capture_hall_of_fame(p_competition_id);
  insert into public.namul_investment_admin_audit(actor_id,action,details)
    values(auth.uid(),'competition_end',jsonb_build_object('competition_id',p_competition_id));
end;
$function$;

create or replace function public.namul_investment_admin_pay_dividend(
  p_asset_key text,p_amount_per_share numeric,p_currency text default 'KRW'
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  r record;
  v_total numeric(28,8) := 0;
  v_event uuid;
  v_amount numeric(28,8);
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_amount_per_share is null or p_amount_per_share<=0 then raise exception 'INVALID_DIVIDEND'; end if;
  if p_currency not in ('KRW','USD') then raise exception 'INVALID_CURRENCY'; end if;
  if not exists(select 1 from public.namul_investment_assets where asset_key=p_asset_key and currency=p_currency) then
    raise exception 'ASSET_CURRENCY_MISMATCH';
  end if;

  insert into public.namul_investment_dividend_events(asset_key,amount_per_share,currency,created_by)
  values(p_asset_key,p_amount_per_share,p_currency,auth.uid()) returning id into v_event;

  for r in
    select p.account_id,p.quantity,a.user_id
    from public.namul_investment_positions p
    join public.namul_investment_accounts a on a.id=p.account_id
    where p.asset_key=p_asset_key and p.quantity>0
    for update of p,a
  loop
    v_amount := round(r.quantity*p_amount_per_share,8);
    if p_currency='KRW' then
      update public.namul_investment_accounts set cash_krw=cash_krw+v_amount,updated_at=now() where id=r.account_id;
    else
      update public.namul_investment_accounts set cash_usd=cash_usd+v_amount,updated_at=now() where id=r.account_id;
    end if;
    insert into public.namul_investment_ledger(user_id,account_id,asset_key,event_type,currency,quantity,price,gross_amount,cash_delta,memo,metadata)
    values(r.user_id,r.account_id,p_asset_key,'dividend',p_currency,r.quantity,p_amount_per_share,v_amount,v_amount,
      '배당금 지급',jsonb_build_object('dividend_event_id',v_event));
    v_total := v_total+v_amount;
  end loop;

  insert into public.namul_investment_admin_audit(actor_id,action,details)
  values(auth.uid(),'dividend_pay',jsonb_build_object('dividend_event_id',v_event,'asset_key',p_asset_key,'amount_per_share',p_amount_per_share,'total_paid',v_total));

  return jsonb_build_object('ok',true,'event_id',v_event,'total_paid',v_total,'currency',p_currency);
end;
$function$;

revoke all on function public.namul_investment_prevent_ledger_mutation() from public;
revoke all on function public.namul_investment_claim_market_refresh(text,integer) from public;
grant execute on function public.namul_investment_claim_market_refresh(text,integer) to authenticated;

revoke all on function public.namul_investment_get_or_create_account(uuid) from public;
revoke all on function public.namul_investment_tick_simulated_market() from public;
revoke all on function public.namul_investment_process_pending_orders(text) from public;
revoke all on function public.namul_investment_place_order(text,text,text,numeric,numeric,uuid,uuid) from public;
revoke all on function public.namul_investment_cancel_order(uuid) from public;
revoke all on function public.namul_investment_exchange_currency(text,numeric,uuid,uuid) from public;
revoke all on function public.namul_investment_join_competition(uuid) from public;
revoke all on function public.namul_investment_competition_leaderboard(uuid) from public;
revoke all on function public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid) from public;
revoke all on function public.namul_investment_admin_create_competition(text,text,timestamptz,timestamptz,numeric) from public;
revoke all on function public.namul_investment_admin_pay_dividend(text,numeric,text) from public;

grant execute on function public.namul_investment_get_or_create_account(uuid) to authenticated;
grant execute on function public.namul_investment_tick_simulated_market() to authenticated;
grant execute on function public.namul_investment_process_pending_orders(text) to authenticated;
grant execute on function public.namul_investment_place_order(text,text,text,numeric,numeric,uuid,uuid) to authenticated;
grant execute on function public.namul_investment_cancel_order(uuid) to authenticated;
grant execute on function public.namul_investment_exchange_currency(text,numeric,uuid,uuid) to authenticated;
grant execute on function public.namul_investment_join_competition(uuid) to authenticated;
grant execute on function public.namul_investment_competition_leaderboard(uuid) to authenticated;
grant execute on function public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid) to authenticated;
grant execute on function public.namul_investment_admin_create_competition(text,text,timestamptz,timestamptz,numeric) to authenticated;
grant execute on function public.namul_investment_admin_pay_dividend(text,numeric,text) to authenticated;

revoke all on function public.namul_investment_admin_list_accounts(text) from public;
revoke all on function public.namul_investment_admin_recent_orders(integer) from public;
revoke all on function public.namul_investment_admin_audit_log(integer) from public;
revoke all on function public.namul_investment_admin_create_simulated_asset(text,text,text,numeric) from public;
revoke all on function public.namul_investment_admin_set_asset_active(text,boolean) from public;
revoke all on function public.namul_investment_admin_set_simulated_price(text,numeric) from public;
revoke all on function public.namul_investment_admin_end_competition(uuid) from public;
grant execute on function public.namul_investment_admin_list_accounts(text) to authenticated;
grant execute on function public.namul_investment_admin_recent_orders(integer) to authenticated;
grant execute on function public.namul_investment_admin_audit_log(integer) to authenticated;
grant execute on function public.namul_investment_admin_create_simulated_asset(text,text,text,numeric) to authenticated;
grant execute on function public.namul_investment_admin_set_asset_active(text,boolean) to authenticated;
grant execute on function public.namul_investment_admin_set_simulated_price(text,numeric) to authenticated;
grant execute on function public.namul_investment_admin_end_competition(uuid) to authenticated;

revoke all on function public.namul_investment_capture_hall_of_fame(uuid) from public;
revoke all on function public.namul_investment_hall_of_fame(integer) from public;
grant execute on function public.namul_investment_hall_of_fame(integer) to authenticated;

revoke all on function public.namul_investment_account_performance(uuid) from public;
grant execute on function public.namul_investment_account_performance(uuid) to authenticated;
revoke all on function public.namul_investment_admin_dashboard_stats() from public;
revoke all on function public.namul_investment_admin_anomalies() from public;
grant execute on function public.namul_investment_admin_dashboard_stats() to authenticated;
grant execute on function public.namul_investment_admin_anomalies() to authenticated;

revoke all on function public.namul_investment_admin_list_assets() from public;
grant execute on function public.namul_investment_admin_list_assets() to authenticated;


-- ---------------------------------------------------------------------------
-- HARDENING PATCH (2027-01-02)
-- Idempotent admin operations and competition-close settlement.
-- This section is intentionally additive and does not touch Namul Coin tables.
-- ---------------------------------------------------------------------------

alter table public.namul_investment_dividend_events
  add column if not exists idempotency_key uuid;

create unique index if not exists namul_investment_dividend_idempotency_unique
  on public.namul_investment_dividend_events(idempotency_key)
  where idempotency_key is not null;

-- Release all reserved cash/shares when a competition ends, for every participant.
create or replace function public.namul_investment_settle_competition_pending(p_competition_id uuid)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  o public.namul_investment_orders%rowtype;
  v_count integer := 0;
begin
  if p_competition_id is null then return 0; end if;

  for o in
    select ord.*
    from public.namul_investment_orders ord
    join public.namul_investment_accounts acc on acc.id=ord.account_id
    where acc.account_type='competition'
      and acc.competition_id=p_competition_id
      and ord.status='pending'
    order by ord.created_at
    for update of ord skip locked
  loop
    if o.side='buy' then
      if o.currency='KRW' then
        update public.namul_investment_accounts
          set reserved_krw=greatest(0,reserved_krw-o.reserved_cash),updated_at=now()
          where id=o.account_id;
      else
        update public.namul_investment_accounts
          set reserved_usd=greatest(0,reserved_usd-o.reserved_cash),updated_at=now()
          where id=o.account_id;
      end if;
    else
      update public.namul_investment_positions
        set reserved_quantity=greatest(0,reserved_quantity-o.reserved_quantity),updated_at=now()
        where account_id=o.account_id and asset_key=o.asset_key;
    end if;

    update public.namul_investment_orders
      set status='cancelled',updated_at=now()
      where id=o.id and status='pending';
    if found then v_count:=v_count+1; end if;
  end loop;

  return v_count;
end;
$function$;

create or replace function public.namul_investment_on_competition_ended()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  perform public.namul_investment_settle_competition_pending(new.id);
  perform public.namul_investment_capture_hall_of_fame(new.id);
  return new;
end;
$function$;

drop trigger if exists namul_investment_competition_end_settlement
  on public.namul_investment_competitions;
create trigger namul_investment_competition_end_settlement
after update of status on public.namul_investment_competitions
for each row
when (new.status='ended' and old.status is distinct from new.status)
execute function public.namul_investment_on_competition_ended();

-- Idempotent administrator cash adjustment. The legacy 4-argument signature
-- remains available as a compatibility wrapper; new clients pass a UUID key.
create or replace function public.namul_investment_admin_adjust_cash(
  p_user_id uuid,
  p_amount_krw numeric,
  p_reason text,
  p_competition_id uuid,
  p_idempotency_key uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_account public.namul_investment_accounts%rowtype;
  v_balance numeric(24,2);
  v_prior public.namul_investment_ledger%rowtype;
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_user_id is null or p_amount_krw is null or p_amount_krw=0 or abs(p_amount_krw)>100000000 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if char_length(btrim(coalesce(p_reason,'')))<2 then raise exception 'INVALID_REASON'; end if;
  if p_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;

  perform pg_advisory_xact_lock(hashtext(p_user_id::text||':'||p_idempotency_key::text));
  select * into v_prior from public.namul_investment_ledger
    where user_id=p_user_id and idempotency_key=p_idempotency_key;
  if found then
    select * into v_account from public.namul_investment_accounts
      where id=v_prior.account_id;
    return jsonb_build_object('ok',true,'duplicate',true,'balance_krw',v_account.cash_krw,'ledger_id',v_prior.id);
  end if;

  select * into v_account from public.namul_investment_accounts
    where user_id=p_user_id
      and ((p_competition_id is null and account_type='personal')
        or (p_competition_id is not null and account_type='competition' and competition_id=p_competition_id))
    for update;
  if not found then raise exception 'ACCOUNT_NOT_FOUND'; end if;
  if v_account.cash_krw+p_amount_krw<v_account.reserved_krw then raise exception 'INSUFFICIENT_BALANCE'; end if;

  update public.namul_investment_accounts
    set cash_krw=cash_krw+p_amount_krw,updated_at=now()
    where id=v_account.id returning cash_krw into v_balance;

  insert into public.namul_investment_ledger(
    user_id,account_id,event_type,currency,cash_delta,memo,metadata,idempotency_key
  ) values (
    p_user_id,v_account.id,'admin_adjustment','KRW',p_amount_krw,left(btrim(p_reason),200),
    jsonb_build_object('actor_id',auth.uid()),p_idempotency_key
  );

  insert into public.namul_investment_admin_audit(actor_id,action,target_user_id,account_id,details)
  values(auth.uid(),'cash_adjustment',p_user_id,v_account.id,
    jsonb_build_object('amount_krw',p_amount_krw,'reason',p_reason,'idempotency_key',p_idempotency_key));

  return jsonb_build_object('ok',true,'duplicate',false,'balance_krw',v_balance);
end;
$function$;

-- Backward-compatible legacy signature; each direct legacy invocation is a
-- distinct intentional adjustment. Updated UI uses the 5-argument function.
create or replace function public.namul_investment_admin_adjust_cash(
  p_user_id uuid,p_amount_krw numeric,p_reason text,p_competition_id uuid default null
)
returns jsonb
language sql
security definer
set search_path = public, pg_temp
as $function$
  select public.namul_investment_admin_adjust_cash(
    p_user_id,p_amount_krw,p_reason,p_competition_id,gen_random_uuid()
  );
$function$;

-- Idempotent dividend event: a repeated request with the same key returns the
-- original event and does not credit any account a second time.
create or replace function public.namul_investment_admin_pay_dividend(
  p_asset_key text,p_amount_per_share numeric,p_currency text,p_idempotency_key uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  r record;
  v_total numeric(28,8) := 0;
  v_event uuid;
  v_amount numeric(28,8);
  v_existing public.namul_investment_dividend_events%rowtype;
begin
  if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_amount_per_share is null or p_amount_per_share<=0 then raise exception 'INVALID_DIVIDEND'; end if;
  if p_currency not in ('KRW','USD') then raise exception 'INVALID_CURRENCY'; end if;
  if p_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  if not exists(select 1 from public.namul_investment_assets where asset_key=p_asset_key and currency=p_currency) then
    raise exception 'ASSET_CURRENCY_MISMATCH';
  end if;

  perform pg_advisory_xact_lock(hashtext('dividend:'||p_idempotency_key::text));
  select * into v_existing from public.namul_investment_dividend_events
    where idempotency_key=p_idempotency_key;
  if found then
    select coalesce(sum((l.metadata->>'paid_amount')::numeric),0) into v_total
    from public.namul_investment_ledger l
    where l.metadata->>'dividend_event_id'=v_existing.id::text;
    return jsonb_build_object('ok',true,'duplicate',true,'event_id',v_existing.id,
      'total_paid',v_total,'currency',v_existing.currency);
  end if;

  insert into public.namul_investment_dividend_events(
    asset_key,amount_per_share,currency,created_by,idempotency_key
  ) values(p_asset_key,p_amount_per_share,p_currency,auth.uid(),p_idempotency_key)
  returning id into v_event;

  for r in
    select p.account_id,p.quantity,a.user_id
    from public.namul_investment_positions p
    join public.namul_investment_accounts a on a.id=p.account_id
    where p.asset_key=p_asset_key and p.quantity>0
    for update of p,a
  loop
    v_amount:=round(r.quantity*p_amount_per_share,8);
    if p_currency='KRW' then
      update public.namul_investment_accounts set cash_krw=cash_krw+v_amount,updated_at=now() where id=r.account_id;
    else
      update public.namul_investment_accounts set cash_usd=cash_usd+v_amount,updated_at=now() where id=r.account_id;
    end if;
    insert into public.namul_investment_ledger(
      user_id,account_id,asset_key,event_type,currency,quantity,price,gross_amount,
      cash_delta,memo,metadata
    ) values(
      r.user_id,r.account_id,p_asset_key,'dividend',p_currency,r.quantity,
      p_amount_per_share,v_amount,v_amount,'배당금 지급',
      jsonb_build_object('dividend_event_id',v_event,'paid_amount',v_amount)
    );
    v_total:=v_total+v_amount;
  end loop;

  insert into public.namul_investment_admin_audit(actor_id,action,details)
  values(auth.uid(),'dividend_pay',jsonb_build_object(
    'dividend_event_id',v_event,'asset_key',p_asset_key,
    'amount_per_share',p_amount_per_share,'total_paid',v_total,
    'idempotency_key',p_idempotency_key
  ));

  return jsonb_build_object('ok',true,'duplicate',false,'event_id',v_event,
    'total_paid',v_total,'currency',p_currency);
end;
$function$;

-- Backward-compatible legacy dividend signature.
create or replace function public.namul_investment_admin_pay_dividend(
  p_asset_key text,p_amount_per_share numeric,p_currency text default 'KRW'
)
returns jsonb
language sql
security definer
set search_path = public, pg_temp
as $function$
  select public.namul_investment_admin_pay_dividend(
    p_asset_key,p_amount_per_share,p_currency,gen_random_uuid()
  );
$function$;

revoke all on function public.namul_investment_settle_competition_pending(uuid) from public,anon,authenticated;
revoke all on function public.namul_investment_on_competition_ended() from public,anon,authenticated;
revoke all on function public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid) from public;
revoke all on function public.namul_investment_admin_pay_dividend(text,numeric,text,uuid) from public;
grant execute on function public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid) to authenticated;
grant execute on function public.namul_investment_admin_pay_dividend(text,numeric,text,uuid) to authenticated;


-- Reference/market catalog tables are read-only to browser roles as well.
revoke all on public.namul_investment_assets from anon, authenticated;
revoke all on public.namul_investment_quotes from anon, authenticated;
revoke all on public.namul_investment_price_history from anon, authenticated;
revoke all on public.namul_investment_fx_rates from anon, authenticated;
revoke all on public.namul_investment_competitions from anon, authenticated;
revoke all on public.namul_investment_dividend_events from anon, authenticated;
grant select on public.namul_investment_assets to anon, authenticated;
grant select on public.namul_investment_quotes to anon, authenticated;
grant select on public.namul_investment_price_history to authenticated;
grant select on public.namul_investment_fx_rates to anon, authenticated;
grant select on public.namul_investment_competitions to anon, authenticated;
grant select on public.namul_investment_dividend_events to authenticated;
