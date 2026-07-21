-- Public-safe active lifestyle collection for leaderboard and public profiles.
-- Purchase prices, liquidation state, and other private asset details remain hidden.
create or replace view public.public_player_lifestyle_assets as
select
  pla.player_id,
  pla.asset_key,
  lad.name,
  lad.tier
from public.player_lifestyle_assets pla
join public.lifestyle_asset_definitions lad on lad.asset_key = pla.asset_key
where pla.liquidated = false;

grant select on public.public_player_lifestyle_assets to anon, authenticated;