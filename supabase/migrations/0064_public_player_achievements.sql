-- Public recognition only: badges are calculated from existing game activity
-- and never feed the hidden Index, resources, or action rules.
create or replace view public_player_achievements as
with current_season as (
  select current_week from season_config where id = 1
), market_activity as (
  select actor_id as player_id, count(*)::integer as score
  from game_events, current_season
  where event_type = 'trade' and week = current_season.current_week and actor_id is not null
  group by actor_id
), market_leaders as (
  select player_id from (select player_id, rank() over(order by score desc) as place from market_activity) ranked where place = 1
), rumor_activity as (
  select verified_by as player_id, count(*)::integer as score
  from rumors, current_season
  where week = current_season.current_week and verified_by is not null
  group by verified_by
), rumor_leaders as (
  select player_id from (select player_id, rank() over(order by score desc) as place from rumor_activity) ranked where place = 1
), council_activity as (
  select holder_id as player_id, count(*)::integer as score
  from council_terms
  where holder_id is not null
  group by holder_id
), council_leaders as (
  select player_id from (select player_id, rank() over(order by score desc) as place from council_activity) ranked where place = 1
), weekly_open_prices as (
  select distinct on (history.stock_player_id) history.stock_player_id, history.price
  from stock_price_history history, current_season
  where history.week = current_season.current_week
  order by history.stock_player_id, history.recorded_at asc
), gainers as (
  select stocks.player_id, ((stocks.price - opening.price) / nullif(opening.price, 0)) * 100 as score
  from stocks join weekly_open_prices opening on opening.stock_player_id = stocks.player_id
), gainer_leaders as (
  select player_id from (select player_id, rank() over(order by score desc) as place from gainers where score > 0) ranked where place = 1
), rank_movement as (
  select snapshots.player_id,
    (array_agg(snapshots.rank order by snapshots.day asc))[1] - (array_agg(snapshots.rank order by snapshots.day desc))[1] as score
  from index_snapshots snapshots, current_season
  where snapshots.week = current_season.current_week
  group by snapshots.player_id
), comeback_leaders as (
  select player_id from (select player_id, rank() over(order by score desc) as place from rank_movement where score > 0) ranked where place = 1
)
select player_id, 'market_maker'::text as badge_key, 'Market Maker'::text as label, 'Most market actions this week.'::text as description, 1 as priority from market_leaders
union all select player_id, 'rumor_hunter', 'Rumor Hunter', 'Most verified rumors this week.', 2 from rumor_leaders
union all select player_id, 'council_veteran', 'Council Veteran', 'Most Council terms held this season.', 3 from council_leaders
union all select player_id, 'top_gainer', 'Top Gainer', 'Strongest stock rise this week.', 4 from gainer_leaders
union all select player_id, 'comeback', 'Comeback of the Week', 'Largest rank improvement this week.', 5 from comeback_leaders;

revoke all on public_player_achievements from public;
grant select on public_player_achievements to anon, authenticated;
