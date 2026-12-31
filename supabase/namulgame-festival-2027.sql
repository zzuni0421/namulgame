
-- NAMUL FESTIVAL 2027: event points reset with the event season.
create table if not exists public.namul_events(
 event_id text primary key, title text not null, starts_at timestamptz not null,
 ends_at timestamptz not null, active boolean not null default false,
 created_at timestamptz not null default now(), check(ends_at>starts_at)
);
create table if not exists public.namul_event_missions(
 mission_id text primary key,event_id text not null references public.namul_events(event_id) on delete cascade,
 title text not null,description text not null,target integer not null check(target>0),
 points integer not null check(points>=0),coins bigint not null check(coins>=0),
 mission_type text not null check(mission_type in ('login','game_play','distinct_games','play_count')),
 enabled boolean not null default true
);
create table if not exists public.namul_event_progress(
 event_id text not null references public.namul_events(event_id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 mission_id text not null references public.namul_event_missions(mission_id) on delete cascade,
 progress integer not null default 0, claimed boolean not null default false,
 updated_at timestamptz not null default now(),primary key(event_id,user_id,mission_id)
);
create table if not exists public.namul_event_points(
 event_id text not null references public.namul_events(event_id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 points bigint not null default 0 check(points>=0),updated_at timestamptz not null default now(),
 primary key(event_id,user_id)
);
create table if not exists public.namul_event_rewards(
 id bigint generated always as identity primary key,event_id text not null references public.namul_events(event_id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,reward_key text not null,
 claimed_at timestamptz not null default now(),unique(event_id,user_id,reward_key)
);
create table if not exists public.namul_event_items(
 event_id text not null references public.namul_events(event_id) on delete cascade,
 item_id text not null references public.avatar_items(item_id) on delete cascade,
 points_cost integer not null check(points_cost>0),primary key(event_id,item_id)
);
do $$ begin
 if not exists(select 1 from public.namul_events where event_id='newyear2027') then
 insert into public.namul_events(event_id,title,starts_at,ends_at,active)
 values('newyear2027','NAMUL FESTIVAL 2027','2027-01-01 00:00:00+09','2027-01-15 00:00:00+09',true);
 end if;
end $$;
insert into public.namul_event_missions(mission_id,event_id,title,description,target,points,coins,mission_type) values
('welcome','newyear2027','축제 첫 방문','이벤트 페이지에 처음 방문하기',1,100,100,'login'),
('play_once','newyear2027','게임 입문','게임 한 판 플레이하기',1,50,30,'game_play'),
('three_games','newyear2027','게임 탐험가','서로 다른 게임 3종 플레이하기',3,150,100,'distinct_games'),
('five_plays','newyear2027','나물 수집가','게임 5회 플레이하기',5,200,150,'play_count'),
('five_days','newyear2027','꾸준한 축제','서로 다른 날짜에 5일 접속하기',5,300,200,'login'),
('ten_days','newyear2027','축제 마스터','서로 다른 날짜에 10일 접속하기',10,500,400,'login')
on conflict(mission_id) do nothing;
insert into public.avatar_items(item_id,item_name,category,price,asset_key,rarity,enabled) values
('festival_crown_2027','2027 새해 황금 왕관','accessory',0,'crown_golden','legendary',false),
('festival_wings_2027','2027 눈꽃 날개','accessory',0,'wings_sky','epic',false),
('festival_outfit_2027','2027 신년 축제 의상','outfit',0,'outfit_sky','epic',false),
('festival_wand_2027','2027 소원 지팡이','accessory',0,'wand_star','legendary',false)
on conflict(item_id) do nothing;
insert into public.namul_event_items(event_id,item_id,points_cost) values
('newyear2027','festival_crown_2027',1500),('newyear2027','festival_wings_2027',2500),
('newyear2027','festival_outfit_2027',1000),('newyear2027','festival_wand_2027',3500)
on conflict do nothing;
alter table public.namul_events enable row level security;
alter table public.namul_event_missions enable row level security;
alter table public.namul_event_progress enable row level security;
alter table public.namul_event_points enable row level security;
alter table public.namul_event_rewards enable row level security;
alter table public.namul_event_items enable row level security;
revoke all on public.namul_events,public.namul_event_missions,public.namul_event_progress,public.namul_event_points,public.namul_event_rewards,public.namul_event_items from anon,authenticated;
create or replace function public.namul_event_status(p_event_id text default 'newyear2027')
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare e public.namul_events; pts bigint; missions jsonb; items jsonb;
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 select * into e from public.namul_events where event_id=p_event_id;
 if not found then raise exception 'EVENT_NOT_FOUND'; end if;
 select coalesce(points,0) into pts from public.namul_event_points where event_id=p_event_id and user_id=auth.uid();
 select coalesce(jsonb_agg(jsonb_build_object('mission_id',m.mission_id,'title',m.title,'description',m.description,'target',m.target,'points',m.points,'coins',m.coins,'progress',coalesce(p.progress,0),'claimed',coalesce(p.claimed,false))),'[]'::jsonb)
 into missions from public.namul_event_missions m left join public.namul_event_progress p on p.event_id=m.event_id and p.mission_id=m.mission_id and p.user_id=auth.uid()
 where m.event_id=p_event_id and m.enabled;
 select coalesce(jsonb_agg(jsonb_build_object('item_id',i.item_id,'item_name',a.item_name,'points_cost',i.points_cost,'rarity',a.rarity,'owned',exists(select 1 from public.user_avatar_items u where u.user_id=auth.uid() and u.item_id=i.item_id))),'[]'::jsonb)
 into items from public.namul_event_items i join public.avatar_items a on a.item_id=i.item_id where i.event_id=p_event_id;
 return jsonb_build_object('event_id',e.event_id,'title',e.title,'starts_at',e.starts_at,'ends_at',e.ends_at,'active',e.active and now() between e.starts_at and e.ends_at,'points',coalesce(pts,0),'missions',missions,'items',items);
end; $$;
create or replace function public.namul_event_claim_mission(p_mission_id text,p_event_id text default 'newyear2027')
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare m public.namul_event_missions; p public.namul_event_progress; bal bigint;
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if not exists(select 1 from public.namul_events where event_id=p_event_id and active and now() between starts_at and ends_at) then raise exception 'EVENT_CLOSED'; end if;
 select * into m from public.namul_event_missions where event_id=p_event_id and mission_id=p_mission_id and enabled;
 if not found then raise exception 'MISSION_NOT_FOUND'; end if;
 insert into public.namul_event_progress(event_id,user_id,mission_id,progress) values(p_event_id,auth.uid(),p_mission_id,0) on conflict do nothing;
 select * into p from public.namul_event_progress where event_id=p_event_id and user_id=auth.uid() and mission_id=p_mission_id for update;
 if p.claimed then raise exception 'ALREADY_CLAIMED'; end if;
 if p.progress<m.target then raise exception 'MISSION_NOT_COMPLETE'; end if;
 update public.namul_event_progress set claimed=true,updated_at=now() where event_id=p_event_id and user_id=auth.uid() and mission_id=p_mission_id;
 insert into public.namul_event_points(event_id,user_id,points) values(p_event_id,auth.uid(),m.points)
 on conflict(event_id,user_id) do update set points=namul_event_points.points+excluded.points,updated_at=now();
 update public.profiles set namul_coins=namul_coins+m.coins,updated_at=now() where user_id=auth.uid() returning namul_coins into bal;
 insert into public.namul_coin_ledger(user_id,amount,reason,reference_id) values(auth.uid(),m.coins,'festival_reward',p_event_id||':'||p_mission_id);
 insert into public.namul_event_rewards(event_id,user_id,reward_key) values(p_event_id,auth.uid(),'mission:'||p_mission_id);
 return jsonb_build_object('ok',true,'points',m.points,'coins',m.coins,'balance',bal);
end; $$;
create or replace function public.namul_event_leaderboard(p_event_id text default 'newyear2027')
returns table(rank bigint,nickname text,points bigint)
language sql security definer set search_path=public,pg_temp as $$
 select row_number() over(order by ep.points desc,ep.updated_at asc),p.nickname,ep.points
 from public.namul_event_points ep join public.profiles p on p.user_id=ep.user_id
 where ep.event_id=p_event_id and exists(select 1 from public.namul_events e where e.event_id=p_event_id and now() between e.starts_at and e.ends_at)
 order by ep.points desc,ep.updated_at asc limit 10;
$$;
create or replace function public.namul_event_redeem_item(p_item_id text,p_event_id text default 'newyear2027')
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare cost integer; pts bigint;
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if not exists(select 1 from public.namul_events where event_id=p_event_id and active and now() between starts_at and ends_at) then raise exception 'EVENT_CLOSED'; end if;
 select points_cost into cost from public.namul_event_items where event_id=p_event_id and item_id=p_item_id;
 if not found then raise exception 'ITEM_NOT_FOUND'; end if;
 if exists(select 1 from public.user_avatar_items where user_id=auth.uid() and item_id=p_item_id) then raise exception 'ALREADY_OWNED'; end if;
 select points into pts from public.namul_event_points where event_id=p_event_id and user_id=auth.uid() for update;
 if coalesce(pts,0)<cost then raise exception 'NOT_ENOUGH_POINTS'; end if;
 update public.namul_event_points set points=points-cost,updated_at=now() where event_id=p_event_id and user_id=auth.uid();
 insert into public.user_avatar_items(user_id,item_id) values(auth.uid(),p_item_id);
 insert into public.namul_event_rewards(event_id,user_id,reward_key) values(p_event_id,auth.uid(),'item:'||p_item_id);
 return jsonb_build_object('ok',true,'remaining_points',pts-cost);
end; $$;
revoke all on function public.namul_event_status(text),public.namul_event_claim_mission(text,text),public.namul_event_leaderboard(text),public.namul_event_redeem_item(text,text) from public;
grant execute on function public.namul_event_status(text),public.namul_event_claim_mission(text,text),public.namul_event_leaderboard(text),public.namul_event_redeem_item(text,text) to authenticated;

create table if not exists public.namul_event_activity(
 event_id text not null references public.namul_events(event_id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 activity_key text not null,activity_date date not null default (now() at time zone 'Asia/Seoul')::date,
 created_at timestamptz not null default now(),primary key(event_id,user_id,activity_key,activity_date)
);
alter table public.namul_event_activity enable row level security;
revoke all on public.namul_event_activity from anon,authenticated;
create or replace function public.namul_event_record_activity(p_game_key text default null,p_event_id text default 'newyear2027')
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare m record; v_date date:=(now() at time zone 'Asia/Seoul')::date; v_count integer; v_games integer;
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if p_game_key is not null and p_game_key not in ('jumpgame','namulcatch','grownamul','stock','interview') then raise exception 'INVALID_GAME'; end if;
 if not exists(select 1 from public.namul_events where event_id=p_event_id and active and now() between starts_at and ends_at) then return jsonb_build_object('active',false); end if;
 insert into public.namul_event_activity(event_id,user_id,activity_key,activity_date)
 values(p_event_id,auth.uid(),'login',v_date) on conflict do nothing;
 if p_game_key is not null then
  insert into public.namul_event_activity(event_id,user_id,activity_key,activity_date)
  values(p_event_id,auth.uid(),'game:'||p_game_key,v_date) on conflict do nothing;
 end if;
 for m in select * from public.namul_event_missions where event_id=p_event_id and enabled loop
  if m.mission_type='login' then
   select count(distinct activity_date) into v_count from public.namul_event_activity where event_id=p_event_id and user_id=auth.uid() and activity_key='login';
   update public.namul_event_progress set progress=least(m.target,v_count),updated_at=now() where event_id=p_event_id and user_id=auth.uid() and mission_id=m.mission_id;
   if not found then insert into public.namul_event_progress(event_id,user_id,mission_id,progress) values(p_event_id,auth.uid(),m.mission_id,least(m.target,v_count)) on conflict do nothing; end if;
  elsif m.mission_type='game_play' then
   select count(*) into v_count from public.namul_event_activity where event_id=p_event_id and user_id=auth.uid() and activity_key like 'game:%';
   insert into public.namul_event_progress(event_id,user_id,mission_id,progress) values(p_event_id,auth.uid(),m.mission_id,least(m.target,v_count)) on conflict(event_id,user_id,mission_id) do update set progress=greatest(namul_event_progress.progress,excluded.progress),updated_at=now();
  elsif m.mission_type='play_count' then
   select count(*) into v_count from public.namul_event_activity where event_id=p_event_id and user_id=auth.uid() and activity_key like 'game:%';
   insert into public.namul_event_progress(event_id,user_id,mission_id,progress) values(p_event_id,auth.uid(),m.mission_id,least(m.target,v_count)) on conflict(event_id,user_id,mission_id) do update set progress=greatest(namul_event_progress.progress,excluded.progress),updated_at=now();
  elsif m.mission_type='distinct_games' then
   select count(distinct activity_key) into v_games from public.namul_event_activity where event_id=p_event_id and user_id=auth.uid() and activity_key like 'game:%';
   insert into public.namul_event_progress(event_id,user_id,mission_id,progress) values(p_event_id,auth.uid(),m.mission_id,least(m.target,v_games)) on conflict(event_id,user_id,mission_id) do update set progress=greatest(namul_event_progress.progress,excluded.progress),updated_at=now();
  end if;
 end loop;
 return jsonb_build_object('active',true);
end; $$;
revoke all on function public.namul_event_record_activity(text,text) from public;
grant execute on function public.namul_event_record_activity(text,text) to authenticated;
