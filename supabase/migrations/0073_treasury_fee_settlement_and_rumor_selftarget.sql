-- Two real fixes found while explaining the market to players:
--
-- 1. execute_trade computed a friction fee but never settled it anywhere:
--    the payer's side reflected it, the counterparty's side never did, so
--    positive fees (rank 1-2 tax) silently destroyed Coins and negative fees
--    (rank 7-8 discount) silently minted them, on every single trade. The fee
--    now settles against the Treasury both ways, floored so a discount can
--    never push Treasury negative before enough tax revenue has accumulated
--    to fund it.
--
-- 2. publish_rumor never blocked p_target = p_publisher, unlike every other
--    self-targeting action in the game (contracts, investigations, bounties,
--    syndicate invites, council laws). A player could publish a mundane,
--    guaranteed-true claim about their own verified activity and collect the
--    true-rumor Credibility bonus and price bump for free. Blocked now.

create or replace function execute_trade(p_trader uuid, p_stock_player uuid, p_side text, p_shares integer default 1) returns jsonb
language plpgsql security definer set search_path = public as $$
declare stock_row stocks; counterparty uuid; trade_price numeric; friction numeric; extra_fee numeric := 0; artifact_discount numeric := 0; discount_row modifiers; gross numeric; fee numeric; total numeric; trader_holding shareholdings; windfall modifiers; impact numeric; direction numeric; frozen boolean; treasury_room numeric; treasury_delta numeric;
begin
  if p_shares < 1 or p_shares > 1000 then raise exception 'Invalid share quantity'; end if;
  if p_side not in ('buy','sell') then raise exception 'Invalid trade side'; end if;
  if p_trader = p_stock_player then raise exception 'You cannot trade your own stock'; end if;
  if exists(select 1 from players where id=p_trader and (npc_mode or is_bankrupt)) then raise exception 'NPC or bankrupt players cannot trade'; end if;
  if law_modifier(p_trader,'trade') then raise exception 'A temporary law blocks trading'; end if;
  select * into stock_row from stocks where player_id=p_stock_player for update;
  if stock_row.player_id is null then raise exception 'Stock unavailable'; end if;
  select coalesce((select calculate_friction(rank) from index_snapshots where player_id=p_trader order by day desc limit 1),0) into friction;
  if shared_secret_syndicate(p_trader, p_stock_player) then friction := 0; end if;
  select * into windfall from modifiers where target_type='player' and target_id=p_trader and expires_at>now() and (value_json->>'trade_fee_pct') is not null order by applied_at limit 1 for update;
  if windfall.id is not null and coalesce((windfall.value_json->>'trade_count')::integer,0) > 0 then extra_fee := coalesce((windfall.value_json->>'trade_fee_pct')::numeric,0); end if;
  select * into discount_row from modifiers where target_type='player' and target_id=p_trader and modifier_type='artifact_effect' and expires_at>now() and (value_json->>'fee_discount') is not null order by applied_at limit 1 for update;
  if discount_row.id is not null then artifact_discount := coalesce((discount_row.value_json->>'fee_discount')::numeric,0); delete from modifiers where id=discount_row.id; end if;
  trade_price := stock_row.price; gross := trade_price * p_shares; fee := round(gross * (friction + extra_fee - artifact_discount) / 100,2);

  -- The fee must settle against the Treasury, not vanish or get minted. A
  -- discount (negative fee) can only be funded up to what Treasury actually
  -- holds; a tax (positive fee) always fully lands in Treasury.
  select balance into treasury_room from treasury where id=1 for update;
  if fee < 0 then treasury_delta := greatest(fee, -coalesce(treasury_room,0)); else treasury_delta := fee; end if;

  select * into trader_holding from shareholdings where holder_id=p_trader and stock_player_id=p_stock_player for update;
  if p_side='buy' then
    total := round(gross + treasury_delta,2);
    select holder_id into counterparty from shareholdings where stock_player_id=p_stock_player and holder_id<>p_trader and shares>=p_shares order by shares desc limit 1 for update;
    if counterparty is null then raise exception 'No player is offering that many shares'; end if;
    if (select coins from players where id=p_trader for update) < total then raise exception 'Not enough Coins'; end if;
    update players set coins=coins-total where id=p_trader; update players set coins=coins+gross where id=counterparty;
    perform decrement_holding(counterparty, p_stock_player, p_shares);
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price) values(p_trader,p_stock_player,p_shares,trade_price)
      on conflict(holder_id,stock_player_id) do update set shares=shareholdings.shares+excluded.shares,avg_buy_price=round(((shareholdings.avg_buy_price*shareholdings.shares)+(excluded.avg_buy_price*excluded.shares))/(shareholdings.shares+excluded.shares),2);
    direction := 1;
  else
    total := round(gross-treasury_delta,2);
    if trader_holding.id is null or trader_holding.shares<p_shares then raise exception 'Not enough shares'; end if;
    counterparty := p_stock_player; update players set coins=coins+total where id=p_trader; update players set coins=coins-gross where id=counterparty;
    perform decrement_holding(p_trader, p_stock_player, p_shares);
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price) values(counterparty,p_stock_player,p_shares,trade_price)
      on conflict(holder_id,stock_player_id) do update set shares=shareholdings.shares+excluded.shares;
    direction := -1;
  end if;
  update treasury set balance=balance+treasury_delta, updated_at=now() where id=1;
  select exists(select 1 from modifiers where target_type='player' and target_id=p_stock_player and expires_at>now() and (value_json->>'price_freeze')::boolean) into frozen;
  select coalesce((value #>> '{}')::numeric,0.002) into impact from game_config where key='market_volume_price_impact';
  update stocks set volume_24h=volume_24h+p_shares, previous_close=trade_price, price=case when frozen then trade_price else round(greatest(1,trade_price*(1 + direction * least(0.10, impact*p_shares))),2) end, updated_at=now() where player_id=p_stock_player;
  if windfall.id is not null then
    if coalesce((windfall.value_json->>'trade_count')::integer,0) <= 1 then delete from modifiers where id=windfall.id;
    else update modifiers set value_json=value_json || jsonb_build_object('trade_count',(windfall.value_json->>'trade_count')::integer-1) where id=windfall.id; end if;
  end if;
  return jsonb_build_object('price',trade_price,'gross',gross,'fee',treasury_delta,'total',total,'friction_pct',friction+extra_fee-artifact_discount,'counterparty',counterparty,'price_frozen',frozen);
end; $$;

-- Keep the pre-trade quote consistent with what execute_trade will actually
-- charge: a discount can only be as generous as Treasury can currently fund.
create or replace function market_trade_quote(p_stock_player uuid, p_shares integer default 1)
returns table(price numeric, fee_pct numeric, gross numeric, buy_total numeric, sell_total numeric, owned_shares integer, available_to_buy integer, issuer_can_buy boolean, price_frozen boolean, next_buy_price numeric, next_sell_price numeric)
language plpgsql security definer set search_path to 'public' as $function$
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
  raw_fee numeric := 0;
  treasury_room numeric := 0;
begin
  if current_player is null then raise exception 'Authentication required'; end if;
  if p_shares < 1 or p_shares > 1000 then raise exception 'Invalid share quantity'; end if;
  select * into stock_row from stocks where player_id = p_stock_player;
  if stock_row.player_id is null then raise exception 'Stock unavailable'; end if;
  select coalesce((select calculate_friction(rank) from index_snapshots where player_id = current_player order by day desc limit 1), 0) into friction;
  if shared_secret_syndicate(current_player, p_stock_player) then friction := 0; end if;
  select coalesce((value_json->>'trade_fee_pct')::numeric, 0) into extra_fee
  from modifiers where target_type = 'player' and target_id = current_player and expires_at > now() and (value_json->>'trade_fee_pct') is not null order by applied_at limit 1;
  select coalesce((value_json->>'fee_discount')::numeric, 0) into artifact_discount
  from modifiers where target_type = 'player' and target_id = current_player and modifier_type = 'artifact_effect' and expires_at > now() and (value_json->>'fee_discount') is not null order by applied_at limit 1;
  select coalesce(shares, 0) into current_holding from shareholdings where holder_id = current_player and stock_player_id = p_stock_player;
  select coalesce(max(shares), 0) into market_supply from shareholdings where stock_player_id = p_stock_player and holder_id <> current_player;
  select coins >= stock_row.price * p_shares into issuer_has_funds from players where id = p_stock_player;
  select exists(select 1 from modifiers where target_type = 'player' and target_id = p_stock_player and expires_at > now() and (value_json->>'price_freeze')::boolean) into frozen;
  select coalesce((value #>> '{}')::numeric, 0.002) into impact from game_config where key = 'market_volume_price_impact';
  quoted_gross := stock_row.price * p_shares;
  raw_fee := round(quoted_gross * (friction + coalesce(extra_fee, 0) - coalesce(artifact_discount, 0)) / 100, 2);
  select balance into treasury_room from treasury where id = 1;
  effective_fee := case when raw_fee < 0 then greatest(raw_fee, -coalesce(treasury_room, 0)) else raw_fee end;
  return query select
    stock_row.price, round(effective_fee / quoted_gross * 100, 2), quoted_gross,
    round(quoted_gross + effective_fee, 2),
    round(quoted_gross - effective_fee, 2),
    current_holding, market_supply, coalesce(issuer_has_funds, false), frozen,
    case when frozen then stock_row.price else round(greatest(1, stock_row.price * (1 + least(0.10, impact * p_shares))), 2) end,
    case when frozen then stock_row.price else round(greatest(1, stock_row.price * (1 - least(0.10, impact * p_shares))), 2) end;
end; $function$;

create or replace function publish_rumor(p_publisher uuid, p_target uuid, p_content text, p_evidence_level text default 'low', p_anonymous boolean default false, p_source text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare delay_hours integer; anon_fee integer; available integer; season_week integer; new_id uuid; serum boolean;
begin
  if p_target is not null and p_target = p_publisher then raise exception 'You cannot publish a rumor about yourself'; end if;
  if law_modifier(p_publisher,'publish_rumor') then raise exception 'A temporary law blocks rumor publishing'; end if;
  if p_evidence_level not in ('low','medium','high') then raise exception 'claimed_evidence_level must be low, medium, or high'; end if;
  if length(trim(coalesce(p_content,''))) < 3 then raise exception 'Rumor content is required'; end if;
  select coalesce((value #>> '{}')::integer, case p_evidence_level when 'high' then 72 when 'medium' then 60 else 48 end)
    into delay_hours from game_config where key = 'rumor_resolution_hours_' || p_evidence_level;
  select current_week into season_week from season_config where id=1;
  if p_anonymous then
    select coalesce((value #>> '{}')::integer,25) into anon_fee from game_config where key='rumor_anonymous_fee';
    select coins into available from players where id=p_publisher for update;
    if coalesce(available,0) < anon_fee then raise exception 'Not enough Coins for an anonymous rumor'; end if;
    update players set coins=coins-anon_fee where id=p_publisher;
  end if;
  select exists(select 1 from modifiers where target_type='player' and target_id=p_publisher and modifier_type in ('law','council_law') and expires_at>now() and coalesce((value_json->>'truthful_next_rumor')::boolean,false)) into serum;
  insert into rumors(publisher_id,target_id,content,claimed_evidence_level,is_anonymous,source,resolves_at,week)
    values(p_publisher,p_target,trim(p_content),p_evidence_level,p_anonymous,p_source,case when serum then now() else now()+make_interval(hours=>coalesce(delay_hours,48)) end,coalesce(season_week,0))
    returning id into new_id;
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
    values('rumor_published',case when p_anonymous then null else p_publisher end,p_target,jsonb_build_object('title',case when p_anonymous then 'An anonymous rumor hit the wire' else 'A rumor hit the wire' end,'detail','Resolution is delayed while the claim is checked','rumor_id',new_id),coalesce(season_week,0),true);
  return new_id;
end; $$;
