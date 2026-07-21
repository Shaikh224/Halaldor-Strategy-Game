-- The settlement function applies negative rank friction as a discount as designed.
create or replace function execute_trade(p_trader uuid, p_stock_player uuid, p_side text, p_shares integer default 1) returns jsonb language plpgsql security definer set search_path = public as $$
declare stock_row stocks; counterparty uuid; price numeric; friction numeric; gross numeric; fee numeric; total numeric; trader_holding shareholdings;
begin
  if p_shares < 1 or p_shares > 1000 then raise exception 'Invalid share quantity'; end if;
  select * into stock_row from stocks where player_id = p_stock_player for update; if stock_row.player_id is null then raise exception 'Stock unavailable'; end if;
  select coalesce((select calculate_friction(rank) from index_snapshots where player_id = p_trader order by day desc limit 1), 0) into friction;
  price := stock_row.price; gross := price * p_shares; fee := round(gross * friction / 100, 2); total := round(gross + fee, 2);
  select * into trader_holding from shareholdings where holder_id = p_trader and stock_player_id = p_stock_player for update;
  if p_side = 'buy' then
    select holder_id into counterparty from shareholdings where stock_player_id = p_stock_player and holder_id <> p_trader and shares >= p_shares order by shares desc limit 1 for update;
    if counterparty is null then raise exception 'No player is offering that many shares'; end if;
    if (select coins from players where id = p_trader for update) < total then raise exception 'Not enough Coins'; end if;
    update players set coins = coins - total where id = p_trader; update players set coins = coins + gross where id = counterparty;
    update shareholdings set shares = shares - p_shares where holder_id = counterparty and stock_player_id = p_stock_player;
    insert into shareholdings(holder_id, stock_player_id, shares, avg_buy_price) values(p_trader, p_stock_player, p_shares, price) on conflict(holder_id, stock_player_id) do update set shares = shareholdings.shares + excluded.shares, avg_buy_price = round(((shareholdings.avg_buy_price * shareholdings.shares) + (excluded.avg_buy_price * excluded.shares)) / (shareholdings.shares + excluded.shares), 2);
  elsif p_side = 'sell' then
    if trader_holding.id is null or trader_holding.shares < p_shares then raise exception 'Not enough shares'; end if;
    counterparty := p_stock_player; update players set coins = coins + total where id = p_trader; update players set coins = coins - gross where id = counterparty;
    update shareholdings set shares = shares - p_shares where holder_id = p_trader and stock_player_id = p_stock_player;
    insert into shareholdings(holder_id, stock_player_id, shares, avg_buy_price) values(counterparty, p_stock_player, p_shares, price) on conflict(holder_id, stock_player_id) do update set shares = shareholdings.shares + excluded.shares;
  else raise exception 'Invalid trade side'; end if;
  update stocks set volume_24h = volume_24h + p_shares, updated_at = now() where player_id = p_stock_player;
  return jsonb_build_object('price', price, 'gross', gross, 'fee', fee, 'total', total, 'friction_pct', friction, 'counterparty', counterparty);
end; $$;
