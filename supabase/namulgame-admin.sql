-- Namulgame admin console, moderation and reserved nickname protection
create table if not exists public.namul_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.namul_admins enable row level security;
revoke all on public.namul_admins from anon, authenticated;

create table if not exists public.namul_nickname_blocklist (
  term text primary key,
  reason text not null default '사용할 수 없는 닉네임',
  created_at timestamptz not null default now()
);
alter table public.namul_nickname_blocklist enable row level security;
revoke all on public.namul_nickname_blocklist from anon, authenticated;
insert into public.namul_nickname_blocklist(term,reason) values
('admin','운영진 사칭 방지'),('administrator','운영진 사칭 방지'),
('어드민','운영진 사칭 방지'),('관리자','운영진 사칭 방지'),('개발자','운영진 사칭 방지'),
('운영자','운영진 사칭 방지'),('운영진','운영진 사칭 방지'),
('null','시스템 예약어'),('undefined','시스템 예약어'),('none','시스템 예약어'),
('anonymous','시스템 예약어'),('익명','시스템 예약어'),('게스트','시스템 예약어'),
('시발','욕설'),('씨발','욕설'),('ㅅㅂ','욕설'),('병신','욕설'),('븅신','욕설'),
('개새끼','욕설'),('새끼','욕설'),('좆','욕설'),('지랄','욕설'),('꺼져','욕설'),
('fuck','욕설'),('shit','욕설'),('bitch','욕설')
on conflict(term) do nothing;

create table if not exists public.namul_user_moderation (
  user_id uuid primary key references auth.users(id) on delete cascade,
  banned boolean not null default false,
  reason text,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);
alter table public.namul_user_moderation enable row level security;
revoke all on public.namul_user_moderation from anon, authenticated;

create or replace function public.namul_is_admin()
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.namul_admins where user_id=auth.uid());
$$;
revoke all on function public.namul_is_admin() from public;
grant execute on function public.namul_is_admin() to authenticated;

create or replace function public.set_my_nickname(p_nickname text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_user uuid:=auth.uid(); v_nickname text:=btrim(coalesce(p_nickname,'')); v_term text;
begin
 if v_user is null then return jsonb_build_object('ok',false,'code','AUTH_REQUIRED','message','로그인이 필요합니다.'); end if;
 if exists(select 1 from public.namul_user_moderation where user_id=v_user and banned=true) then
  return jsonb_build_object('ok',false,'code','USER_BANNED','message','이 계정은 이용이 제한되어 있습니다.');
 end if;
 if char_length(v_nickname)<2 or char_length(v_nickname)>12 or v_nickname !~ '^[가-힣a-zA-Z0-9_]+$' then
  return jsonb_build_object('ok',false,'code','INVALID_NICKNAME','message','닉네임은 한글·영문·숫자·밑줄로 2~12자만 사용할 수 있습니다.');
 end if;
 select term into v_term from public.namul_nickname_blocklist
 where position(lower(term) in lower(v_nickname))>0 limit 1;
 if v_term is not null then
  return jsonb_build_object('ok',false,'code','BLOCKED_NICKNAME','message','운영정책상 사용할 수 없는 닉네임입니다.');
 end if;
 insert into public.profiles(user_id,nickname,updated_at) values(v_user,v_nickname,now())
 on conflict(user_id) do update set nickname=excluded.nickname,updated_at=now();
 return jsonb_build_object('ok',true,'nickname',v_nickname);
exception when unique_violation then
 return jsonb_build_object('ok',false,'code','NICKNAME_TAKEN','message','이미 사용 중인 닉네임입니다.');
end; $$;
revoke all on function public.set_my_nickname(text) from public;
grant execute on function public.set_my_nickname(text) to authenticated;

create or replace function public.namul_is_user_banned()
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.namul_user_moderation where user_id=auth.uid() and banned=true);
$$;
revoke all on function public.namul_is_user_banned() from public;
grant execute on function public.namul_is_user_banned() to authenticated;

create or replace function public.namul_admin_users()
returns table(user_id uuid,nickname text,created_at timestamptz,banned boolean,ban_reason text)
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 return query select p.user_id,p.nickname,p.updated_at,
 coalesce(m.banned,false),m.reason
 from public.profiles p left join public.namul_user_moderation m on m.user_id=p.user_id
 order by p.updated_at desc limit 200;
