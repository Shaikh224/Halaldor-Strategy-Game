-- assert_actions_open gated on pause/finale/active-window, but never checked
-- whether the admin had actually pressed Start Season. season_config starts
-- with started_at = null, so players could trade, lobby, publish, etc. during
-- the active window before week 1 even began. Start Season is now a real gate,
-- not just the trigger for the week-1 random draw.
create or replace function assert_actions_open() returns void
language plpgsql stable security definer set search_path = public as $$
declare window_start text; window_end text; window_tz text; now_local time; paused boolean; finale boolean; started timestamptz;
begin
  select is_paused, is_finale, started_at into paused, finale, started from season_config where id=1;
  if started is null then raise exception 'The season has not started yet; wait for the admin to begin Season 1'; end if;
  if paused then raise exception 'The season is paused by the admin'; end if;
  if finale then raise exception 'The season has ended; the finale froze all actions'; end if;
  select (value #>> '{}') into window_start from game_config where key='active_window_start';
  select (value #>> '{}') into window_end from game_config where key='active_window_end';
  select (value #>> '{}') into window_tz from game_config where key='active_window_tz';
  now_local := (now() at time zone coalesce(window_tz,'UTC'))::time;
  if now_local < window_start::time or now_local > window_end::time then raise exception 'The active window is closed'; end if;
end; $$;
