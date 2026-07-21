-- Repair public/private state views after adding bankruptcy state.
-- Recreate views because CREATE OR REPLACE VIEW cannot append columns to an existing view.
alter table players add column if not exists is_bankrupt boolean not null default false;
drop view if exists public_player_ranks;
drop view if exists my_player_state;
create view my_player_state as
  select id, auth_user_id, display_name, ticker, coins, influence, credibility, evidence,
         ap_remaining_today, last_active_at, is_admin, is_bankrupt
  from players where auth_user_id = auth.uid();
create view public_player_ranks as
  select p.id, p.display_name, p.ticker, p.is_bankrupt, latest.rank, latest.up_factors, latest.down_factors
  from players p
  left join lateral (
    select rank, up_factors, down_factors
    from index_snapshots s
    where s.player_id = p.id
    order by day desc
    limit 1
  ) latest on true;
grant select on my_player_state to authenticated;
grant select on public_player_ranks to anon, authenticated;