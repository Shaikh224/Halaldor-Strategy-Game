-- Read-only quote for the market UI. It mirrors the inputs used by
-- execute_trade without changing trade settlement or exposing player balances.
create or replace function market_trade_quote(p_stock_player uuid, p_shares integer default 1)
returns table (
  price numeric,
  fee_pct numeric,
  gross numeric,
  buy_total numeric,
  sell_total numeric,
  owned_shares integer,
  available_to_buy integer,
  issuer_can_buy boolean,
  price_frozen boolean,
  next_buy_price numeric,
  next_sell_price numeric
)
language plpgsql
security definer
set search_path = public
as $$
declare
  current_player uuid := auth_player_id();
  stock_row stocks;
  friction numeric := 0;
  extra_fee numeric := 0;
  artifact_discount numeric := 0;
  effective_fee numeric := 0;
  quoted_gross numeric := 0;
  impact numeric := 0.002;
  current_holding integer := 0;
  market_supply integer := 0;
  issuer_has_funds boolean := false;
  frozen boolean := false;
begin
  if current_player is null then raise exception 'Authentication required'; end if;
  if p_shares < 1 or p_shares > 1000 then raise exception 'Invalid share quantity'; end if;

  select * into stock_row from stocks where player_id = p_stock_player;
  if stock_row.player_id is null then raise exception 'Stock unavailable'; end if;

  select coalesce((select calculate_friction(rank) from index_snapshots where player_id = current_player order by day desc limit 1), 0) into friction;
  select coalesce((value_json->>'trade_fee_pct')::numeric, 0) into extra_fee
  from modifiers
  where target_type = 'player' and target_id = current_player and expires_at > now()
    and (value_json->>'trade_fee_pct') is not null
  order by applied_at limit 1;
  select coalesce((value_json->>'fee_discount')::numeric, 0) into artifact_discount
  from modifiers
  where target_type = 'player' and target_id = current_player and modifier_type = 'artifact_effect'
    and expires_at > now() and (value_json->>'fee_discount') is not null
  order by applied_at limit 1;
  select coalesce(shares, 0) into current_holding from shareholdings where holder_id = current_player and stock_player_id = p_stock_player;
  select coalesce(max(shares), 0) into market_supply from shareholdings where stock_player_id = p_stock_player and holder_id <> current_player;
  select coins >= stock_row.price * p_shares into issuer_has_funds from players where id = p_stock_player;
  select exists(select 1 from modifiers where target_type = 'player' and target_id = p_stock_player and expires_at > now() and (value_json->>'price_freeze')::boolean) into frozen;
  select coalesce((value #>> '{}')::numeric, 0.002) into impact from game_config where key = 'market_volume_price_impact';

  effective_fee := friction + coalesce(extra_fee, 0) - coalesce(artifact_discount, 0);
  quoted_gross := stock_row.price * p_shares;
  return query select
    stock_row.price,
    effective_fee,
    quoted_gross,
    round(quoted_gross + round(quoted_gross * effective_fee / 100, 2), 2),
    round(quoted_gross - round(quoted_gross * effective_fee / 100, 2), 2),
    current_holding,
    market_supply,
    coalesce(issuer_has_funds, false),
    frozen,
    case when frozen then stock_row.price else round(greatest(1, stock_row.price * (1 + least(0.10, impact * p_shares))), 2) end,
    case when frozen then stock_row.price else round(greatest(1, stock_row.price * (1 - least(0.10, impact * p_shares))), 2) end;
end;
$$;

revoke all on function market_trade_quote(uuid, integer) from public, anon;
grant execute on function market_trade_quote(uuid, integer) to authenticated;
