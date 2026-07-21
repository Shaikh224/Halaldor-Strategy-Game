create or replace function approve_institution_action(p_action uuid, p_player uuid, p_approved boolean) returns jsonb language plpgsql security definer set search_path = public as $fn$
declare action_row institution_actions; term_week integer; approvals integer;
begin
  select ia.* into action_row from institution_actions ia join institution_terms it on it.id = ia.institution_term_id where ia.id = p_action for update;
  if action_row.id is null then raise exception 'Institution action not found'; end if;
  select it.week into term_week from institution_terms it where it.id = action_row.institution_term_id;
  if not exists(select 1 from institution_terms where week = term_week and holder_id = p_player) then raise exception 'Only current Institution holders can approve'; end if;
  insert into institution_approvals(institution_action_id,approver_id,approved) values(p_action,p_player,p_approved) on conflict(institution_action_id,approver_id) do update set approved = excluded.approved, decided_at = now();
  select count(*) into approvals from institution_approvals where institution_action_id = p_action and approved;
  if approvals >= 2 then update institution_actions set approval_status = 'approved' where id = p_action; end if;
  return jsonb_build_object('approved', approvals >= 2, 'approval_count', approvals);
end;
 $fn$;
create or replace function signoff_institution_action(p_action uuid, p_player uuid, p_approved boolean) returns jsonb language plpgsql security definer set search_path = public as $fn$
declare action_row institution_actions; term_week integer;
begin
  select ia.* into action_row from institution_actions ia join institution_terms it on it.id = ia.institution_term_id where ia.id = p_action for update;
  if action_row.id is null then raise exception 'Institution action not found'; end if;
  select it.week into term_week from institution_terms it where it.id = action_row.institution_term_id;
  if not exists(select 1 from council_terms where week = term_week and holder_id = p_player) then raise exception 'Only current Council members can sign off'; end if;
  insert into council_signoffs(institution_action_id,council_member_id,approved) values(p_action,p_player,p_approved) on conflict(institution_action_id,council_member_id) do update set approved = excluded.approved, decided_at = now();
  if p_approved then update institution_actions set council_signoff_status = 'approved' where id = p_action; end if;
  return jsonb_build_object('approved', p_approved);
end;
 $fn$;

