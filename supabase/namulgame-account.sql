-- Namulgame account profiles and cloud saves
-- Run this file once in Supabase SQL Editor for project uetjeezjqkvpherrpreb.

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists profiles_nickname_lower_unique
  on public.profiles (lower(nickname));

alter table public.profiles enable row level security;
grant select on public.profiles to authenticated;
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own" on public.profiles
  for select to authenticated using (auth.uid() = user_id);

create table if not exists public.game_saves (
  user_id uuid not null references auth.users(id) on delete cascade,
  save_key text not null,
  payload jsonb not null default 'null'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, save_key)
);

alter table public.game_saves enable row level security;
grant select, insert, update, delete on public.game_saves to authenticated;
drop policy if exists "game_saves_select_own" on public.game_saves;
create policy "game_saves_select_own" on public.game_saves
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists "game_saves_insert_own" on public.game_saves;
create policy "game_saves_insert_own" on public.game_saves
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "game_saves_update_own" on public.game_saves;
create policy "game_saves_update_own" on public.game_saves
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "game_saves_delete_own" on public.game_saves;
create policy "game_saves_delete_own" on public.game_saves
  for delete to authenticated using (auth.uid() = user_id);

create or replace function public.set_my_nickname(p_nickname text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_user uuid := auth.uid();
  v_nickname text := btrim(coalesce(p_nickname, ''));
begin
  if v_user is null then
    return jsonb_build_object('ok', false, 'code', 'AUTH_REQUIRED', 'message', '로그인이 필요합니다.');
  end if;
  if char_length(v_nickname) < 2 or char_length(v_nickname) > 12
     or v_nickname !~ '^[가-힣a-zA-Z0-9_]+$' then
    return jsonb_build_object('ok', false, 'code', 'INVALID_NICKNAME', 'message', '닉네임은 한글·영문·숫자·밑줄로 2~12자만 사용할 수 있습니다.');
  end if;

  insert into public.profiles(user_id, nickname, updated_at)
  values(v_user, v_nickname, now())
  on conflict(user_id) do update
    set nickname = excluded.nickname, updated_at = now();

  return jsonb_build_object('ok', true, 'nickname', v_nickname);
exception
  when unique_violation then
    return jsonb_build_object('ok', false, 'code', 'NICKNAME_TAKEN', 'message', '이미 사용 중인 닉네임입니다.');
end;
$function$;

revoke all on function public.set_my_nickname(text) from public;
grant execute on function public.set_my_nickname(text) to authenticated;
