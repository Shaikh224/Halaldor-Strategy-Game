-- The leaderboard displays two badges per player; ensure the most recent
-- rivalry victory is never hidden behind long-running seasonal badges.
create or replace view public_player_achievements as
select player_id,badge_key,label,description,priority
from public_player_achievement_activity_base_v2
union all
select distinct winner_id,'rivalry_winner'::text,'Rivalry Winner'::text,'Won a Spotlight Rivalry this season.'::text,0
from weekly_rivalries
where winner_id is not null;

revoke all on public_player_achievements from public;
grant select on public_player_achievements to anon, authenticated;
