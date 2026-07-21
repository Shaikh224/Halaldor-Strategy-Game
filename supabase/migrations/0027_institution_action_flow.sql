insert into action_costs(action_key,ap_cost,requires_flag) values('institution_action',1,null) on conflict(action_key) do update set ap_cost = excluded.ap_cost, active = true;

create or replace function create_institution_action(p_actor uuid, p_week integer, p_institution text, p_action_type text, p_target uuid default null, p_metadata jsonb default '{}'::jsonb, p_requires_two_of_three boolean default true, p_requires_council_signoff boolean default false) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare term institution_terms; action_id uuid;
begin
  select * into term from institution_terms where week = p_week and institution = p_institution and holder_id = p_actor for update;
  if term.id is null then raise exception 'Only the current institution holder can use this power'; end if;
  if p_action_type not in ('choose_headline','highlight_rumor','interview','postpone_investigation','call_emergency_vote','choose_world_event','start_investigation','request_audit','use_clue') then raise exception 'Unknown institution power'; end if;
  if exists(select 1 from institution_actions where institution_term_id = term.id and action_type = p_action_type) then raise exception 'This institution power has already been used this week'; end if;
  insert into institution_actions(institution_term_id,actor_id,action_type,target_id,metadata,requires_two_of_three,requires_council_signoff,approval_status,council_signoff_status,visible_from)
    values(term.id,p_actor,p_action_type,p_target,p_metadata,p_requires_two_of_three,p_requires_council_signoff,case when p_requires_two_of_three then 'pending' else 'approved' end,case when p_requires_council_signoff then 'pending' else 'n/a' end,now() + interval '7 days') returning id into action_id;
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
    values('institution_action',p_actor,p_target,jsonb_build_object('title','Institution power used','detail',p_action_type,'institution',p_institution,'action_id',action_id),p_week,false);
  return action_id;
end;
$fn$;

create or replace function approve_institution_action(p_action uuid, p_player uuid, p_approved boolean) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare action_row institution_actions; term_week integer; approvals integer; seat_holder uuid;
begin
  select ia.* into action_row from institution_actions ia where ia.id = p_action for update;
  if action_row.id is null then raise exception 'Institution action not found'; end if;
  select it.week into term_week from institution_terms it where it.id = action_row.institution_term_id;
  select it.holder_id into seat_holder from institution_terms it where it.id = action_row.institution_term_id;
  if p_player = action_row.actor_id or not exists(select 1 from institution_terms where week = term_week and holder_id = p_player and holder_id <> seat_holder) then raise exception 'Only the other Institution holders can approve'; end if;
  if not action_row.requires_two_of_three then raise exception 'This action does not require two-of-three approval'; end if;
  insert into institution_approvals(institution_action_id,approver_id,approved) values(p_action,p_player,p_approved) on conflict(institution_action_id,approver_id) do update set approved = excluded.approved, decided_at = now();
  select count(*) into approvals from institution_approvals where institution_action_id = p_action and approved;
  if not p_approved then update institution_actions set approval_status = 'rejected' where id = p_action; elsif approvals >= 2 then update institution_actions set approval_status = 'approved' where id = p_action; end if;
  return jsonb_build_object('approved',p_approved and approvals >= 2,'approval_count',approvals);
end;
$fn$;