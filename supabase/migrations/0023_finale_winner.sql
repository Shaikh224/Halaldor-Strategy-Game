create or replace function finalize_season(p_week integer) returns uuid language plpgsql security definer set search_path = public as $fn$
declare winner uuid; winner_rank integer;
begin
  select actor_id into winner from game_events where event_type = 'season_finale' and week = p_week limit 1;
  if winner is not null then return winner; end if;
  select s.player_id, s.rank into winner, winner_rank from index_snapshots s join players p on p.id = s.player_id where s.week = p_week order by s.day desc, s.rank asc, p.credibility desc, p.created_at asc limit 1;
  if winner is null then raise exception 'Cannot finalize without an Index snapshot'; end if;
  insert into game_events(event_type,actor_id,metadata,week,visible_publicly) values('season_finale',winner,jsonb_build_object('title','Halaldor finale','detail','The Index is frozen and the winner is decided by rank, Credibility, then account creation.','winner_id',winner,'rank',winner_rank),p_week,true);
  return winner;
end;
 $fn$;

