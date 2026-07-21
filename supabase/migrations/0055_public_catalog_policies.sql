-- RLS was enabled on 18 tables (outside the migration history) with no
-- policies, making public catalogs invisible to players: the Law Book, game
-- config, feature flags, seat terms, votes, world events, treasury, and more.
-- Add explicit read policies with the correct visibility per table, and make
-- the active-window check timezone-aware (game hours are IST).

grant select on shareholdings, trades, modifiers, treasury, vote_ballots, vonc_cosigners, council_actions, complaint_seconds to anon, authenticated;

-- Public catalogs: everyone can read.
do $$ declare t text;
begin
  foreach t in array array['action_costs','feature_flags','law_definitions','world_event_definitions','council_terms','institution_terms','votes','vote_ballots','vonc_cosigners','world_events','treasury','complaint_seconds','council_actions'] loop
    execute format('drop policy if exists "public read" on %I', t);
    execute format('create policy "public read" on %I for select using (true)', t);
  end loop;
end $$;

-- game_config is readable except the hidden Index weights (admin sees all).
drop policy if exists "config readable" on game_config;
create policy "config readable" on game_config for select using (key <> 'index_weights' or is_admin_user());

-- Portfolio privacy: only your own holdings (plus admin).
drop policy if exists "own holdings" on shareholdings;
create policy "own holdings" on shareholdings for select using (holder_id = auth_player_id() or is_admin_user());

-- Trades: parties see their own rows; the public event log is game_events.
drop policy if exists "trade parties" on trades;
create policy "trade parties" on trades for select using (buyer_id = auth_player_id() or seller_id = auth_player_id() or stock_player_id = auth_player_id() or is_admin_user());

-- Modifiers: global effects are public knowledge; personal ones are private.
drop policy if exists "modifier visibility" on modifiers;
create policy "modifier visibility" on modifiers for select using (target_type = 'global' or target_id = auth_player_id() or is_admin_user());

-- Job runs are operational state for the admin only.
drop policy if exists "admin job runs" on job_runs;
create policy "admin job runs" on job_runs for select using (is_admin_user());
grant select on job_runs to authenticated;

-- Timezone-aware active window: game hours are defined in active_window_tz.
insert into game_config(key,value,description) values('active_window_tz','"Asia/Kolkata"','IANA timezone the active window is defined in.') on conflict(key) do nothing;
create or replace function assert_actions_open() returns void
language plpgsql stable security definer set search_path = public as $$
declare window_start text; window_end text; window_tz text; now_local time; paused boolean; finale boolean;
begin
  select is_paused, is_finale into paused, finale from season_config where id=1;
  if paused then raise exception 'The season is paused by the admin'; end if;
  if finale then raise exception 'The season has ended; the finale froze all actions'; end if;
  select (value #>> '{}') into window_start from game_config where key='active_window_start';
  select (value #>> '{}') into window_end from game_config where key='active_window_end';
  select (value #>> '{}') into window_tz from game_config where key='active_window_tz';
  now_local := (now() at time zone coalesce(window_tz,'UTC'))::time;
  if now_local < window_start::time or now_local > window_end::time then raise exception 'The active window is closed'; end if;
end; $$;

-- Store the design hours in IST now that the check is timezone-aware.
update game_config set value='"18:00"' where key='active_window_start';
update game_config set value='"23:59"' where key='active_window_end';
