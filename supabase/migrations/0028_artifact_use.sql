insert into action_costs(action_key,ap_cost,requires_flag) values('use_artifact',1,'artifacts') on conflict(action_key) do update set ap_cost = excluded.ap_cost, requires_flag = excluded.requires_flag, active = true;
create or replace function use_artifact(p_player uuid, p_artifact uuid, p_used_on uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare owned player_artifacts; catalog artifacts; effect jsonb;
begin
  if exists(select 1 from modifiers where target_type = 'player' and target_id = p_player and modifier_type in ('law','council_law') and expires_at > now() and coalesce((value_json->>'ap_frozen')::boolean,false)) then raise exception 'An active Law blocks artifact use'; end if;
  select * into owned from player_artifacts where id = p_artifact and player_id = p_player and used_at is null and expires_at > now() for update;
  if owned.id is null then raise exception 'Artifact is unavailable or expired'; end if;
  select * into catalog from artifacts where id = owned.artifact_id; effect := coalesce(catalog.effect_json,'{}'::jsonb);
  update player_artifacts set used_at = now(), used_on = p_used_on where id = p_artifact;
  if coalesce((effect->>'evidence_bonus')::integer,0) > 0 then update players set evidence = evidence + (effect->>'evidence_bonus')::integer where id = p_player; end if;
  insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at)
    values('player',p_player,'artifact_effect',effect,'artifact:' || catalog.name,now() + interval '24 hours');
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
    values('artifact_used',p_player,p_used_on,jsonb_build_object('title','Artifact used','detail',catalog.name,'artifact_id',p_artifact),1,true);
  return jsonb_build_object('artifact_id',p_artifact,'name',catalog.name,'effect',effect);
end;
$fn$;