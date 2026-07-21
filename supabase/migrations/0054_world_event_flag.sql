-- The world_events feature flag now actually gates the Finance selection.
create or replace function choose_world_event(p_player uuid, p_week integer, p_event_key text) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare event_row world_events; definition world_event_definitions; event_id uuid; duration integer; delta numeric; reveal_hours integer;
begin
  if not exists(select 1 from feature_flags where key='world_events' and enabled) then raise exception 'World events are disabled'; end if;
  select * into event_row from world_events where week = p_week and chosen_by = p_player and event_key is null for update;
  if event_row.id is null then raise exception 'No pending Finance event selection'; end if;
  if not exists(select 1 from jsonb_array_elements_text(event_row.offered_options) option where option = p_event_key) then raise exception 'Event was not one of the offered options'; end if;
  select * into definition from world_event_definitions where event_key = p_event_key;
  if definition.event_key is null then raise exception 'Unknown world event'; end if;
  update world_events set event_key = p_event_key, metadata = coalesce(metadata,'{}'::jsonb) || jsonb_build_object('selected_by_finance',true) where id = event_row.id returning id into event_id;
  duration := definition.default_duration_hours;
  if duration is not null then insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values('global',null,'world_event',definition.effect_json,'world_event:' || p_event_key,now() + make_interval(hours => duration)); end if;
  delta := (definition.effect_json->>'price_delta_pct')::numeric;
  if delta is not null then update stocks set previous_close=price, price=round(greatest(1, price*(1+delta/100)),2), updated_at=now() where player_id is not null; end if;
  reveal_hours := (definition.effect_json->>'reveal_trade_hours')::integer;
  if reveal_hours is not null then update game_events set visible_publicly=true where event_type='trade' and created_at > now() - make_interval(hours=>reveal_hours); end if;
  insert into game_events(event_type,actor_id,metadata,week,visible_publicly) values('world_event_triggered',p_player,jsonb_build_object('title',definition.name,'detail',definition.description,'event_key',p_event_key),p_week,true);
  return event_id;
end;
$fn$;
