create or replace function propose_council_law(p_actor uuid, p_week integer, p_law text, p_target uuid default null) returns uuid language plpgsql security definer set search_path = public as $$
declare law law_definitions; council_count integer;
begin
  select * into law from law_definitions where law_key = p_law; if law.law_key is null then raise exception 'Unknown law'; end if;
  if not exists(select 1 from council_terms where week = p_week and holder_id = p_actor) then raise exception 'Only a Council member can propose a Law'; end if;
  if law.requires_target and p_target is null then raise exception 'This Law requires a target'; end if;
  if p_target = p_actor or p_target in (select holder_id from council_terms where week = p_week) then raise exception 'Council members cannot target themselves or each other'; end if;
  if exists(select 1 from council_laws where week = p_week and status = 'proposed') then raise exception 'A Law proposal is already open'; end if;
  select count(*) into council_count from council_terms where week = p_week and holder_id = p_actor;
  insert into council_laws(week,law_key,target_id,proposed_by,cosign_deadline) values(p_week,p_law,p_target,p_actor,now() + interval '6 hours') returning id into council_count;
  return council_count;
end; $$;

create or replace function cosign_council_law(p_law_id uuid, p_actor uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare law council_laws; definition law_definitions; expires timestamptz;
begin
  select * into law from council_laws where id = p_law_id and status = 'proposed' for update; if law.id is null then raise exception 'Law proposal unavailable'; end if;
  if law.cosign_deadline < now() then update council_laws set status = 'lapsed' where id = p_law_id; raise exception 'Law proposal expired'; end if;
  if not exists(select 1 from council_terms where week = law.week and holder_id = p_actor and holder_id <> law.proposed_by) then raise exception 'Only the other Council member can co-sign'; end if;
  select * into definition from law_definitions where law_key = law.law_key; expires := case when definition.default_duration_hours is null then null else now() + make_interval(hours => definition.default_duration_hours) end;
  update council_laws set cosigned_by = p_actor, status = case when definition.requires_community_vote then 'pending_vote' else 'enacted' end, enacted_at = case when definition.requires_community_vote then null else now() end, expires_at = expires where id = p_law_id;
  if not definition.requires_community_vote then insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values(case when law.target_id is null then 'global' else 'player' end,law.target_id,'law',definition.effect_json,'council_law',coalesce(expires,now() + interval '1 minute')); end if;
  return jsonb_build_object('law_id', p_law_id, 'status', case when definition.requires_community_vote then 'pending_vote' else 'enacted' end);
end; $$;
