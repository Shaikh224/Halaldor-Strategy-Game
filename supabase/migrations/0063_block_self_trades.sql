-- A stock owner cannot be the counterparty to their own market trade.
-- This removes self-matches without changing the settlement rules for any
-- legitimate trade between different players.
create or replace function execute_trade(p_trader uuid, p_stock_player uuid, p_side text, p_shares integer default 1) returns jsonb
language plpgsql security definer set search_path = public as $$
declare stock_row stocks; counterparty uuid; trade_price numeric; friction numeric; extra_fee numeric := 0; artifact_discount numeric := 0; discount_row modifiers; gross numeric; fee numeric; total numeric; trader_holding shareholdings; windfall modifiers; impact numeric; direction numeric; frozen boolean;
begin
  if p_shares < 1 or p_shares > 1000 then raise exception 'Invalid share quantity'; end if;
  if p_side not in ('buy','sell') then raise exception 'Invalid trade side'; end if;
  if p_trader = p_stock_player then raise exception 'You cannot trade your own stock'; end if;
  if exists(select 1 from players where id=p_trader and (npc_mode or is_bankrupt)) then raise exception 'NPC or bankrupt players cannot trade'; end if;
  if law_modifier(p_trader,'trade') then raise exception 'A temporary law blocks trading'; end if;
  select * into stock_row from stocks where player_id=p_stock_player for update;
  if stock_row.player_id is null then raise exception 'Stock unavailable'; end if;
  select coalesce((select calculate_friction(rank) from index_snapshots where player_id=p_trader order by day desc limit 1),0) into friction;
  select * into windfall from modifiers where target_type='player' and target_id=p_trader and expires_at>now() and (value_json->>'trade_fee_pct') is not null order by applied_at limit 1 for update;
  if windfall.id is not null and coalesce((windfall.value_json->>'trade_count')::integer,0) > 0 then extra_fee := coalesce((windfall.value_json->>'trade_fee_pct')::numeric,0); end if;
  select * into discount_row from modifiers where target_type='player' and target_id=p_trader and modifier_type='artifact_effect' and expires_at>now() and (value_json->>'fee_discount') is not null order by applied_at limit 1 for update;
  if discount_row.id is not null then artifact_discount := coalesce((discount_row.value_json->>'fee_discount')::numeric,0); delete from modifiers where id=discount_row.id; end if;
  trade_price := stock_row.price; gross := trade_price * p_shares; fee := round(gross * (friction + extra_fee - artifact_discount) / 100,2);
  select * into trader_holding from shareholdings where holder_id=p_trader and stock_player_id=p_stock_player for update;
  if p_side='buy' then
    total := round(gross + fee,2);
    select holder_id into counterparty from shareholdings where stock_player_id=p_stock_player and holder_id<>p_trader and shares>=p_shares order by shares desc limit 1 for update;
    if counterparty is null then raise exception 'No player is offering that many shares'; end if;
    if (select coins from players where id=p_trader for update) < total then raise exception 'Not enough Coins'; end if;
    update players set coins=coins-total where id=p_trader; update players set coins=coins+gross where id=counterparty;
    perform decrement_holding(counterparty, p_stock_player, p_shares);
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price) values(p_trader,p_stock_player,p_shares,trade_price)
      on conflict(holder_id,stock_player_id) do update set shares=shareholdings.shares+excluded.shares,avg_buy_price=round(((shareholdings.avg_buy_price*shareholdings.shares)+(excluded.avg_buy_price*excluded.shares))/(shareholdings.shares+excluded.shares),2);
    direction := 1;
  else
    total := round(gross-fee,2);
    if trader_holding.id is null or trader_holding.shares<p_shares then raise exception 'Not enough shares'; end if;
    counterparty := p_stock_player; update players set coins=coins+total where id=p_trader; update players set coins=coins-gross where id=counterparty;
    perform decrement_holding(p_trader, p_stock_player, p_shares);
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price) values(counterparty,p_stock_player,p_shares,trade_price)
      on conflict(holder_id,stock_player_id) do update set shares=shareholdings.shares+excluded.shares;
    direction := -1;
  end if;
  select exists(select 1 from modifiers where target_type='player' and target_id=p_stock_player and expires_at>now() and (value_json->>'price_freeze')::boolean) into frozen;
  select coalesce((value #>> '{}')::numeric,0.002) into impact from game_config where key='market_volume_price_impact';
  update stocks set volume_24h=volume_24h+p_shares, previous_close=trade_price, price=case when frozen then trade_price else round(greatest(1,trade_price*(1 + direction * least(0.10, impact*p_shares))),2) end, updated_at=now() where player_id=p_stock_player;
  if windfall.id is not null then
    if coalesce((windfall.value_json->>'trade_count')::integer,0) <= 1 then delete from modifiers where id=windfall.id;
    else update modifiers set value_json=value_json || jsonb_build_object('trade_count',(windfall.value_json->>'trade_count')::integer-1) where id=windfall.id; end if;
  end if;
  return jsonb_build_object('price',trade_price,'gross',gross,'fee',fee,'total',total,'friction_pct',friction+extra_fee-artifact_discount,'counterparty',counterparty,'price_frozen',frozen);
end; $$;
