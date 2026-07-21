create or replace function consume_action_points(p_player uuid, p_action text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare cost integer; remaining integer; window_start text; window_end text; now_local time; required_flag text;
begin
  select ac.ap_cost, ac.requires_flag into cost, required_flag from action_costs ac where ac.action_key = p_action and ac.active;
  if cost is null then raise exception 'Action is unavailable'; end if;
  if required_flag is not null and not exists(select 1 from feature_flags where key = required_flag and enabled) then raise exception 'This feature is currently disabled'; end if;
  select (value #>> '{}') into window_start from game_config where key = 'active_window_start';
  select (value #>> '{}') into window_end from game_config where key = 'active_window_end';
  now_local := localtime;
  if now_local < window_start::time or now_local > window_end::time then raise exception 'The active window is closed'; end if;
  update players set ap_remaining_today = ap_remaining_today - cost, last_active_at = now() where id = p_player and ap_remaining_today >= cost returning ap_remaining_today into remaining;
  if remaining is null then raise exception 'Not enough Action Points'; end if;
  return jsonb_build_object('cost', cost, 'remaining', remaining);
end;
$fn$;