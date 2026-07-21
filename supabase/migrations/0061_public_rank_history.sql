-- Rank, week and date are public leaderboard information.  Keep raw Index
-- scores private while allowing every profile to display its rank timeline.
create or replace view public_player_rank_history as
  select player_id, week, day, rank, calculated_at
  from index_snapshots;

revoke all on public_player_rank_history from public;
grant select on public_player_rank_history to anon, authenticated;
