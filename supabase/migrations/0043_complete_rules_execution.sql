-- Complete execution rules: AP rollback, configurable market settlement, and executable law effects.
insert into game_config(key,value,description) values
 ('market_volume_price_impact','0.002','Fractional price movement per traded share; applied by trade direction.'),
 ('rumor_resolution_hours_low','48','Low-confidence rumor resolution delay.'),
 ('rumor_resolution_hours_medium','60','Medium-confidence rumor resolution delay.'),
 ('rumor_resolution_hours_high','72','High-confidence rumor resolution delay.'),
 ('rumor_anonymous_fee','25','Additional Coins cost for anonymous rumors.'),
 ('investigation_min_evidence','1','Minimum Evidence required for an investigation.')
on conflict(key) do nothing;

create or replace function refund_action_points(p_player uuid, p_action text) returns integer
language plpgsql security definer set search_path = public as $$
declare cost integer; allowance integer; remaining integer;
begin
  select ap_cost into cost from action_costs where action_key = p_action and active;
  if cost is null then return 0; end if;
  select coalesce((value #>> '{}')::integer,8) into allowance from game_config where key='ap_daily_allowance';
  update players set ap_remaining_today = least(allowance, ap_remaining_today + cost) where id=p_player returning ap_remaining_today into remaining;
  return coalesce(remaining,0);
end; $$;

create or replace function calculate_friction(p_rank integer) returns numeric
language sql stable security definer set search_path = public as $$
  select case when p_rank <= 2 then coalesce((select (value->>'rank_1_2')::numeric from game_config where key='friction_curve'),3)
    when p_rank <= 4 then coalesce((select (value->>'rank_3_4')::numeric from game_config where key='friction_curve'),1.5)
    when p_rank <= 6 then coalesce((select (value->>'rank_5_6')::numeric from game_config where key='friction_curve'),0)
    else coalesce((select (value->>'rank_7_8')::numeric from game_config where key='friction_curve'),-1) end;
$$;

create or replace function execute_trade(p_trader uuid, p_stock_player uuid, p_side text, p_shares integer default 1) returns jsonb
language plpgsql security definer set search_path = public as $$
declare stock_row stocks; counterparty uuid; price numeric; friction numeric; extra_fee numeric := 0; gross numeric; fee numeric; total numeric; trader_holding shareholdings; windfall modifiers; impact numeric; direction numeric; frozen boolean;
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
  price := stock_row.price; gross := price * p_shares; fee := round(gross * (friction + extra_fee) / 100,2); total := round(gross + fee,2);
  select * into trader_holding from shareholdings where holder_id=p_trader and stock_player_id=p_stock_player for update;
  if p_side='buy' then
    select holder_id into counterparty from shareholdings where stock_player_id=p_stock_player and holder_id<>p_trader and shares>=p_shares order by shares desc limit 1 for update;
    if counterparty is null then raise exception 'No player is offering that many shares'; end if;
    if (select coins from players where id=p_trader for update) < total then raise exception 'Not enough Coins'; end if;
    update players set coins=coins-total where id=p_trader; update players set coins=coins+gross where id=counterparty;
    update shareholdings set shares=shares-p_shares where holder_id=counterparty and stock_player_id=p_stock_player;
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price) values(p_trader,p_stock_player,p_shares,price)
      on conflict(holder_id,stock_player_id) do update set shares=shareholdings.shares+excluded.shares,avg_buy_price=round(((shareholdings.avg_buy_price*shareholdings.shares)+(excluded.avg_buy_price*excluded.shares))/(shareholdings.shares+excluded.shares),2);
    direction := 1;
  else
    if trader_holding.id is null or trader_holding.shares<p_shares then raise exception 'Not enough shares'; end if;
    counterparty := p_stock_player; update players set coins=coins+total where id=p_trader; update players set coins=coins-gross where id=counterparty;
    update shareholdings set shares=shares-p_shares where holder_id=p_trader and stock_player_id=p_stock_player;
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price) values(counterparty,p_stock_player,p_shares,price)
      on conflict(holder_id,stock_player_id) do update set shares=shareholdings.shares+excluded.shares;
    direction := -1;
  end if;
  select exists(select 1 from modifiers where target_type='player' and target_id=p_stock_player and expires_at>now() and (value_json->>'price_freeze')::boolean) into frozen;
  select coalesce((value #>> '{}')::numeric,0.002) into impact from game_config where key='market_volume_price_impact';
  update stocks set volume_24h=volume_24h+p_shares, previous_close=price, price=case when frozen then price else round(greatest(1,price*(1 + direction * least(0.10, impact*p_shares))),2) end, updated_at=now() where player_id=p_stock_player;
  if windfall.id is not null then
    if coalesce((windfall.value_json->>'trade_count')::integer,0) <= 1 then delete from modifiers where id=windfall.id;
    else update modifiers set value_json=value_json || jsonb_build_object('trade_count',(windfall.value_json->>'trade_count')::integer-1) where id=windfall.id; end if;
  end if;
  return jsonb_build_object('price',price,'gross',gross,'fee',fee,'total',total,'friction_pct',friction+extra_fee,'counterparty',counterparty,'price_frozen',frozen);
end; $$;

create or replace function apply_council_law_effect(p_law_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare law council_laws; definition law_definitions; target players; pct numeric; amount numeric; intelligence uuid; current_week integer;
begin
  select * into law from council_laws where id=p_law_id; if law.id is null then raise exception 'Law not found'; end if;
  select * into definition from law_definitions where law_key=law.law_key;
  select current_week into current_week from season_config where id=1;
  if law.target_id is not null then select * into target from players where id=law.target_id for update; end if;
  if law.law_key='stimulus_package' and target.id is not null then update players set influence=influence+3,evidence=evidence+2 where id=target.id;
  elsif law.law_key='seizure' and target.id is not null then pct:=coalesce((definition.effect_json->>'coins_pct')::numeric,5); amount:=floor(greatest(target.coins,0)*pct/100); update players set coins=coins-amount where id=target.id; update treasury set balance=balance+amount,updated_at=now() where id=1;
  elsif law.law_key='public_records_act' and target.id is not null then update game_events set visible_publicly=true where actor_id=target.id and event_type='trade' and id in (select id from game_events where actor_id=target.id and event_type='trade' order by created_at desc limit 5);
  elsif law.law_key='order_investigation' and target.id is not null then select holder_id into intelligence from institution_terms where week=current_week and institution='intelligence'; if intelligence is not null and not exists(select 1 from institution_actions ia join institution_terms it on it.id=ia.institution_term_id where it.week=current_week and it.institution='intelligence') then insert into investigations(investigator_id,target_id,investigation_type,evidence_spent,week_opened) values(intelligence,target.id,'ordered_by_council',0,current_week); end if;
  elsif law.law_key='pardon' and target.id is not null then delete from modifiers where target_type='player' and target_id=target.id and modifier_type in ('law','council_law');
  end if;
  insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values(case when law.target_id is null then 'global' else 'player' end,law.target_id,'council_law',definition.effect_json,'council_law',coalesce(law.expires_at,now()+interval '1 minute'));
  return jsonb_build_object('law_id',p_law_id,'law_key',law.law_key,'applied',true);
end; $$;
create or replace function cosign_council_law(p_law_id uuid,p_actor uuid) returns jsonb
language plpgsql security definer set search_path=public as $$
declare law council_laws; definition law_definitions; expires timestamptz; vote_id uuid;
begin
 select * into law from council_laws where id=p_law_id and status='proposed' for update; if law.id is null then raise exception 'Law proposal unavailable'; end if;
 if law.cosign_deadline<now() then update council_laws set status='lapsed' where id=p_law_id; raise exception 'Law proposal expired'; end if;
 if exists(select 1 from players where id=p_actor and (is_bankrupt or npc_mode)) then raise exception 'NPC or bankrupt players cannot co-sign Laws'; end if;
 if law_modifier(p_actor,'cosign_law') then raise exception 'Jailed players cannot co-sign Laws'; end if;
 if not exists(select 1 from council_terms where week=law.week and holder_id=p_actor and holder_id<>law.proposed_by) then raise exception 'Only the other Council member can co-sign'; end if;
 select * into definition from law_definitions where law_key=law.law_key; expires:=case when definition.default_duration_hours is null then null else now()+make_interval(hours=>definition.default_duration_hours) end;
 if definition.requires_community_vote then
   insert into votes(vote_type,title,description,proposed_by,week,closes_at,metadata) values('martial_law',definition.name,definition.description,law.proposed_by,law.week,now()+interval '6 hours',jsonb_build_object('law_id',p_law_id)) returning id into vote_id;
   update council_laws set cosigned_by=p_actor,community_vote_id=vote_id,status='pending_vote',expires_at=expires where id=p_law_id;
   return jsonb_build_object('law_id',p_law_id,'status','pending_vote','vote_id',vote_id);
 end if;
 update council_laws set cosigned_by=p_actor,status='enacted',enacted_at=now(),expires_at=expires where id=p_law_id;
 perform apply_council_law_effect(p_law_id);
 insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('law_enacted',p_actor,law.target_id,jsonb_build_object('title',definition.name || ' enacted','detail',definition.description,'law_key',law.law_key),law.week,true);
 return jsonb_build_object('law_id',p_law_id,'status','enacted');
end; $$;

create or replace function apply_martial_law_result(p_law_id uuid,p_week integer,p_approvals integer) returns void
language plpgsql security definer set search_path=public as $$
begin
 if p_approvals >= 5 then
   update council_laws set status='enacted',enacted_at=now(),expires_at=now()+interval '24 hours' where id=p_law_id and status='pending_vote';
   perform apply_council_law_effect(p_law_id);
 else
   update council_laws set status='vetoed_by_community_vote' where id=p_law_id and status='pending_vote';
 end if;
 insert into game_events(event_type,metadata,week,visible_publicly) values(case when p_approvals>=5 then 'law_enacted' else 'law_vetoed' end,jsonb_build_object('title',case when p_approvals>=5 then 'Martial Law enacted' else 'Martial Law rejected' end,'law_id',p_law_id,'approvals',p_approvals),p_week,true);
end; $$;
create or replace function resolve_due_community_votes() returns integer
language plpgsql security definer set search_path=public as $$
declare vote_row votes; approvals integer; law_id uuid; resolved_count integer:=0; passed boolean;
begin
 for vote_row in select * from votes where result is null and closes_at<=now() for update loop
   select count(*) filter(where choice='approve')::integer into approvals from vote_ballots where vote_id=vote_row.id;
   passed:=approvals>=5;
   update votes set result=case when passed then 'approved' else 'rejected' end where id=vote_row.id;
   if vote_row.vote_type='no_confidence' then perform resolve_vonc_vote(vote_row.id,passed,approvals);
   elsif vote_row.vote_type='martial_law' then law_id:=nullif(vote_row.metadata->>'law_id','')::uuid; if law_id is not null then perform apply_martial_law_result(law_id,vote_row.week,approvals); end if;
   end if;
   resolved_count:=resolved_count+1;
 end loop;
 return resolved_count;
end; $$;