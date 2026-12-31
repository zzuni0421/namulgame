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
