create or replace function propose_council_law(p_actor uuid, p_week integer, p_law text, p_target uuid default null) returns uuid language plpgsql security definer set search_path = public as $$
declare law law_definitions; new_id uuid;
begin
  select * into law from law_definitions where law_key = p_law; if law.law_key is null then raise exception 'Unknown law'; end if;
  if not exists(select 1 from council_terms where week = p_week and holder_id = p_actor) then raise exception 'Only a Council member can propose a Law'; end if;
  if law.requires_target and p_target is null then raise exception 'This Law requires a target'; end if;
  if p_target = p_actor or p_target in (select holder_id from council_terms where week = p_week) then raise exception 'Council members cannot target themselves or each other'; end if;
  if exists(select 1 from council_laws where week = p_week and status in ('proposed','pending_vote')) then raise exception 'A Law proposal is already open'; end if;
  insert into council_laws(week,law_key,target_id,proposed_by,cosign_deadline) values(p_week,p_law,p_target,p_actor,now() + interval '6 hours') returning id into new_id;
  return new_id;
end; $$;
