-- Council law guardrails and action blocking.
create or replace function law_modifier(p_target uuid, p_action text) returns boolean language sql stable security definer set search_path = public as $fn$
  select exists(select 1 from modifiers where target_type = 'player' and target_id = p_target and modifier_type in ('law','council_law') and expires_at > now() and ((value_json->>'block_action') = p_action or (coalesce((value_json->>'ap_frozen')::boolean,false) and p_action in ('trade','lobby','publish_rumor','use_artifact'))));
 $fn$;
create or replace function propose_council_law(p_actor uuid, p_week integer, p_law text, p_target uuid default null) returns uuid language plpgsql security definer set search_path = public as $fn$
declare law law_definitions; new_id uuid;
begin
  select * into law from law_definitions where law_key = p_law; if law.law_key is null then raise exception 'Unknown law'; end if;
  if not exists(select 1 from council_terms where week = p_week and holder_id = p_actor) then raise exception 'Only a Council member can propose a Law'; end if;
  if law.requires_target and p_target is null then raise exception 'This Law requires a target'; end if;
  if p_target = p_actor or p_target in (select holder_id from council_terms where week = p_week) then raise exception 'Council members cannot target themselves or each other'; end if;
  if exists(select 1 from council_laws where week = p_week and status in ('proposed','pending_vote','enacted')) then raise exception 'The Council has already used its Law move this week'; end if;
  if p_target is not null and exists(select 1 from council_laws where week = p_week - 1 and target_id = p_target and status = 'enacted') then raise exception 'The anti-pile-on rule blocks this target this week'; end if;
  insert into council_laws(week,law_key,target_id,proposed_by,cosign_deadline) values(p_week,p_law,p_target,p_actor,now() + interval '6 hours') returning id into new_id;
  return new_id;
end;
 $fn$;
create or replace function cosign_council_law(p_law_id uuid, p_actor uuid) returns jsonb language plpgsql security definer set search_path = public as $fn$
declare law council_laws; definition law_definitions; expires timestamptz; vote_id uuid;
begin
  select * into law from council_laws where id = p_law_id and status = 'proposed' for update; if law.id is null then raise exception 'Law proposal unavailable'; end if;
  if law.cosign_deadline < now() then update council_laws set status = 'lapsed' where id = p_law_id; raise exception 'Law proposal expired'; end if;
  if not exists(select 1 from council_terms where week = law.week and holder_id = p_actor and holder_id <> law.proposed_by) then raise exception 'Only the other Council member can co-sign'; end if;
  select * into definition from law_definitions where law_key = law.law_key; expires := case when definition.default_duration_hours is null then null else now() + make_interval(hours => definition.default_duration_hours) end;
  if definition.requires_community_vote then
    insert into votes(vote_type,title,description,proposed_by,week,closes_at,metadata) values('martial_law',definition.name,definition.description,law.proposed_by,law.week,now() + interval '6 hours',jsonb_build_object('law_id',p_law_id)) returning id into vote_id;
    update council_laws set cosigned_by = p_actor, community_vote_id = vote_id, status = 'pending_vote' where id = p_law_id;
    return jsonb_build_object('law_id',p_law_id,'status','pending_vote','vote_id',vote_id);
  end if;
  update council_laws set cosigned_by = p_actor, status = 'enacted', enacted_at = now(), expires_at = expires where id = p_law_id;
  insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values(case when law.target_id is null then 'global' else 'player' end,law.target_id,'council_law',definition.effect_json,'council_law',coalesce(expires,now() + interval '1 minute'));
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('law_enacted',p_actor,law.target_id,jsonb_build_object('title',definition.name || ' enacted','detail',definition.description,'law_key',law.law_key),law.week,true);
  return jsonb_build_object('law_id',p_law_id,'status','enacted');
end;
 $fn$;


