-- NAMUL INVESTMENT LAB
-- Fix admin cash adjustment RPC signature mismatch.
-- Frontend sends p_idempotency_key; previous SQL function accepted only 4 args.
-- Safe to run more than once.

begin;

-- Remove the old overload so PostgREST has one unambiguous RPC signature.
drop function if exists public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid);

create or replace function public.namul_investment_admin_adjust_cash(
  p_user_id uuid,
  p_amount_krw numeric,
  p_reason text,
  p_competition_id uuid default null,
  p_idempotency_key uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_account public.namul_investment_accounts%rowtype;
  v_balance numeric(24,2);
  v_existing public.namul_investment_ledger%rowtype;
begin
  if not public.namul_is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  if p_user_id is null
     or p_amount_krw is null
     or p_amount_krw = 0
     or abs(p_amount_krw) > 100000000 then
    raise exception 'INVALID_AMOUNT';
  end if;

  if char_length(btrim(coalesce(p_reason,''))) < 2 then
    raise exception 'INVALID_REASON';
  end if;

  if p_idempotency_key is null then
    raise exception 'IDEMPOTENCY_KEY_REQUIRED';
  end if;

  -- Lock the target account first. This serializes concurrent retries
  -- for the same account and prevents duplicate balance adjustments.
  select *
    into v_account
  from public.namul_investment_accounts
  where user_id = p_user_id
    and (
      (p_competition_id is null and account_type = 'personal')
      or
      (p_competition_id is not null
        and account_type = 'competition'
        and competition_id = p_competition_id)
    )
  for update;

  if not found then
    raise exception 'ACCOUNT_NOT_FOUND';
  end if;

  -- If this request key was already processed, do not apply it again.
  select *
    into v_existing
  from public.namul_investment_ledger
  where user_id = p_user_id
    and idempotency_key = p_idempotency_key
  limit 1;

  if found then
    if v_existing.event_type <> 'admin_adjustment'
       or v_existing.account_id <> v_account.id then
      raise exception 'IDEMPOTENCY_KEY_CONFLICT';
    end if;

    return jsonb_build_object(
      'ok', true,
      'duplicate', true,
      'balance_krw', v_account.cash_krw
    );
  end if;

  if v_account.cash_krw + p_amount_krw < v_account.reserved_krw then
    raise exception 'INSUFFICIENT_BALANCE';
  end if;

  update public.namul_investment_accounts
  set cash_krw = cash_krw + p_amount_krw,
      updated_at = now()
  where id = v_account.id
  returning cash_krw into v_balance;

  insert into public.namul_investment_ledger(
    user_id,
    account_id,
    event_type,
    idempotency_key,
    currency,
    cash_delta,
    memo,
    metadata
  )
  values (
    p_user_id,
    v_account.id,
    'admin_adjustment',
    p_idempotency_key,
    'KRW',
    p_amount_krw,
    left(btrim(p_reason), 200),
    jsonb_build_object('actor_id', auth.uid())
  );

  insert into public.namul_investment_admin_audit(
    actor_id,
    action,
    target_user_id,
    account_id,
    details
  )
  values (
    auth.uid(),
    'cash_adjustment',
    p_user_id,
    v_account.id,
    jsonb_build_object(
      'amount_krw', p_amount_krw,
      'reason', left(btrim(p_reason), 200),
      'idempotency_key', p_idempotency_key
    )
  );

  return jsonb_build_object(
    'ok', true,
    'duplicate', false,
    'balance_krw', v_balance
  );
end;
$function$;

revoke all on function public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid) from public;
grant execute on function public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid) to authenticated;

commit;

-- Verification: should return exactly one row with the 5-argument signature.
select
  to_regprocedure('public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid)')
    is not null as five_argument_rpc_exists,
  to_regprocedure('public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid)')
    is null as old_four_argument_rpc_removed,
  has_function_privilege(
    'authenticated',
    'public.namul_investment_admin_adjust_cash(uuid,numeric,text,uuid,uuid)',
    'execute'
  ) as authenticated_can_execute;
