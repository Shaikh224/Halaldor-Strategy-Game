-- Replace broad players/index table reads with explicit public and owner-only surfaces.
revoke all on players from anon, authenticated;
revoke all on index_snapshots from anon, authenticated;
create or replace view my_player_state as
  select id, auth_user_id, display_name, ticker, coins, influence, credibility, evidence, ap_remaining_today, last_active_at
  from players where auth_user_id = auth.uid();
create or replace view public_player_ranks as
  select p.id, p.display_name, p.ticker, latest.rank, latest.up_factors, latest.down_factors
  from players p left join lateral (select rank, up_factors, down_factors from index_snapshots s where s.player_id = p.id order by day desc limit 1) latest on true;
grant select on my_player_state to authenticated;
grant select on public_player_ranks to anon, authenticated;
