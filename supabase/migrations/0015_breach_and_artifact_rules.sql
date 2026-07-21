create or replace function enforce_contract_breaches() returns integer language plpgsql security definer set search_path = public as $$
declare item record; penalty integer := 10; changed integer := 0;
begin
  select coalesce((value #>> '{}')::integer, 10) into penalty from game_config where key = 'contract_breach_credibility_penalty';
  for item in select * from trade_contracts where status = 'accepted' and deadline < now() and fulfilled_at is null for update loop
    update trade_contracts set status = 'breached' where id = item.id;
    update players set credibility = greatest(0, credibility - penalty) where id = item.offerer_id;
    insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('contract_breached',item.offerer_id,item.recipient_id,jsonb_build_object('title','Contract breached','detail','A deadline passed without fulfillment'),1,true);
    changed := changed + 1;
  end loop;
  return changed;
end; $$;

create or replace function grant_random_artifact(p_player uuid, p_source text, p_days integer default 7) returns uuid language plpgsql security definer set search_path = public as $$
declare artifact_id uuid; owned_id uuid;
begin
  if not exists(select 1 from feature_flags where key = 'artifacts' and enabled) then return null; end if;
  select id into artifact_id from artifacts order by random() limit 1; if artifact_id is null then return null; end if;
  insert into player_artifacts(player_id,artifact_id,expires_at) values(p_player,artifact_id,now() + make_interval(days => p_days)) returning id into owned_id;
  insert into game_events(event_type,actor_id,metadata,week,visible_publicly) values('artifact_granted',p_player,jsonb_build_object('title','Artifact granted','detail',p_source),1,true);
  return owned_id;
end; $$;
