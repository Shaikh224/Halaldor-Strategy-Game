create or replace function consume_action_points(p_player uuid, p_action text) returns jsonb language plpgsql security definer set search_path = public as $$
declare cost integer; remaining integer; window_start text; window_end text; now_local time;
begin
  select ap_cost into cost from action_costs where action_key = p_action and active;
  if cost is null then raise exception 'Action is unavailable'; end if;
  select (value #>> '{}') into window_start from game_config where key = 'active_window_start';
  select (value #>> '{}') into window_end from game_config where key = 'active_window_end';
  now_local := localtime;
  if now_local < window_start::time or now_local > window_end::time then raise exception 'The active window is closed'; end if;
  update players set ap_remaining_today = ap_remaining_today - cost, last_active_at = now() where id = p_player and ap_remaining_today >= cost returning ap_remaining_today into remaining;
  if remaining is null then raise exception 'Not enough Action Points'; end if;
  return jsonb_build_object('cost', cost, 'remaining', remaining);
end; $$;

create or replace function claim_job(p_job text, p_period text) returns boolean language plpgsql security definer set search_path = public as $$
begin
  insert into job_runs(job_key, period_key) values(p_job, p_period) on conflict(job_key,period_key) do nothing;
  return found;
end; $$;
