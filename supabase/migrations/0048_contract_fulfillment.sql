-- Contract fulfillment: atomically settle promised assets (Coins, shares,
-- artifacts) both ways so accepted contracts can complete instead of always
-- breaching, and artifacts become tradable between players.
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
    select shares into available from shareholdings where holder_id = p_from and stock_player_id = stock_id for update;
    if coalesce(available,0) < amount then raise exception 'A contract party cannot cover the promised shares'; end if;
    update shareholdings set shares = shares - amount::integer where holder_id = p_from and stock_player_id = stock_id;
    delete from shareholdings where holder_id = p_from and stock_player_id = stock_id and shares <= 0;
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price)
      values(p_to,stock_id,amount::integer,coalesce((select price from stocks where player_id = stock_id),100))
      on conflict(holder_id,stock_player_id) do update set shares = shareholdings.shares + excluded.shares;
  elsif item_type = 'artifact' then
    artifact_id := nullif(p_item->>'artifact_id','')::uuid;
    if not exists(select 1 from player_artifacts where id = artifact_id and player_id = p_from and used_at is null and expires_at > now()) then raise exception 'A contract party cannot cover the promised artifact'; end if;
    update player_artifacts set player_id = p_to where id = artifact_id;
  end if;
end; $$;

create or replace function fulfill_contract(p_contract uuid, p_player uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare contract_row trade_contracts; item jsonb; season_week integer;
begin
  select * into contract_row from trade_contracts where id = p_contract and status = 'accepted' and fulfilled_at is null for update;
  if contract_row.id is null then raise exception 'Contract is not open for fulfillment'; end if;
  if p_player not in (contract_row.offerer_id, contract_row.recipient_id) then raise exception 'Only a contract party can fulfill it'; end if;
  for item in select * from jsonb_array_elements(coalesce(contract_row.contract_json->'gives','[]'::jsonb)) loop
    perform transfer_contract_item(contract_row.offerer_id, contract_row.recipient_id, item);
  end loop;
  for item in select * from jsonb_array_elements(coalesce(contract_row.contract_json->'receives','[]'::jsonb)) loop
    perform transfer_contract_item(contract_row.recipient_id, contract_row.offerer_id, item);
  end loop;
  update trade_contracts set status = 'fulfilled', fulfilled_at = now() where id = p_contract;
  select current_week into season_week from season_config where id = 1;
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
    values('contract_fulfilled',contract_row.offerer_id,contract_row.recipient_id,jsonb_build_object('title','Contract fulfilled','detail','Both sides of an accepted contract settled','contract_id',p_contract),coalesce(season_week,0),true);
  return jsonb_build_object('contract_id',p_contract,'status','fulfilled');
end; $$;
