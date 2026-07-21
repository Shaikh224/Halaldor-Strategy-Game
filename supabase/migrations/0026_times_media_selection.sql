create or replace function choose_times_headline(p_player uuid, p_week integer, p_index integer) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare draft_row halaldor_times_drafts; option_count integer;
begin
  if not exists(select 1 from institution_terms where week = p_week and institution = 'media' and holder_id = p_player) then raise exception 'Only the Media holder can choose the Times headline'; end if;
  select * into draft_row from halaldor_times_drafts where week = p_week and status = 'pending_media' for update;
  if draft_row.id is null then raise exception 'No pending Times draft exists'; end if;
  select jsonb_array_length(draft_row.breaking_news_options) into option_count;
  if p_index < 0 or p_index >= coalesce(option_count,0) then raise exception 'Invalid headline choice'; end if;
  update halaldor_times_drafts set chosen_breaking_news_index = p_index where id = draft_row.id;
  return jsonb_build_object('week',p_week,'chosen_index',p_index);
end;
$fn$;