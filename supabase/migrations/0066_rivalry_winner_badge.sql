-- Preserve the activity badges and append a permanent public recognition for
-- any player who wins a weekly Spotlight Rivalry.
alter view public_player_achievements rename to public_player_achievement_activity_base_v2;

create view public_player_achievements as
select player_id,badge_key,label,description,priority
from public_player_achievement_activity_base_v2
union all
select distinct winner_id,'rivalry_winner'::text,'Rivalry Winner'::text,'Won a Spotlight Rivalry this season.'::text,6
from weekly_rivalries
where winner_id is not null;

revoke all on public_player_achievements from public;
grant select on public_player_achievements to anon, authenticated;
