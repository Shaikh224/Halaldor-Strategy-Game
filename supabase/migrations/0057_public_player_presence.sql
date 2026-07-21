-- Public leaderboard status: current Council seat and recent app presence.
create table if not exists public.player_presence (
  player_id uuid primary key references public.players(id) on delete cascade,
  last_seen_at timestamptz not null default now()
);

alter table public.player_presence enable row level security;
revoke all on public.player_presence from anon, authenticated;

create or replace function public.heartbeat_player_presence()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  current_player uuid := auth_player_id();
begin
  if current_player is null then
    raise exception 'Player account required';
  end if;

  insert into player_presence(player_id, last_seen_at)
  values(current_player, now())
  on conflict(player_id) do update set last_seen_at = excluded.last_seen_at;

  update players set last_active_at = now() where id = current_player;
end;
$$;

grant execute on function public.heartbeat_player_presence() to authenticated;

create or replace view public.public_player_status as
select
  p.id as player_id,
  council.seat_number as council_seat,
  coalesce(presence.last_seen_at, p.last_active_at) >= now() - interval '2 minutes' as is_online,
  coalesce(presence.last_seen_at, p.last_active_at) as last_active_at
from public.players p
left join public.player_presence presence on presence.player_id = p.id
left join public.council_terms council
  on council.holder_id = p.id
 and council.week = (select current_week from public.season_config where id = 1);

grant select on public.public_player_status to anon, authenticated;