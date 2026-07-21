-- Public/authenticated read grants for UI catalog and RLS-protected read paths.
-- RLS policies remain the row-level boundary; these grants prevent PostgREST 403/400 failures.
grant select on public.stocks, public.game_events, public.lobby_bids, public.rumors,
  public.syndicate_members, public.council_laws, public.trade_contracts,
  public.player_artifacts, public.investigations, public.complaints,
  public.predictions, public.prediction_bets, public.council_ballots,
  public.syndicate_invites, public.season_config, public.halaldor_times_drafts,
  public.halaldor_times_issues, public.lifestyle_asset_definitions,
  public.player_lifestyle_assets, public.bankruptcy_events, public.admin_users
  to anon, authenticated;

grant select on public.artifacts, public.world_event_definitions, public.law_definitions,
  public.game_config, public.feature_flags, public.action_costs
  to anon, authenticated;

alter table public.artifacts enable row level security;
drop policy if exists "public artifact catalog" on public.artifacts;
create policy "public artifact catalog" on public.artifacts for select using (true);