create or replace function choose_world_event(p_player uuid, p_week integer, p_event_key text) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare event_row world_events; definition world_event_definitions; event_id uuid; duration integer;
begin
  select * into event_row from world_events where week = p_week and chosen_by = p_player and event_key is null for update;
  if event_row.id is null then raise exception 'No pending Finance event selection'; end if;
  if not exists(select 1 from jsonb_array_elements_text(event_row.offered_options) option where option = p_event_key) then raise exception 'Event was not one of the offered options'; end if;
  select * into definition from world_event_definitions where event_key = p_event_key;
  if definition.event_key is null then raise exception 'Unknown world event'; end if;
  update world_events set event_key = p_event_key, metadata = coalesce(metadata,'{}'::jsonb) || jsonb_build_object('selected_by_finance',true) where id = event_row.id returning id into event_id;
  duration := definition.default_duration_hours;
  if duration is not null then insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values('global',null,'world_event',definition.effect_json,'world_event:' || p_event_key,now() + make_interval(hours => duration)); end if;
  insert into game_events(event_type,actor_id,metadata,week,visible_publicly) values('world_event_triggered',p_player,jsonb_build_object('title',definition.name,'detail',definition.description,'event_key',p_event_key),p_week,true);
  return event_id;
end;
$fn$;