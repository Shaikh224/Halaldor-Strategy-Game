insert into action_costs(action_key,ap_cost,requires_flag) values('counter_contract',1,null) on conflict(action_key) do update set ap_cost=excluded.ap_cost, active=true;
create or replace function assert_contract_assets(p_player uuid, p_terms jsonb) returns void
language plpgsql security definer set search_path = public as $fn$
declare item jsonb; item_type text; amount numeric; stock_id uuid; artifact_id uuid; available numeric;
begin
  for item in select * from jsonb_array_elements(coalesce(p_terms,'[]'::jsonb)) loop
    item_type := item->>'type'; amount := greatest(0, coalesce((item->>'amount')::numeric,0));
    if item_type = 'coins' then
      select coins into available from players where id = p_player for update;
      if coalesce(available,0) < amount then raise exception 'A contract party cannot cover the promised Coins'; end if;
    elsif item_type = 'shares' then
      stock_id := nullif(coalesce(item->>'player_id',item->>'stock_player_id'),'')::uuid;
      select coalesce(shares,0) into available from shareholdings where holder_id = p_player and stock_player_id = stock_id;
      if coalesce(available,0) < amount then raise exception 'A contract party cannot cover the promised shares'; end if;
    elsif item_type = 'artifact' then
      artifact_id := nullif(item->>'artifact_id','')::uuid;
      if not exists(select 1 from player_artifacts where id = artifact_id and player_id = p_player and used_at is null and expires_at > now()) then raise exception 'A contract party cannot cover the promised artifact'; end if;
    end if;
  end loop;
end;
$fn$;

create or replace function propose_contract(p_offerer uuid, p_recipient uuid, p_contract_json jsonb, p_message text default null, p_deadline timestamptz default now() + interval '48 hours') returns uuid
language plpgsql security definer set search_path = public as $fn$
declare contract_id uuid;
begin
  if p_recipient is null or p_recipient = p_offerer then raise exception 'Choose another player'; end if;
  if p_deadline <= now() then raise exception 'Contract deadline must be in the future'; end if;
  perform assert_contract_assets(p_offerer, p_contract_json->'gives');
  insert into trade_contracts(offerer_id,recipient_id,contract_json,message,deadline,status)
    values(p_offerer,p_recipient,coalesce(p_contract_json,'{}'::jsonb),p_message,p_deadline,'pending') returning id into contract_id;
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
    values('contract_proposed',p_offerer,p_recipient,jsonb_build_object('title','Contract proposed','detail','A new contract is waiting in the Inbox','contract_id',contract_id),coalesce((select current_week from season_config where id=1),0),false);
  return contract_id;
end;
$fn$;

create or replace function respond_contract(p_contract uuid, p_player uuid, p_response text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare contract_row trade_contracts;
begin
  select * into contract_row from trade_contracts where id = p_contract and recipient_id = p_player and status = 'pending' for update;
  if contract_row.id is null then raise exception 'Contract is unavailable'; end if;
  if p_response = 'accept' then
    perform assert_contract_assets(contract_row.offerer_id, contract_row.contract_json->'gives');
    perform assert_contract_assets(contract_row.recipient_id, contract_row.contract_json->'receives');
    update trade_contracts set status = 'accepted', responded_at = now() where id = p_contract;
  elsif p_response = 'reject' then
    update trade_contracts set status = 'rejected', responded_at = now() where id = p_contract;
  else raise exception 'Unsupported contract response'; end if;
  return jsonb_build_object('contract_id',p_contract,'status',case when p_response='accept' then 'accepted' else 'rejected' end);
end;
$fn$;

create or replace function counter_contract(p_contract uuid, p_player uuid, p_contract_json jsonb, p_message text default null, p_deadline timestamptz default now() + interval '48 hours') returns uuid
language plpgsql security definer set search_path = public as $fn$
declare original trade_contracts; counter_id uuid;
begin
  select * into original from trade_contracts where id = p_contract and recipient_id = p_player and status = 'pending' for update;
  if original.id is null then raise exception 'Contract is unavailable'; end if;
  perform assert_contract_assets(p_player, p_contract_json->'gives');
  update trade_contracts set status = 'countered', responded_at = now() where id = p_contract;
  insert into trade_contracts(offerer_id,recipient_id,contract_json,message,deadline,status,countered_by)
    values(p_player,original.offerer_id,coalesce(p_contract_json,'{}'::jsonb),p_message,p_deadline,'pending',null) returning id into counter_id;
  update trade_contracts set countered_by = counter_id where id = p_contract;
  return counter_id;
end;
$fn$;

create or replace function accept_contract(p_contract uuid, p_player uuid) returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  return respond_contract(p_contract,p_player,'accept');
end;
$fn$;