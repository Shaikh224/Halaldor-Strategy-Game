create or replace function increment_credibility(p_player uuid, p_delta integer) returns void language sql security definer set search_path = public as $$ update players set credibility = greatest(0, credibility + p_delta) where id = p_player $$;

create or replace function accept_contract(p_contract uuid, p_player uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare contract_row trade_contracts;
begin
  select * into contract_row from trade_contracts where id = p_contract and recipient_id = p_player and status = 'pending' for update;
  if contract_row.id is null then raise exception 'Contract is unavailable'; end if;
  update trade_contracts set status = 'accepted', responded_at = now() where id = p_contract;
  insert into game_events(event_type, actor_id, target_id, metadata, week, visible_publicly) values('contract_accepted', p_player, contract_row.offerer_id, jsonb_build_object('title','Contract accepted','detail','A contract entered its fulfillment window'), 1, true);
  return jsonb_build_object('accepted', true, 'contract_id', p_contract);
end; $$;
