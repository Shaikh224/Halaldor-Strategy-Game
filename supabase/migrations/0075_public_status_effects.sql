-- Being Jailed, under House Arrest, Gagged, or Bankrupt was invisible in the
-- UI beyond the acting player themselves (bankruptcy) or nobody at all (law
-- effects) - even though the design says "publishes immediately and publicly
-- on enactment." Law enactment events already hit the public feed, but there
-- was no way to see who's CURRENTLY under an active effect. Fixing the read
-- path: active law/council_law modifiers targeting a player are now public,
-- same as the enactment event that created them; other modifier types
-- (artifact effects, investigation penalties) stay private as designed.
drop policy if exists "modifier visibility" on modifiers;
create policy "modifier visibility" on modifiers for select using (
  target_type = 'global'
  or target_id = auth_player_id()
  or is_admin_user()
  or (target_type = 'player' and modifier_type in ('law','council_law') and expires_at > now())
);

-- A friendly, pre-labeled view of currently active player-facing law effects.
create or replace view public_player_status_effects with (security_invoker = true) as
select
  target_id as player_id,
  case
    when coalesce((value_json->>'ap_frozen')::boolean,false) then 'jailed'
    when (value_json->>'ap_multiplier') is not null then 'house_arrest'
    when value_json->>'block_action' = 'publish_rumor' then 'gagged'
    when coalesce((value_json->>'price_freeze')::boolean,false) then 'price_frozen'
    when (value_json->>'trade_fee_pct') is not null and coalesce((value_json->>'trade_count')::integer,0) > 0 then 'windfall_tax'
    when coalesce((value_json->>'truthful_next_rumor')::boolean,false) then 'truth_serum'
    else 'law_active'
  end as effect_key,
  expires_at
from modifiers
where target_type = 'player' and modifier_type in ('law','council_law') and expires_at > now();
grant select on public_player_status_effects to anon, authenticated;