end; $$;
revoke all on function public.namul_admin_users() from public;
grant execute on function public.namul_admin_users() to authenticated;

create or replace function public.namul_admin_set_ban(p_user_id uuid,p_banned boolean,p_reason text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 if p_user_id=auth.uid() then raise exception 'CANNOT_MODERATE_SELF'; end if;
 insert into public.namul_user_moderation(user_id,banned,reason,updated_at,updated_by)
 values(p_user_id,p_banned,nullif(left(btrim(coalesce(p_reason,'')),200),''),now(),auth.uid())
 on conflict(user_id) do update set banned=excluded.banned,reason=excluded.reason,updated_at=now(),updated_by=auth.uid();
end; $$;
revoke all on function public.namul_admin_set_ban(uuid,boolean,text) from public;
grant execute on function public.namul_admin_set_ban(uuid,boolean,text) to authenticated;

create or replace function public.namul_admin_publish_notice(p_title text,p_body text,p_category text default '공지')
returns bigint language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id bigint;
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 if length(btrim(coalesce(p_title,''))) not between 2 and 80 or length(btrim(coalesce(p_body,''))) not between 2 and 2000 then
  raise exception 'INVALID_NOTICE';
 end if;
 if p_category not in ('공지','업데이트','이벤트') then raise exception 'INVALID_CATEGORY'; end if;
 insert into public.announcements(title,body,category,published)
 values(btrim(p_title),btrim(p_body),p_category,true) returning id into v_id;
 return v_id;
end; $$;
revoke all on function public.namul_admin_publish_notice(text,text,text) from public;
grant execute on function public.namul_admin_publish_notice(text,text,text) to authenticated;

-- 최초 운영자 등록: 아래 이메일을 실제 로그인 계정 이메일로 바꾸고 실행하세요.
-- insert into public.namul_admins(user_id)
-- select id from auth.users where lower(email)=lower('YOUR_LOGIN_EMAIL')
-- on conflict do nothing;


-- Admin economy controls and dashboard
create or replace function public.namul_admin_adjust_coins(
 p_user_id uuid,
 p_amount bigint,
 p_reason text default '관리자 지급'
)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare
 v_balance bigint;
 v_reason text := left(btrim(coalesce(p_reason,'관리자 조정')),120);
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 if p_user_id is null or p_amount is null or p_amount=0 or abs(p_amount)>1000000000 then
  raise exception 'INVALID_COIN_AMOUNT';
 end if;
 if char_length(v_reason)<2 then raise exception 'INVALID_REASON'; end if;
 select namul_coins into v_balance from public.profiles where user_id=p_user_id for update;
 if not found then raise exception 'USER_NOT_FOUND'; end if;
 if v_balance+p_amount<0 then raise exception 'INSUFFICIENT_BALANCE'; end if;
 update public.profiles set namul_coins=namul_coins+p_amount,updated_at=now()
 where user_id=p_user_id returning namul_coins into v_balance;
 insert into public.namul_coin_ledger(user_id,amount,reason,reference_id)
 values(p_user_id,p_amount,'admin_adjustment',v_reason);
 return jsonb_build_object('ok',true,'balance',v_balance,'amount',p_amount);
end; $$;
revoke all on function public.namul_admin_adjust_coins(uuid,bigint,text) from public;
grant execute on function public.namul_admin_adjust_coins(uuid,bigint,text) to authenticated;

create or replace function public.namul_admin_dashboard_stats()
returns table(total_users bigint,banned_users bigint,total_coins numeric,notices bigint)
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 return query
 select (select count(*) from public.profiles),
        (select count(*) from public.namul_user_moderation where banned=true),
        (select coalesce(sum(namul_coins),0) from public.profiles),
        (select count(*) from public.announcements where published=true);
end; $$;
revoke all on function public.namul_admin_dashboard_stats() from public;
grant execute on function public.namul_admin_dashboard_stats() to authenticated;

create or replace function public.namul_admin_recent_coin_history()
returns table(id bigint,user_id uuid,nickname text,amount bigint,reason text,reference_id text,created_at timestamptz)
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 return query
 select l.id,l.user_id,p.nickname,l.amount,l.reason,l.reference_id,l.created_at
 from public.namul_coin_ledger l
 left join public.profiles p on p.user_id=l.user_id
 order by l.created_at desc limit 100;
end; $$;
revoke all on function public.namul_admin_recent_coin_history() from public;
grant execute on function public.namul_admin_recent_coin_history() to authenticated;

-- Extended admin operations: searchable members, notice management, admin roles and audit log
create table if not exists public.namul_admin_audit (
 id bigint generated always as identity primary key,
 actor_id uuid references auth.users(id) on delete set null,
 action text not null,
 target_user_id uuid references auth.users(id) on delete set null,
 details jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
alter table public.namul_admin_audit enable row level security;
revoke all on public.namul_admin_audit from anon,authenticated;

create or replace function public.namul_admin_search_users(p_query text default null)
returns table(user_id uuid,nickname text,coins bigint,banned boolean,ban_reason text,is_admin boolean)
language plpgsql security definer set search_path=public,pg_temp as $$
declare q text:=lower(btrim(coalesce(p_query,'')));
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 return query
 select p.user_id,p.nickname,p.namul_coins,coalesce(m.banned,false),m.reason,
 exists(select 1 from public.namul_admins a where a.user_id=p.user_id)
 from public.profiles p
 left join public.namul_user_moderation m on m.user_id=p.user_id
 where q='' or lower(coalesce(p.nickname,'')) like '%'||q||'%' or p.user_id::text like '%'||q||'%'
 order by p.updated_at desc limit 200;
end; $$;
revoke all on function public.namul_admin_search_users(text) from public;
grant execute on function public.namul_admin_search_users(text) to authenticated;

create or replace function public.namul_admin_manage_role(p_user_id uuid,p_make_admin boolean)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare n integer;
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 if p_user_id is null then raise exception 'USER_NOT_FOUND'; end if;
 if p_user_id=auth.uid() and not p_make_admin then raise exception 'CANNOT_REMOVE_SELF'; end if;
 if not exists(select 1 from public.profiles where user_id=p_user_id) then raise exception 'USER_NOT_FOUND'; end if;
 if p_make_admin then
  insert into public.namul_admins(user_id) values(p_user_id) on conflict do nothing;
 else
  select count(*) into n from public.namul_admins;
  if n<=1 then raise exception 'CANNOT_REMOVE_LAST_ADMIN'; end if;
  delete from public.namul_admins where user_id=p_user_id;
 end if;
 insert into public.namul_admin_audit(actor_id,action,target_user_id,details)
 values(auth.uid(),case when p_make_admin then 'admin_grant' else 'admin_revoke' end,p_user_id,'{}'::jsonb);
end; $$;
revoke all on function public.namul_admin_manage_role(uuid,boolean) from public;
grant execute on function public.namul_admin_manage_role(uuid,boolean) to authenticated;

create or replace function public.namul_admin_list_notices()
returns table(id bigint,title text,category text,published boolean,created_at timestamptz)
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 return query select a.id,a.title,a.category,a.published,a.created_at
 from public.announcements a order by a.created_at desc limit 100;
end; $$;
revoke all on function public.namul_admin_list_notices() from public;
grant execute on function public.namul_admin_list_notices() to authenticated;

create or replace function public.namul_admin_delete_notice(p_notice_id bigint)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare t text;
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 delete from public.announcements where id=p_notice_id returning title into t;
 if not found then raise exception 'NOTICE_NOT_FOUND'; end if;
 insert into public.namul_admin_audit(actor_id,action,details)
 values(auth.uid(),'notice_delete',jsonb_build_object('notice_id',p_notice_id,'title',t));
end; $$;
revoke all on function public.namul_admin_delete_notice(bigint) from public;
grant execute on function public.namul_admin_delete_notice(bigint) to authenticated;

create or replace function public.namul_admin_audit_log()
returns table(id bigint,action text,target_user_id uuid,details jsonb,created_at timestamptz)
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.namul_is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 return query select a.id,a.action,a.target_user_id,a.details,a.created_at
 from public.namul_admin_audit a order by a.created_at desc limit 100;
end; $$;
revoke all on function public.namul_admin_audit_log() from public;
grant execute on function public.namul_admin_audit_log() to authenticated;
