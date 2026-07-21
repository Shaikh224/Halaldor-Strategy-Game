-- Safe player-facing views: raw Index scores and private resource fields never need to be selected by public clients.
create or replace view player_index_snapshots with (security_invoker = true) as
  select player_id, week, day, rank, up_factors, down_factors, calculated_at from index_snapshots;
grant select on player_index_snapshots to anon, authenticated;

create or replace view public_player_directory with (security_invoker = true) as
  select id, display_name, ticker, created_at from players;
grant select on public_player_directory to anon, authenticated;

create or replace function calculate_friction(p_rank integer) returns numeric language sql immutable as $$
  select case when p_rank <= 2 then 3.0 when p_rank <= 4 then 1.5 when p_rank <= 6 then 0.0 else -1.0 end;
$$;

create or replace function law_modifier(p_target uuid, p_action text) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from modifiers where target_type = 'player' and target_id = p_target and modifier_type = 'law' and expires_at > now() and value_json->>'block_action' = p_action);
$$;
