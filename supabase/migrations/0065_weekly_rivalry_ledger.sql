-- A status-only weekly rivalry. It uses public rank data and grants no
-- resources or score changes; the resolution is a public event for the Times.
create table if not exists weekly_rivalries (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  rivalry_key text not null default 'spotlight',
  challenger_id uuid not null references players(id),
  opponent_id uuid not null references players(id),
  objective text not null,
  challenger_rank_start integer,
  opponent_rank_start integer,
  challenger_rank_final integer,
  opponent_rank_final integer,
  winner_id uuid references players(id),
  status text not null default 'open' check (status in ('open','resolved','draw')),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  unique(week, rivalry_key),
  check (challenger_id <> opponent_id)
);
alter table weekly_rivalries enable row level security;
grant select on weekly_rivalries to anon, authenticated;
drop policy if exists "public weekly rivalries" on weekly_rivalries;
create policy "public weekly rivalries" on weekly_rivalries for select using (true);

create or replace function create_weekly_rivalry(p_week integer) returns uuid
language plpgsql security definer set search_path = public as $$
declare contender_count integer; pair_start integer; challenger uuid; opponent uuid; challenger_rank integer; opponent_rank integer; rivalry_id uuid;
begin
  select count(*) into contender_count from players where not npc_mode and not coalesce(is_bankrupt,false);
  if contender_count < 2 then return null; end if;
  pair_start := ((greatest(p_week, 1) - 1) * 2 % (contender_count - 1)) + 1;
  with base as (
    select p.id,p.created_at,(select s.rank from index_snapshots s where s.player_id=p.id order by s.day desc limit 1) as snapshot_rank
    from players p where not p.npc_mode and not coalesce(p.is_bankrupt,false)
  ), ranked as (
    select id,coalesce(snapshot_rank,row_number() over(order by created_at))::integer as rank,
      row_number() over(order by snapshot_rank nulls last,created_at)::integer as position from base
  )
  select id, rank into challenger, challenger_rank from ranked where position=pair_start;
  with base as (
    select p.id,p.created_at,(select s.rank from index_snapshots s where s.player_id=p.id order by s.day desc limit 1) as snapshot_rank
    from players p where not p.npc_mode and not coalesce(p.is_bankrupt,false)
  ), ranked as (
    select id,coalesce(snapshot_rank,row_number() over(order by created_at))::integer as rank,
      row_number() over(order by snapshot_rank nulls last,created_at)::integer as position from base
  )
  select id, rank into opponent, opponent_rank from ranked where position=pair_start+1;
  if challenger is null or opponent is null then return null; end if;
  insert into weekly_rivalries(week,rivalry_key,challenger_id,opponent_id,objective,challenger_rank_start,opponent_rank_start)
  values(p_week,'spotlight',challenger,opponent,'Finish Sunday with the better public rank.',challenger_rank,opponent_rank)
  on conflict(week,rivalry_key) do update set challenger_id=weekly_rivalries.challenger_id
  returning id into rivalry_id;
  return rivalry_id;
end; $$;

create or replace function resolve_weekly_rivalry(p_week integer) returns jsonb
language plpgsql security definer set search_path = public as $$
declare rivalry weekly_rivalries; challenger_rank integer; opponent_rank integer; winner uuid; challenger_ticker text; opponent_ticker text; winner_ticker text;
begin
  select * into rivalry from weekly_rivalries where week=p_week and rivalry_key='spotlight' for update;
  if rivalry.id is null then return jsonb_build_object('resolved',false,'reason','no rivalry'); end if;
  if rivalry.status <> 'open' then return jsonb_build_object('resolved',false,'reason','already resolved'); end if;
  select rank into challenger_rank from index_snapshots where player_id=rivalry.challenger_id order by day desc limit 1;
  select rank into opponent_rank from index_snapshots where player_id=rivalry.opponent_id order by day desc limit 1;
  if challenger_rank is not null and opponent_rank is not null and challenger_rank <> opponent_rank then winner := case when challenger_rank < opponent_rank then rivalry.challenger_id else rivalry.opponent_id end; end if;
  update weekly_rivalries set challenger_rank_final=challenger_rank, opponent_rank_final=opponent_rank, winner_id=winner, status=case when winner is null then 'draw' else 'resolved' end, resolved_at=now() where id=rivalry.id;
  select ticker into challenger_ticker from players where id=rivalry.challenger_id;
  select ticker into opponent_ticker from players where id=rivalry.opponent_id;
  select ticker into winner_ticker from players where id=winner;
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
  values('rivalry_resolved',winner,null,jsonb_build_object('title',case when winner is null then 'Rivalry ends level' else winner_ticker || ' wins the Spotlight Rivalry' end,'detail',case when winner is null then challenger_ticker || ' and ' || opponent_ticker || ' finished level on public rank.' else winner_ticker || ' finished ahead of ' || case when winner=rivalry.challenger_id then opponent_ticker else challenger_ticker end || ' at the weekly close.' end,'rivalry_week',p_week),p_week,true);
  return jsonb_build_object('resolved',true,'winner_id',winner,'challenger_rank',challenger_rank,'opponent_rank',opponent_rank);
end; $$;

create or replace view public_weekly_rivalries as
select r.id,r.week,r.objective,r.challenger_rank_start,r.opponent_rank_start,r.challenger_rank_final,r.opponent_rank_final,r.status,r.created_at,r.resolved_at,
  r.challenger_id,challenger.ticker as challenger_ticker,challenger.display_name as challenger_name,
  r.opponent_id,opponent.ticker as opponent_ticker,opponent.display_name as opponent_name,
  r.winner_id,winner.ticker as winner_ticker
from weekly_rivalries r
join players challenger on challenger.id=r.challenger_id
join players opponent on opponent.id=r.opponent_id
left join players winner on winner.id=r.winner_id;
grant select on public_weekly_rivalries to anon, authenticated;

-- Seed the currently open week so existing seasons receive a rivalry too.
select create_weekly_rivalry(current_week) from season_config where id=1 and current_week between 1 and 8;
