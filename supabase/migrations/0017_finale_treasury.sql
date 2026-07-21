create or replace function redistribute_treasury(p_week integer) returns numeric language plpgsql security definer set search_path = public as $$
declare amount numeric; recipients uuid[]; each_share numeric;
begin
  select balance into amount from treasury where id = 1 for update; if coalesce(amount,0) <= 0 then return 0; end if;
  select array_agg(player_id order by rank desc) into recipients from (select player_id, rank from index_snapshots where day = (select max(day) from index_snapshots) order by rank desc limit 2) ranked;
  if recipients is null or array_length(recipients,1) < 2 then return 0; end if; each_share := round(amount / 2, 2); update players set coins = coins + each_share where id = any(recipients); update treasury set balance = 0, updated_at = now() where id = 1;
  insert into game_events(event_type,metadata,week,visible_publicly) values('treasury_redistributed',jsonb_build_object('title','Seizure Treasury redistributed','detail','The two lowest-ranked players received the weekly balance'),p_week,true); return amount;
end; $$;
