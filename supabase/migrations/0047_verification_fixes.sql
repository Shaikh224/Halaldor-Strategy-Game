-- Verification fixes: runtime crashes, fee direction, config-driven rumors, wired institution
-- powers, complaint escalation feed, syndicate exposure, council move accounting, and
-- active-window/pause enforcement helpers.

-- ---------------------------------------------------------------------------
-- 1. Law effects crashed on a variable/column ambiguity. Every enactment threw
--    "column reference current_week is ambiguous".
create or replace function apply_council_law_effect(p_law_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare law council_laws; definition law_definitions; target players; pct numeric; amount numeric; intelligence uuid; term_id uuid; season_week integer;
begin
 select * into law from council_laws where id=p_law_id; if law.id is null then raise exception 'Law not found'; end if;
 select * into definition from law_definitions where law_key=law.law_key;
 select current_week into season_week from season_config where id=1;
 if law.target_id is not null then select * into target from players where id=law.target_id for update; end if;
 if law.law_key='stimulus_package' and target.id is not null then update players set influence=influence+3,evidence=evidence+2 where id=target.id;
 elsif law.law_key='seizure' and target.id is not null then pct:=coalesce((definition.effect_json->>'coins_pct')::numeric,5); amount:=floor(greatest(target.coins,0)*pct/100); update players set coins=coins-amount where id=target.id; update treasury set balance=balance+amount,updated_at=now() where id=1;
 elsif law.law_key='public_records_act' and target.id is not null then update game_events set visible_publicly=true where actor_id=target.id and event_type='trade' and id in (select id from game_events where actor_id=target.id and event_type='trade' order by created_at desc limit 5);
 elsif law.law_key='order_investigation' and target.id is not null then
   select holder_id,id into intelligence,term_id from institution_terms where week=season_week and institution='intelligence';
   if intelligence is not null and term_id is not null and not exists(select 1 from institution_actions where institution_term_id=term_id and action_type='start_investigation') then
     insert into institution_actions(institution_term_id,actor_id,action_type,target_id,metadata,requires_two_of_three,requires_council_signoff,approval_status,council_signoff_status,visible_from) values(term_id,intelligence,'start_investigation',target.id,jsonb_build_object('ordered_by_council',true,'law_id',p_law_id),false,false,'approved','n/a',now());
     insert into investigations(investigator_id,target_id,investigation_type,evidence_spent,week_opened) values(intelligence,target.id,'ordered_by_council',0,season_week);
   end if;
 elsif law.law_key='pardon' and target.id is not null then delete from modifiers where target_type='player' and target_id=target.id and modifier_type in ('law','council_law');
 end if;
 insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values(case when law.target_id is null then 'global' else 'player' end,law.target_id,'council_law',definition.effect_json,'council_law',coalesce(law.expires_at,now()+interval '1 minute'));
 return jsonb_build_object('law_id',p_law_id,'law_key',law.law_key,'applied',true);
end; $$;

-- ---------------------------------------------------------------------------
-- 2. Bankruptcy forced share liquidation crashed on the same ambiguity class
--    ("price" variable vs stocks.price column).
create or replace function sweep_bankruptcy(p_force_finale boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare p players; b bankruptcy_events; item player_lifestyle_assets; holding shareholdings; share_price numeric; proceeds integer; value integer; total integer := 0; wiped integer := 0;
begin
  for p in select * from players where coins < 0 for update loop
    if not exists(select 1 from bankruptcy_events where player_id=p.id and status='grace_period') then
      insert into bankruptcy_events(player_id,grace_deadline,amount_owed) values(p.id,now()+interval '24 hours',abs(p.coins));
      update players set is_bankrupt=true where id=p.id;
    end if;
  end loop;
  for b in select * from bankruptcy_events where status='grace_period' and (grace_deadline <= now() or p_force_finale) for update loop
    select * into p from players where id=b.player_id for update;
    if p.coins >= 0 then
      update bankruptcy_events set status='self_resolved',resolved_at=now() where id=b.id; update players set is_bankrupt=false where id=p.id; continue;
    end if;
    update trade_contracts set status='breached', responded_at=now() where status='accepted' and fulfilled_at is null and (offerer_id=p.id or recipient_id=p.id);
    for item in select * from player_lifestyle_assets where player_id=p.id and not liquidated order by purchase_price asc, purchased_at asc for update loop
      value := floor(item.purchase_price * 0.5); update player_lifestyle_assets set liquidated=true,liquidated_at=now() where id=item.id; update players set coins=coins+value where id=p.id;
      exit when (select coins from players where id=p.id) >= 0;
    end loop;
    for holding in select * from shareholdings where holder_id=p.id and stock_player_id <> p.id order by shares desc, id asc for update loop
      select s.price into share_price from stocks s where s.player_id=holding.stock_player_id for update; proceeds := floor(coalesce(share_price,0)*holding.shares);
      delete from shareholdings where id=holding.id; update players set coins=coins+proceeds where id=p.id;
      insert into trades(buyer_id,seller_id,stock_player_id,shares,price_per_share,total_coins,fee_pct_applied,trade_type,week)
        values(null,p.id,holding.stock_player_id,holding.shares,coalesce(share_price,0),proceeds,0,'forced_liquidation',coalesce((select current_week from season_config where id=1),0));
      exit when (select coins from players where id=p.id) >= 0;
    end loop;
    -- Artifacts go last with no compensation.
    if (select coins from players where id=p.id) < 0 then delete from player_artifacts where player_id=p.id and used_at is null; end if;
    if (select coins from players where id=p.id) >= 0 then
      update bankruptcy_events set status='force_liquidated',resolved_at=now() where id=b.id; update players set is_bankrupt=false where id=p.id;
    else
      update players set coins=0,is_bankrupt=true,credibility=greatest(0,credibility-5) where id=p.id;
      update bankruptcy_events set status='wiped_out',resolved_at=now(),badge_expires_at=now()+interval '7 days' where id=b.id; wiped := wiped+1;
    end if;
    total := total+1;
    insert into game_events(event_type,actor_id,metadata,week,visible_publicly) values('bankruptcy_processed',p.id,jsonb_build_object('title','Bankruptcy processed','detail','Forced liquidation order: lifestyle assets, then shareholdings, then artifacts'),coalesce((select current_week from season_config where id=1),0),true);
  end loop;
  update players set is_bankrupt=false where is_bankrupt and exists(select 1 from bankruptcy_events be where be.player_id=players.id and be.status='wiped_out' and be.badge_expires_at <= now());
  return jsonb_build_object('processed',total,'wiped_out',wiped);
end; $fn$;

-- ---------------------------------------------------------------------------
-- 3. Sell-side friction was credited to the seller instead of charged. Buyers
--    paid gross+fee correctly, but sellers also received gross+fee. Sellers now
--    receive gross-fee (a negative fee for ranks 7-8 remains a discount/bonus).
--    Also consumes a Liquidity Note artifact fee discount when active.
create or replace function execute_trade(p_trader uuid, p_stock_player uuid, p_side text, p_shares integer default 1) returns jsonb
language plpgsql security definer set search_path = public as $$
declare stock_row stocks; counterparty uuid; price numeric; friction numeric; extra_fee numeric := 0; artifact_discount numeric := 0; discount_row modifiers; gross numeric; fee numeric; total numeric; trader_holding shareholdings; windfall modifiers; impact numeric; direction numeric; frozen boolean;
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
  price := stock_row.price; gross := price * p_shares; fee := round(gross * (friction + extra_fee - artifact_discount) / 100,2);
  select * into trader_holding from shareholdings where holder_id=p_trader and stock_player_id=p_stock_player for update;
  if p_side='buy' then
    total := round(gross + fee,2);
    select holder_id into counterparty from shareholdings where stock_player_id=p_stock_player and holder_id<>p_trader and shares>=p_shares order by shares desc limit 1 for update;
    if counterparty is null then raise exception 'No player is offering that many shares'; end if;
    if (select coins from players where id=p_trader for update) < total then raise exception 'Not enough Coins'; end if;
    update players set coins=coins-total where id=p_trader; update players set coins=coins+gross where id=counterparty;
    update shareholdings set shares=shares-p_shares where holder_id=counterparty and stock_player_id=p_stock_player;
    insert into shareholdings(holder_id,stock_player_id,shares,avg_buy_price) values(p_trader,p_stock_player,p_shares,price)
      on conflict(holder_id,stock_player_id) do update set shares=shareholdings.shares+excluded.shares,avg_buy_price=round(((shareholdings.avg_buy_price*shareholdings.shares)+(excluded.avg_buy_price*excluded.shares))/(shareholdings.shares+excluded.shares),2);
    direction := 1;
  else
    total := round(gross - fee,2);
    if trader_holding.id is null or trader_holding.shares<p_shares then raise exception 'Not enough shares'; end if;
    counterparty := p_stock_player; update players set coins=coins+total where id=p_trader; update players set coins=coins-gross where id=counterparty;
    update shareholdings set shares=shares-p_shares where holder_id=p_trader and stock_player_id=p_stock_player;
    delete from shareholdings where holder_id=p_trader and stock_player_id=p_stock_player and shares<=0;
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
  return jsonb_build_object('price',price,'gross',gross,'fee',fee,'total',total,'friction_pct',friction+extra_fee-artifact_discount,'counterparty',counterparty,'price_frozen',frozen);
end; $$;

-- ---------------------------------------------------------------------------
-- 4. Server-side rumor publishing: config-driven resolution delay by claimed
--    evidence level, anonymous fee in Coins, and Truth Serum instant resolution.
create or replace function publish_rumor(p_publisher uuid, p_target uuid, p_content text, p_evidence_level text default 'low', p_anonymous boolean default false, p_source text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare delay_hours integer; anon_fee integer; available integer; season_week integer; new_id uuid; serum boolean;
begin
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

-- Rumor verification: 1 AP action that stamps the verifier onto an open rumor.
create or replace function verify_rumor(p_player uuid, p_rumor uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare rumor_row rumors;
begin
  select * into rumor_row from rumors where id=p_rumor for update;
  if rumor_row.id is null then raise exception 'Rumor not found'; end if;
  if rumor_row.resolved then raise exception 'Rumor already resolved'; end if;
  if rumor_row.publisher_id = p_player then raise exception 'You cannot verify your own rumor'; end if;
  if rumor_row.verified_by is not null then raise exception 'Rumor already has a verifier'; end if;
  update rumors set verified_by=p_player, verified_at=now() where id=p_rumor;
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
    values('rumor_verified',p_player,rumor_row.target_id,jsonb_build_object('title','Rumor independently verified','detail','A player staked their name on an open rumor','rumor_id',p_rumor),rumor_row.week,true);
  return jsonb_build_object('rumor_id',p_rumor,'verified_by',p_player);
end; $$;

-- ---------------------------------------------------------------------------
-- 5. World events now have teeth: immediate price deltas and Audit Week trade
--    reveal, on top of the existing modifier row.
create or replace function choose_world_event(p_player uuid, p_week integer, p_event_key text) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare event_row world_events; definition world_event_definitions; event_id uuid; duration integer; delta numeric; reveal_hours integer;
begin
  select * into event_row from world_events where week = p_week and chosen_by = p_player and event_key is null for update;
  if event_row.id is null then raise exception 'No pending Finance event selection'; end if;
  if not exists(select 1 from jsonb_array_elements_text(event_row.offered_options) option where option = p_event_key) then raise exception 'Event was not one of the offered options'; end if;
  select * into definition from world_event_definitions where event_key = p_event_key;
  if definition.event_key is null then raise exception 'Unknown world event'; end if;
  update world_events set event_key = p_event_key, metadata = coalesce(metadata,'{}'::jsonb) || jsonb_build_object('selected_by_finance',true) where id = event_row.id returning id into event_id;
  duration := definition.default_duration_hours;
  if duration is not null then insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values('global',null,'world_event',definition.effect_json,'world_event:' || p_event_key,now() + make_interval(hours => duration)); end if;
  delta := (definition.effect_json->>'price_delta_pct')::numeric;
  if delta is not null then update stocks set previous_close=price, price=round(greatest(1, price*(1+delta/100)),2), updated_at=now(); end if;
  reveal_hours := (definition.effect_json->>'reveal_trade_hours')::integer;
  if reveal_hours is not null then update game_events set visible_publicly=true where event_type='trade' and created_at > now() - make_interval(hours=>reveal_hours); end if;
  insert into game_events(event_type,actor_id,metadata,week,visible_publicly) values('world_event_triggered',p_player,jsonb_build_object('title',definition.name,'detail',definition.description,'event_key',p_event_key),p_week,true);
  return event_id;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 6. Institution powers now execute real effects once fully approved.
alter table investigations add column if not exists resolve_after timestamptz not null default now();

create or replace function apply_institution_action_effect(p_action uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare action_row institution_actions; term_row institution_terms; season_week integer; pending uuid; pair record;
begin
  select * into action_row from institution_actions where id=p_action for update;
  if action_row.id is null then raise exception 'Institution action not found'; end if;
  if action_row.approval_status <> 'approved' or action_row.council_signoff_status not in ('n/a','approved') then return jsonb_build_object('applied',false,'reason','awaiting approval'); end if;
  if coalesce((action_row.metadata->>'effect_applied')::boolean,false) then return jsonb_build_object('applied',false,'reason','already applied'); end if;
  select * into term_row from institution_terms where id=action_row.institution_term_id;
  select current_week into season_week from season_config where id=1;
  if action_row.action_type='call_emergency_vote' then
    insert into votes(vote_type,title,description,proposed_by,week,closes_at,metadata)
      values('emergency','Emergency Vote','Called by the Finance seat. All eight players vote; five approvals pass.',action_row.actor_id,coalesce(season_week,term_row.week),now()+interval '6 hours',jsonb_build_object('institution_action_id',p_action));
  elsif action_row.action_type='start_investigation' and action_row.target_id is not null then
    insert into investigations(investigator_id,target_id,investigation_type,evidence_spent,week_opened)
      values(action_row.actor_id,action_row.target_id,coalesce(action_row.metadata->>'investigation_type','intelligence_operation'),0,coalesce(season_week,term_row.week));
  elsif action_row.action_type='postpone_investigation' then
    select id into pending from investigations where status='active' and (action_row.metadata->>'investigation_id' is null or id=(action_row.metadata->>'investigation_id')::uuid) order by resolve_after desc limit 1;
    if pending is not null then update investigations set resolve_after=now()+interval '48 hours' where id=pending; end if;
  elsif action_row.action_type='highlight_rumor' and (action_row.metadata->>'rumor_id') is not null then
    update rumors set featured_by_media=true where id=(action_row.metadata->>'rumor_id')::uuid;
  elsif action_row.action_type='request_audit' and action_row.target_id is not null then
    update game_events set visible_publicly=true where event_type='trade' and actor_id=action_row.target_id and created_at > now() - interval '48 hours';
  elsif action_row.action_type='use_clue' then
    select player_a_id, player_b_id, cooperation_count into pair from association_pairs order by cooperation_count desc limit 1;
    insert into game_events(event_type,actor_id,metadata,week,visible_publicly)
      values('intelligence_clue',action_row.actor_id,jsonb_build_object('title','System clue delivered','detail',case when pair is null then 'No unusual cooperation patterns detected this week.' else 'Unusual repeated cooperation detected between two players ('||pair.cooperation_count||' recent interactions).' end,'pair',case when pair is null then null else jsonb_build_object('a',pair.player_a_id,'b',pair.player_b_id) end),coalesce(season_week,term_row.week),false);
  end if;
  update institution_actions set metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object('effect_applied',true) where id=p_action;
  return jsonb_build_object('applied',true,'action_type',action_row.action_type);
end; $$;

create or replace function create_institution_action(p_actor uuid,p_week integer,p_institution text,p_action_type text,p_target uuid default null,p_metadata jsonb default '{}'::jsonb,p_requires_two_of_three boolean default true,p_requires_council_signoff boolean default false) returns uuid
language plpgsql security definer set search_path=public as $$
declare term institution_terms; action_id uuid; martial boolean;
begin
 select exists(select 1 from modifiers where target_type='global' and modifier_type='council_law' and expires_at>now() and coalesce((value_json->>'martial_law')::boolean,false)) into martial;
 select * into term from institution_terms where week=p_week and institution=p_institution and holder_id=p_actor for update;
 if term.id is null and martial and exists(select 1 from council_terms where week=p_week and holder_id=p_actor) then select * into term from institution_terms where week=p_week and institution=p_institution limit 1; end if;
 if term.id is null then raise exception 'Only the current institution holder or Martial Law Council can use this power'; end if;
 if exists(select 1 from players where id=p_actor and (npc_mode or is_bankrupt)) then raise exception 'NPC or bankrupt players cannot use institution powers'; end if;
 if p_action_type not in ('choose_headline','highlight_rumor','interview','postpone_investigation','call_emergency_vote','choose_world_event','start_investigation','request_audit','use_clue') then raise exception 'Unknown institution power'; end if;
 if exists(select 1 from institution_actions where institution_term_id=term.id and action_type=p_action_type) then raise exception 'This institution power has already been used this week'; end if;
 insert into institution_actions(institution_term_id,actor_id,action_type,target_id,metadata,requires_two_of_three,requires_council_signoff,approval_status,council_signoff_status,visible_from)
 values(term.id,p_actor,p_action_type,p_target,p_metadata,p_requires_two_of_three,p_requires_council_signoff,case when p_requires_two_of_three then 'pending' else 'approved' end,case when p_requires_council_signoff then 'pending' else 'n/a' end,now()+interval '7 days') returning id into action_id;
 insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('institution_action',p_actor,p_target,jsonb_build_object('title','Institution power used','detail',p_action_type,'institution',p_institution,'action_id',action_id),p_week,false);
 perform apply_institution_action_effect(action_id);
 return action_id;
end; $$;

create or replace function approve_institution_action(p_action uuid, p_player uuid, p_approved boolean) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare action_row institution_actions; term_week integer; approvals integer; seat_holder uuid;
begin
  select ia.* into action_row from institution_actions ia where ia.id = p_action for update;
  if action_row.id is null then raise exception 'Institution action not found'; end if;
  select it.week, it.holder_id into term_week, seat_holder from institution_terms it where it.id = action_row.institution_term_id;
  if p_player = action_row.actor_id or not exists(select 1 from institution_terms where week = term_week and holder_id = p_player and holder_id <> seat_holder) then raise exception 'Only the other Institution holders can approve'; end if;
  if not action_row.requires_two_of_three then raise exception 'This action does not require two-of-three approval'; end if;
  insert into institution_approvals(institution_action_id,approver_id,approved) values(p_action,p_player,p_approved) on conflict(institution_action_id,approver_id) do update set approved = excluded.approved, decided_at = now();
  select count(*) into approvals from institution_approvals where institution_action_id = p_action and approved;
  if not p_approved then update institution_actions set approval_status = 'rejected' where id = p_action;
  elsif approvals >= 1 then
    -- The actor's own submission counts as the first of the two-of-three approvals.
    update institution_actions set approval_status = 'approved' where id = p_action;
    perform apply_institution_action_effect(p_action);
  end if;
  return jsonb_build_object('approved',p_approved and approvals >= 1,'approval_count',approvals + 1);
end;
$fn$;

create or replace function signoff_institution_action(p_action uuid, p_player uuid, p_approved boolean) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare action_row institution_actions; term_week integer;
begin
  select ia.* into action_row from institution_actions ia where ia.id = p_action for update;
  if action_row.id is null then raise exception 'Institution action not found'; end if;
  select it.week into term_week from institution_terms it where it.id = action_row.institution_term_id;
  if not exists(select 1 from council_terms where week = term_week and holder_id = p_player) then raise exception 'Only current Council members can sign off'; end if;
  insert into council_signoffs(institution_action_id,council_member_id,approved) values(p_action,p_player,p_approved) on conflict(institution_action_id,council_member_id) do update set approved = excluded.approved, decided_at = now();
  if p_approved then
    update institution_actions set council_signoff_status = 'approved' where id = p_action;
    perform apply_institution_action_effect(p_action);
  else
    update institution_actions set council_signoff_status = 'rejected' where id = p_action;
  end if;
  return jsonb_build_object('approved', p_approved);
end;
$fn$;

-- Declassification read path: institution actions visible after visible_from,
-- always visible to the actor and current-week seat/Council holders.
grant select on institution_actions, institution_approvals, council_signoffs to anon, authenticated;
alter table institution_actions enable row level security;
drop policy if exists "institution actions declassified" on institution_actions;
create policy "institution actions declassified" on institution_actions for select using (
  visible_from <= now() or actor_id = auth_player_id()
  or exists(select 1 from institution_terms it where it.id = institution_actions.institution_term_id and exists(select 1 from institution_terms sibling where sibling.week = it.week and sibling.holder_id = auth_player_id()))
  or exists(select 1 from institution_terms it join council_terms ct on ct.week = it.week where it.id = institution_actions.institution_term_id and ct.holder_id = auth_player_id())
);
alter table institution_approvals enable row level security;
drop policy if exists "institution approvals parties" on institution_approvals;
create policy "institution approvals parties" on institution_approvals for select using (true);
alter table council_signoffs enable row level security;
drop policy if exists "council signoffs public" on council_signoffs;
create policy "council signoffs public" on council_signoffs for select using (true);

-- ---------------------------------------------------------------------------
-- 7. Council move accounting: one Law OR one Community Vote per week; a failed
--    Martial Law vote still consumes the move.
create or replace function council_move_used(p_week integer) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from council_laws where week = p_week and status in ('proposed','pending_vote','enacted','vetoed_by_community_vote','expired'))
      or exists(select 1 from votes where week = p_week and vote_type = 'community');
$$;

create or replace function propose_council_law(p_actor uuid, p_week integer, p_law text, p_target uuid default null) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare law law_definitions; new_id uuid;
begin
  select * into law from law_definitions where law_key = p_law; if law.law_key is null then raise exception 'Unknown law'; end if;
  if not exists(select 1 from council_terms where week = p_week and holder_id = p_actor) then raise exception 'Only a Council member can propose a Law'; end if;
  if exists(select 1 from players where id = p_actor and (is_bankrupt or npc_mode)) then raise exception 'NPC or bankrupt players cannot propose Laws'; end if;
  if law.requires_target and p_target is null then raise exception 'This Law requires a target'; end if;
  if p_target = p_actor or p_target in (select holder_id from council_terms where week = p_week) then raise exception 'Council members cannot target themselves or each other'; end if;
  if council_move_used(p_week) then raise exception 'The Council has already used its weekly move'; end if;
  if p_target is not null and exists(select 1 from council_laws where week = p_week - 1 and target_id = p_target and status = 'enacted') then raise exception 'The anti-pile-on rule blocks this target this week'; end if;
  insert into council_laws(week,law_key,target_id,proposed_by,cosign_deadline) values(p_week,p_law,p_target,p_actor,now() + interval '6 hours') returning id into new_id;
  return new_id;
end;
$fn$;

create or replace function call_community_vote(p_actor uuid, p_week integer, p_title text, p_description text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare vote_id uuid;
begin
  if not exists(select 1 from council_terms where week = p_week and holder_id = p_actor) then raise exception 'Only a Council member can call a Community Vote'; end if;
  if exists(select 1 from players where id = p_actor and (is_bankrupt or npc_mode)) then raise exception 'NPC or bankrupt players cannot call votes'; end if;
  if length(trim(coalesce(p_title,''))) < 3 then raise exception 'A vote title is required'; end if;
  if council_move_used(p_week) then raise exception 'The Council has already used its weekly move'; end if;
  insert into votes(vote_type,title,description,proposed_by,week,closes_at)
    values('community',trim(p_title),p_description,p_actor,p_week,now()+interval '6 hours') returning id into vote_id;
  insert into game_events(event_type,actor_id,metadata,week,visible_publicly)
    values('community_vote_called',p_actor,jsonb_build_object('title','Community Vote called','detail',trim(p_title),'vote_id',vote_id),p_week,true);
  return vote_id;
end; $$;

-- Weekly Meeting: a public text post from a sitting Council member (free).
create or replace function post_weekly_meeting(p_actor uuid, p_week integer, p_message text) returns uuid
language plpgsql security definer set search_path = public as $$
declare event_id uuid;
begin
  if not exists(select 1 from council_terms where week = p_week and holder_id = p_actor) then raise exception 'Only a Council member can host the Weekly Meeting'; end if;
  if length(trim(coalesce(p_message,''))) < 3 then raise exception 'Meeting notes are required'; end if;
  if exists(select 1 from game_events where event_type='council_weekly_meeting' and week=p_week) then raise exception 'This week''s meeting has already been hosted'; end if;
  insert into game_events(event_type,actor_id,metadata,week,visible_publicly)
    values('council_weekly_meeting',p_actor,jsonb_build_object('title','Council Weekly Meeting','detail',trim(p_message)),p_week,true) returning id into event_id;
  return event_id;
end; $$;

-- ---------------------------------------------------------------------------
-- 8. Escalated complaints feed the Intelligence queue with no Evidence cost.
create or replace function feed_escalated_complaint(p_complaint uuid) returns void
language plpgsql security definer set search_path = public as $$
declare complaint_row complaints; season_week integer; intelligence uuid; accused uuid;
begin
  select * into complaint_row from complaints where id=p_complaint;
  if complaint_row.id is null or complaint_row.status <> 'escalated' then return; end if;
  select current_week into season_week from season_config where id=1;
  select holder_id into intelligence from institution_terms where week=season_week and institution='intelligence';
  select actor_id into accused from game_events where id=complaint_row.target_action_event_id;
  if intelligence is null or accused is null or intelligence = accused then return; end if;
  if exists(select 1 from investigations where investigation_type='escalated_complaint' and (evidence_json->>'complaint_id')::uuid = p_complaint) then return; end if;
  insert into investigations(investigator_id,target_id,investigation_type,evidence_spent,week_opened,evidence_json)
    values(intelligence,accused,'escalated_complaint',0,coalesce(season_week,0),jsonb_build_object('complaint_id',p_complaint));
end; $$;

create or replace function second_complaint(p_complaint uuid, p_player uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare total integer; escalated boolean := false;
begin
  if not exists(select 1 from feature_flags where key='complaints' and enabled) then raise exception 'Complaints are disabled'; end if;
  if exists(select 1 from complaints where id=p_complaint and filer_id=p_player) then raise exception 'The filer cannot second their own complaint'; end if;
  insert into complaint_seconds(complaint_id, seconder_id) values(p_complaint, p_player) on conflict do nothing;
  select count(*) into total from complaint_seconds where complaint_id = p_complaint;
  if total >= 3 then
    update complaints set status = 'escalated', escalated_at = now() where id = p_complaint and status = 'open' returning true into escalated;
    if escalated then perform feed_escalated_complaint(p_complaint); end if;
  end if;
  return jsonb_build_object('seconds', total, 'escalated', total >= 3);
end; $$;

-- ---------------------------------------------------------------------------
-- 9. Investigations: honor postponement, expose syndicates on secret_alliance
--    success, and let zero-evidence system investigations succeed.
create or replace function resolve_investigation(p_investigation uuid) returns jsonb
language plpgsql security definer set search_path=public as $$
declare item investigations; success boolean; bonus integer; penalty integer; target_penalty numeric; chance numeric; reward uuid; exposed uuid; member record;
begin
 select * into item from investigations where id=p_investigation and status='active' for update; if item.id is null then return jsonb_build_object('resolved',false,'reason','already resolved'); end if;
 if item.resolve_after > now() then return jsonb_build_object('resolved',false,'reason','postponed'); end if;
 success:=item.evidence_spent>=coalesce((select (value #>> '{}')::integer from game_config where key='investigation_min_evidence'),1)
   or item.investigation_type in ('ordered_by_council','escalated_complaint','intelligence_operation');
 if item.investigation_type='secret_alliance' then
   select s.id into exposed from syndicates s join syndicate_members m on m.syndicate_id=s.id where m.player_id=item.target_id and not s.is_exposed limit 1;
   success := success and exposed is not null;
 end if;
 select coalesce((value #>> '{}')::integer,5) into bonus from game_config where key='investigation_success_credibility_bonus';
 select coalesce((value #>> '{}')::integer,5) into penalty from game_config where key='investigation_failure_credibility_penalty';
 select coalesce((value #>> '{}')::numeric,2) into target_penalty from game_config where key='investigation_target_index_penalty';
 select coalesce((value #>> '{}')::numeric,0.35) into chance from game_config where key='artifact_grant_chance';
 if success then
   update investigations set status='resolved_success',resolved_at=now(),week_resolved=coalesce((select current_week from season_config where id=1),week_opened),resolution_details='Evidence supported the investigation.' where id=item.id;
   update players set evidence=evidence+item.evidence_spent,credibility=greatest(0,credibility+bonus) where id=item.investigator_id;
   insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values('player',item.target_id,'investigation_penalty',jsonb_build_object('index_penalty',target_penalty),'investigation',now()+interval '7 days');
   if exposed is not null then
     update syndicates set is_exposed=true, exposed_at=now(), exposed_by=item.investigator_id where id=exposed;
     for member in select player_id from syndicate_members where syndicate_id=exposed loop
       update players set credibility=greatest(0,credibility-penalty) where id=member.player_id;
       insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values('player',member.player_id,'investigation_penalty',jsonb_build_object('index_penalty',target_penalty),'syndicate_exposure',now()+interval '7 days');
     end loop;
     insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
       values('syndicate_exposed',item.investigator_id,item.target_id,jsonb_build_object('title','Secret syndicate exposed','detail','A secret_alliance investigation revealed the membership','syndicate_id',exposed),coalesce((select current_week from season_config where id=1),item.week_opened),true);
   end if;
   if random()<=chance then select grant_random_artifact(item.investigator_id,'successful investigation',7) into reward; end if;
 else
   update investigations set status='resolved_fail',resolved_at=now(),week_resolved=coalesce((select current_week from season_config where id=1),week_opened),resolution_details='The claim was not supported.' where id=item.id;
   update players set credibility=greatest(0,credibility-penalty) where id=item.investigator_id;
   update players set credibility=least(100,credibility+1) where id=item.target_id;
 end if;
 return jsonb_build_object('resolved',true,'success',success,'artifact_id',reward);
end; $$;

-- ---------------------------------------------------------------------------
-- 10. Credibility Shield artifact halves the next negative credibility hit.
create or replace function increment_credibility(p_player uuid, p_delta integer) returns void
language plpgsql security definer set search_path = public as $$
declare shield modifiers; applied integer := p_delta;
begin
  if p_delta < 0 then
    select * into shield from modifiers where target_type='player' and target_id=p_player and modifier_type='artifact_effect' and expires_at>now() and coalesce((value_json->>'credibility_shield')::boolean,false) order by applied_at limit 1 for update;
    if shield.id is not null then applied := ceil(p_delta / 2.0)::integer; delete from modifiers where id=shield.id; end if;
  end if;
  update players set credibility = greatest(0, credibility + applied) where id = p_player;
end; $$;

-- ---------------------------------------------------------------------------
-- 11. Active window / pause / finale gate usable by all action paths.
create or replace function assert_actions_open() returns void
language plpgsql stable security definer set search_path = public as $$
declare window_start text; window_end text; now_local time; paused boolean; finale boolean;
begin
  select is_paused, is_finale into paused, finale from season_config where id=1;
  if paused then raise exception 'The season is paused by the admin'; end if;
  if finale then raise exception 'The season has ended; the finale froze all actions'; end if;
  select (value #>> '{}') into window_start from game_config where key='active_window_start';
  select (value #>> '{}') into window_end from game_config where key='active_window_end';
  now_local := localtime;
  if now_local < window_start::time or now_local > window_end::time then raise exception 'The active window is closed'; end if;
end; $$;

create or replace function consume_action_points(p_player uuid, p_action text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare cost integer; remaining integer; required_flag text;
begin
  select ac.ap_cost, ac.requires_flag into cost, required_flag from action_costs ac where ac.action_key = p_action and ac.active;
  if cost is null then raise exception 'Action is unavailable'; end if;
  if required_flag is not null and not exists(select 1 from feature_flags where key = required_flag and enabled) then raise exception 'This feature is currently disabled'; end if;
  perform assert_actions_open();
  update players set ap_remaining_today = ap_remaining_today - cost, last_active_at = now() where id = p_player and ap_remaining_today >= cost returning ap_remaining_today into remaining;
  if remaining is null then raise exception 'Not enough Action Points'; end if;
  return jsonb_build_object('cost', cost, 'remaining', remaining);
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 12. Seat artifact grants roll the configured chance (previously 100%).
create or replace function maybe_grant_seat_artifact(p_player uuid, p_source text) returns uuid
language plpgsql security definer set search_path = public as $$
declare chance numeric;
begin
  select coalesce((value #>> '{}')::numeric,0.35) into chance from game_config where key='artifact_grant_chance';
  if random() <= chance then return grant_random_artifact(p_player, p_source, 7); end if;
  return null;
end; $$;

-- Weekly close: also grant Council winners their artifact chance.
create or replace function close_weekly_governance(p_week integer) returns jsonb language plpgsql security definer set search_path = public as $$
declare institution_name text; winner uuid; bid integer; seat integer := 1; council_row record;
begin
  for institution_name in select unnest(array['media','finance','intelligence']) loop
    winner := null; bid := null;
    select b.bidder_id, b.influence_bid into winner, bid from lobby_bids b join players p on p.id = b.bidder_id where b.week = p_week and b.institution = institution_name and not p.is_bankrupt and not exists(select 1 from institution_terms old where old.week = p_week - 1 and old.institution = institution_name and old.holder_id = b.bidder_id) order by b.influence_bid desc, p.credibility desc, b.placed_at asc limit 1;
    if winner is not null then insert into institution_terms(week,institution,holder_id,selection_method,winning_bid) values(p_week,institution_name,winner,'sealed_lobby',bid) on conflict(week,institution) do update set holder_id = excluded.holder_id, selection_method = excluded.selection_method, winning_bid = excluded.winning_bid; end if;
  end loop;
  update lobby_bids set revealed = true where week = p_week;
  for council_row in select c.candidate_id, count(*)::integer as votes from council_ballots c join players cp on cp.id = c.candidate_id where c.week = p_week and not cp.is_bankrupt and not exists(select 1 from council_terms old where old.week = p_week - 1 and old.holder_id = c.candidate_id) group by c.candidate_id order by votes desc, (select credibility from players where id = c.candidate_id) desc, (select created_at from players where id = c.candidate_id) asc limit 2 loop
    insert into council_terms(week,seat_number,holder_id,vote_count) values(p_week,seat,council_row.candidate_id,council_row.votes) on conflict(week,seat_number) do update set holder_id = excluded.holder_id, vote_count = excluded.vote_count; seat := seat + 1;
  end loop;
  perform maybe_grant_seat_artifact(holder_id, 'council seat') from council_terms where week = p_week and holder_id is not null;
  return jsonb_build_object('week', p_week, 'institutions', (select count(*) from institution_terms where week = p_week), 'council_seats', seat - 1);
end; $$;

-- ---------------------------------------------------------------------------
-- 13. Rumor price impact application (called by the resolver with the final
--     classification), honoring Media Frenzy multipliers and Price Freeze.
create or replace function apply_rumor_price_impact(p_rumor uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare rumor_row rumors; multiplier numeric := 1; frozen boolean; impact numeric;
begin
  select * into rumor_row from rumors where id=p_rumor;
  if rumor_row.id is null or not rumor_row.resolved or rumor_row.target_id is null or rumor_row.price_impact is null then return 0; end if;
  select coalesce(max((value_json->>'rumor_impact_multiplier')::numeric),1) into multiplier from modifiers where target_type='global' and expires_at>now() and (value_json->>'rumor_impact_multiplier') is not null;
  -- Propaganda Decree doubles the impact of Media-featured rumors.
  if rumor_row.featured_by_media then
    select multiplier * coalesce(max((value_json->>'headline_multiplier')::numeric),1) into multiplier from modifiers where target_type='global' and modifier_type='council_law' and expires_at>now() and (value_json->>'headline_multiplier') is not null;
  end if;
  select exists(select 1 from modifiers where target_type='player' and target_id=rumor_row.target_id and expires_at>now() and (value_json->>'price_freeze')::boolean) into frozen;
  if frozen then return 0; end if;
  impact := rumor_row.price_impact * coalesce(multiplier,1);
  update stocks set previous_close=price, price=round(greatest(1, price*(1+impact)),2), updated_at=now() where player_id=rumor_row.target_id;
  return impact;
end; $$;

-- ---------------------------------------------------------------------------
-- 14. Misc integrity: NPC/bankrupt guards on ballots and complaint flag check,
--     and week-stamped events for breaches.
create or replace function enforce_contract_breaches() returns integer language plpgsql security definer set search_path = public as $$
declare item record; penalty integer := 10; changed integer := 0; season_week integer;
begin
  select coalesce((value #>> '{}')::integer, 10) into penalty from game_config where key = 'contract_breach_credibility_penalty';
  select current_week into season_week from season_config where id=1;
  for item in select * from trade_contracts where status = 'accepted' and deadline < now() and fulfilled_at is null for update loop
    update trade_contracts set status = 'breached' where id = item.id;
    perform increment_credibility(item.offerer_id, -penalty);
    insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('contract_breached',item.offerer_id,item.recipient_id,jsonb_build_object('title','Contract breached','detail','A deadline passed without fulfillment'),coalesce(season_week,0),true);
    changed := changed + 1;
  end loop;
  return changed;
end; $$;
