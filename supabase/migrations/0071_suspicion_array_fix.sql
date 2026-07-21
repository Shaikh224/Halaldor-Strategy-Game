-- text[] || 'literal with spaces' resolves as array-concat and fails to parse
-- the literal as an array; use array_append for suspicion signals.
create or replace function investigation_suspicion(p_target uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare points integer := 0; signals text[] := '{}'; season_week integer; trade_count integer;
begin
  select current_week into season_week from season_config where id=1;
  select count(*) into trade_count from game_events where actor_id=p_target and event_type='trade' and created_at > now() - interval '7 days';
  if trade_count >= 4 then points := points + 1; signals := array_append(signals, 'unusually heavy trading'); end if;
  if exists(select 1 from institution_terms where week=season_week and holder_id=p_target)
     or exists(select 1 from council_terms where week=season_week and holder_id=p_target) then points := points + 1; signals := array_append(signals, 'holds public office'); end if;
  if exists(select 1 from complaints c join game_events e on e.id=c.target_action_event_id where c.status='escalated' and e.actor_id=p_target) then points := points + 2; signals := array_append(signals, 'subject of an escalated complaint'); end if;
  if exists(select 1 from trade_contracts where status='breached' and (offerer_id=p_target or recipient_id=p_target) and coalesce(responded_at, created_at) > now() - interval '7 days') then points := points + 2; signals := array_append(signals, 'breached a contract'); end if;
  if exists(select 1 from syndicate_members m join syndicates s on s.id=m.syndicate_id where m.player_id=p_target and not s.is_exposed) then points := points + 2; signals := array_append(signals, 'ties to a secret alliance'); end if;
  if exists(select 1 from council_laws where target_id=p_target and status='enacted' and week >= coalesce(season_week,0) - 1) then points := points + 1; signals := array_append(signals, 'recently sanctioned by Council law'); end if;
  return jsonb_build_object('points', points, 'signals', to_jsonb(signals));
end; $$;
