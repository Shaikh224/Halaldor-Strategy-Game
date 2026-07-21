-- NPC mode was a one-way door: sweep-inactivity flips it on after N idle
-- days, but nothing ever flipped it back, so a returning player stayed
-- permanently locked out for the rest of the season (every action rejects
-- before touching npc_mode). The frontend already pings this heartbeat every
-- 60s while a player is signed in, so recovery is the natural place to fix.
create or replace function heartbeat_player_presence() returns void
language plpgsql security definer set search_path = public as $$
declare current_player uuid := auth_player_id();
begin
  if current_player is null then raise exception 'Player account required'; end if;
  insert into player_presence(player_id, last_seen_at) values(current_player, now())
    on conflict(player_id) do update set last_seen_at = excluded.last_seen_at;
  update players set last_active_at = now(), npc_mode = false where id = current_player and npc_mode;
end; $$;
