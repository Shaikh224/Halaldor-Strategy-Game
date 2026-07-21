-- Selling or transferring an entire holding previously violated the
-- shareholdings shares>0 check constraint and failed the trade. Decrements now
-- delete the row when it would reach zero.
create or replace function decrement_holding(p_holder uuid, p_stock uuid, p_shares integer) returns void
language plpgsql security definer set search_path = public as $$
declare current_shares integer;
begin
  select shares into current_shares from shareholdings where holder_id=p_holder and stock_player_id=p_stock for update;
  if coalesce(current_shares,0) < p_shares then raise exception 'Not enough shares'; end if;
  if current_shares = p_shares then delete from shareholdings where holder_id=p_holder and stock_player_id=p_stock;
  else update shareholdings set shares=shares-p_shares where holder_id=p_holder and stock_player_id=p_stock; end if;
end; $$;

create or replace function execute_trade(p_trader uuid, p_stock_player uuid, p_side text, p_shares integer default 1) returns jsonb
language plpgsql security definer set search_path = public as $$
declare stock_row stocks; counterparty uuid; trade_price numeric; friction numeric; extra_fee numeric := 0; artifact_discount numeric := 0; discount_row modifiers; gross numeric; fee numeric; total numeric; trader_holding shareholdings; windfall modifiers; impact numeric; direction numeric; frozen boolean;
begin
  if p_shares < 1 or p_shares > 1000 then raise exception 'Invalid share quantity'; end if;
  if p_side not in ('buy','sell') then raise exception 'Invalid trade side'; end if;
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
    total := round(gross - fee,2);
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

create or replace function transfer_contract_item(p_from uuid, p_to uuid, p_item jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare item_type text; amount numeric; stock_id uuid; artifact_id uuid; available numeric;
begin
  item_type := p_item->>'type'; amount := greatest(0, coalesce((p_item->>'amount')::numeric,0));
  if item_type = 'coins' and amount > 0 then
    select coins into available from players where id = p_from for update;
    if coalesce(available,0) < amount then raise exception 'A contract party cannot cover the promised Coins'; end if;
    update players set coins = coins - amount where id = p_from;
    update players set coins = coins + amount where id = p_to;
  elsif item_type = 'shares' and amount > 0 then
    stock_id := nullif(coalesce(p_item->>'player_id',p_item->>'stock_player_id'),'')::uuid;
    perform decrement_holding(p_from, stock_id, amount::integer);
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price)
      values(p_to,stock_id,amount::integer,coalesce((select price from stocks where player_id = stock_id),100))
      on conflict(holder_id,stock_player_id) do update set shares = shareholdings.shares + excluded.shares;
  elsif item_type = 'artifact' then
    artifact_id := nullif(p_item->>'artifact_id','')::uuid;
    if not exists(select 1 from player_artifacts where id = artifact_id and player_id = p_from and used_at is null and expires_at > now()) then raise exception 'A contract party cannot cover the promised artifact'; end if;
    update player_artifacts set player_id = p_to where id = artifact_id;
  end if;
end; $$;

-- Association indicators honor their feature flag.
create or replace function update_association_indicators() returns integer
language plpgsql security definer set search_path = public as $fn$
declare changed integer := 0; pair record; a uuid; b uuid;
begin
  if not exists(select 1 from feature_flags where key='association_indicators' and enabled) then return 0; end if;
  for pair in select actor_id, target_id from game_events where actor_id is not null and target_id is not null and created_at > now() - interval '24 hours' and actor_id <> target_id loop
    a := least(pair.actor_id,pair.target_id); b := greatest(pair.actor_id,pair.target_id);
    insert into association_pairs(player_a_id,player_b_id,cooperation_count,diminishing_multiplier,last_cooperated_at)
      values(a,b,1,1,now()) on conflict(player_a_id,player_b_id) do update set cooperation_count=association_pairs.cooperation_count+1, diminishing_multiplier=greatest(0.4,association_pairs.diminishing_multiplier-0.05), last_cooperated_at=now();
    changed := changed + 1;
  end loop;
  return changed;
end;
$fn$;
