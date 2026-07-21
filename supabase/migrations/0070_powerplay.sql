-- Power & fun batch: automatic cron jobs, syndicate trading perk, public
-- bounties with escrow, and risk-based investigations.

-- ---------------------------------------------------------------------------
-- 1. Automatic jobs. pg_net was never installed, so the 0007 cron jobs could
--    not fire. Reschedule everything against IST game time. Credentials live
--    in cron_secrets (RLS on, zero grants: only the cron job owner reads it;
--    the actual values are inserted out-of-band, never in this file).
create extension if not exists pg_net;
create table if not exists cron_secrets (key text primary key, value text not null);
alter table cron_secrets enable row level security;
revoke all on cron_secrets from anon, authenticated;

select cron.unschedule(jobid) from cron.job where jobname like 'halaldor-%';
select cron.schedule('halaldor-daily', '35 18 * * *',
  $$select net.http_post(url := (select value from cron_secrets where key='supabase_url') || '/functions/v1/process-daily', headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' || (select value from cron_secrets where key='service_role_key')), body := '{}'::jsonb)$$);
select cron.schedule('halaldor-index', '45 18 * * *',
  $$select net.http_post(url := (select value from cron_secrets where key='supabase_url') || '/functions/v1/calculate-index', headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' || (select value from cron_secrets where key='service_role_key')), body := '{}'::jsonb)$$);
select cron.schedule('halaldor-weekly', '50 18 * * 0',
  $$select net.http_post(url := (select value from cron_secrets where key='supabase_url') || '/functions/v1/process-weekly', headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' || (select value from cron_secrets where key='service_role_key')), body := '{}'::jsonb)$$);
select cron.schedule('halaldor-rumors', '10 * * * *',
  $$select net.http_post(url := (select value from cron_secrets where key='supabase_url') || '/functions/v1/resolve-rumors', headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' || (select value from cron_secrets where key='service_role_key')), body := '{}'::jsonb)$$);
select cron.schedule('halaldor-votes', '5 * * * *',
  $$select net.http_post(url := (select value from cron_secrets where key='supabase_url') || '/functions/v1/resolve-votes', headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' || (select value from cron_secrets where key='service_role_key')), body := '{}'::jsonb)$$);

-- ---------------------------------------------------------------------------
-- 2. Syndicate carrot: members of an UNEXPOSED syndicate trade each other's
--    stocks with zero rank friction. Exposure kills the perk.
create or replace function shared_secret_syndicate(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(
    select 1 from syndicates s
    join syndicate_members ma on ma.syndicate_id = s.id and ma.player_id = p_a
    join syndicate_members mb on mb.syndicate_id = s.id and mb.player_id = p_b
    where not s.is_exposed and p_a <> p_b
  );
$$;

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
  if shared_secret_syndicate(p_trader, p_stock_player) then friction := 0; end if;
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
  effective_fee := friction + coalesce(extra_fee, 0) - coalesce(artifact_discount, 0);
  quoted_gross := stock_row.price * p_shares;
  return query select
    stock_row.price, effective_fee, quoted_gross,
    round(quoted_gross + round(quoted_gross * effective_fee / 100, 2), 2),
    round(quoted_gross - round(quoted_gross * effective_fee / 100, 2), 2),
    current_holding, market_supply, coalesce(issuer_has_funds, false), frozen,
    case when frozen then stock_row.price else round(greatest(1, stock_row.price * (1 + least(0.10, impact * p_shares))), 2) end,
    case when frozen then stock_row.price else round(greatest(1, stock_row.price * (1 - least(0.10, impact * p_shares))), 2) end;
end; $function$;

-- ---------------------------------------------------------------------------
-- 3. Bounties: a public Coins sink with escrow. Poster judges and awards; an
--    unawarded bounty refunds automatically at expiry.
create table if not exists bounties (
  id uuid primary key default gen_random_uuid(),
  poster_id uuid not null references players(id),
  target_id uuid references players(id),
  title text not null,
  amount integer not null check (amount >= 10),
  status text not null default 'open' check (status in ('open','awarded','expired')),
  claimed_by uuid references players(id),
  week integer not null default 0,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  resolved_at timestamptz
);
alter table bounties enable row level security;
drop policy if exists "bounties public" on bounties;
create policy "bounties public" on bounties for select using (true);
grant select on bounties to anon, authenticated;
insert into action_costs(action_key,ap_cost,requires_flag) values('post_bounty',1,null) on conflict(action_key) do update set ap_cost=excluded.ap_cost, active=true;

create or replace function post_bounty(p_player uuid, p_title text, p_amount integer, p_target uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare available integer; season_week integer; new_id uuid;
begin
  if length(trim(coalesce(p_title,''))) < 5 then raise exception 'Describe the bounty objective'; end if;
  if coalesce(p_amount,0) < 10 then raise exception 'Minimum bounty is 10 Coins'; end if;
  if p_target = p_player then raise exception 'You cannot post a bounty on yourself'; end if;
  select coins into available from players where id=p_player for update;
  if coalesce(available,0) < p_amount then raise exception 'Not enough Coins to fund the bounty'; end if;
  select current_week into season_week from season_config where id=1;
  update players set coins=coins-p_amount where id=p_player;
  insert into bounties(poster_id,target_id,title,amount,week,expires_at)
    values(p_player,p_target,trim(p_title),p_amount,coalesce(season_week,0),now()+interval '7 days') returning id into new_id;
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
    values('bounty_posted',p_player,p_target,jsonb_build_object('title','Bounty posted: '||p_amount||' Coins','detail',trim(p_title),'bounty_id',new_id),coalesce(season_week,0),true);
  return new_id;
end; $$;

create or replace function award_bounty(p_bounty uuid, p_poster uuid, p_claimant uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare bounty_row bounties; season_week integer;
begin
  select * into bounty_row from bounties where id=p_bounty and status='open' for update;
  if bounty_row.id is null then raise exception 'Bounty is not open'; end if;
  if bounty_row.poster_id <> p_poster then raise exception 'Only the poster can award their bounty'; end if;
  if p_claimant = p_poster then raise exception 'You cannot award your own bounty to yourself'; end if;
  if not exists(select 1 from players where id=p_claimant) then raise exception 'Unknown claimant'; end if;
  update players set coins=coins+bounty_row.amount where id=p_claimant;
  update bounties set status='awarded', claimed_by=p_claimant, resolved_at=now() where id=p_bounty;
  select current_week into season_week from season_config where id=1;
  insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly)
    values('bounty_awarded',p_poster,p_claimant,jsonb_build_object('title','Bounty claimed: '||bounty_row.amount||' Coins','detail',bounty_row.title,'bounty_id',p_bounty),coalesce(season_week,0),true);
  return jsonb_build_object('bounty_id',p_bounty,'claimed_by',p_claimant,'amount',bounty_row.amount);
end; $$;

create or replace function sweep_expired_bounties() returns integer
language plpgsql security definer set search_path = public as $$
declare bounty_row bounties; swept integer := 0;
begin
  for bounty_row in select * from bounties where status='open' and expires_at <= now() for update loop
    update players set coins=coins+bounty_row.amount where id=bounty_row.poster_id;
    update bounties set status='expired', resolved_at=now() where id=bounty_row.id;
    insert into game_events(event_type,actor_id,metadata,week,visible_publicly)
      values('bounty_expired',bounty_row.poster_id,jsonb_build_object('title','Bounty expired unclaimed','detail',bounty_row.title,'bounty_id',bounty_row.id),bounty_row.week,true);
    swept := swept + 1;
  end loop;
  return swept;
end; $$;

-- ---------------------------------------------------------------------------
-- 4. Risk-based investigations. Player-initiated investigations succeed only
--    when the target actually looks suspicious; spending Evidence is a read.
create or replace function investigation_suspicion(p_target uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare points integer := 0; signals text[] := '{}'; season_week integer; trade_count integer;
begin
  select current_week into season_week from season_config where id=1;
  select count(*) into trade_count from game_events where actor_id=p_target and event_type='trade' and created_at > now() - interval '7 days';
  if trade_count >= 4 then points := points + 1; signals := signals || 'unusually heavy trading'; end if;
  if exists(select 1 from institution_terms where week=season_week and holder_id=p_target)
     or exists(select 1 from council_terms where week=season_week and holder_id=p_target) then points := points + 1; signals := signals || 'holds public office'; end if;
  if exists(select 1 from complaints c join game_events e on e.id=c.target_action_event_id where c.status='escalated' and e.actor_id=p_target) then points := points + 2; signals := signals || 'subject of an escalated complaint'; end if;
  if exists(select 1 from trade_contracts where status='breached' and (offerer_id=p_target or recipient_id=p_target) and coalesce(responded_at, created_at) > now() - interval '7 days') then points := points + 2; signals := signals || 'breached a contract'; end if;
  if exists(select 1 from syndicate_members m join syndicates s on s.id=m.syndicate_id where m.player_id=p_target and not s.is_exposed) then points := points + 2; signals := signals || 'ties to a secret alliance'; end if;
  if exists(select 1 from council_laws where target_id=p_target and status='enacted' and week >= coalesce(season_week,0) - 1) then points := points + 1; signals := signals || 'recently sanctioned by Council law'; end if;
  return jsonb_build_object('points', points, 'signals', to_jsonb(signals));
end; $$;

create or replace function resolve_investigation(p_investigation uuid) returns jsonb
language plpgsql security definer set search_path=public as $$
declare item investigations; success boolean; bonus integer; penalty integer; target_penalty numeric; chance numeric; reward uuid; exposed uuid; member record; suspicion jsonb; suspicion_points integer; detail text;
begin
 select * into item from investigations where id=p_investigation and status='active' for update; if item.id is null then return jsonb_build_object('resolved',false,'reason','already resolved'); end if;
 if item.resolve_after > now() then return jsonb_build_object('resolved',false,'reason','postponed'); end if;
 suspicion := investigation_suspicion(item.target_id);
 suspicion_points := coalesce((suspicion->>'points')::integer,0);
 if item.investigation_type in ('ordered_by_council','escalated_complaint','intelligence_operation') then
   success := true; detail := 'Institutional investigation concluded.';
 elsif item.investigation_type = 'secret_alliance' then
   select s.id into exposed from syndicates s join syndicate_members m on m.syndicate_id=s.id where m.player_id=item.target_id and not s.is_exposed limit 1;
   success := item.evidence_spent >= coalesce((select (value #>> '{}')::integer from game_config where key='investigation_min_evidence'),1) and exposed is not null;
   detail := case when success then 'The alliance was real. Membership exposed.' else 'No secret alliance could be proven.' end;
 else
   success := item.evidence_spent >= coalesce((select (value #>> '{}')::integer from game_config where key='investigation_min_evidence'),1) and suspicion_points >= 2;
   detail := case when success then 'The evidence held: ' || array_to_string(array(select jsonb_array_elements_text(suspicion->'signals')), ', ') || '.'
                  else 'The target came up clean. The Evidence was wasted.' end;
 end if;
 select coalesce((value #>> '{}')::integer,5) into bonus from game_config where key='investigation_success_credibility_bonus';
 select coalesce((value #>> '{}')::integer,5) into penalty from game_config where key='investigation_failure_credibility_penalty';
 select coalesce((value #>> '{}')::numeric,2) into target_penalty from game_config where key='investigation_target_index_penalty';
 select coalesce((value #>> '{}')::numeric,0.35) into chance from game_config where key='artifact_grant_chance';
 if success then
   update investigations set status='resolved_success',resolved_at=now(),week_resolved=coalesce((select current_week from season_config where id=1),week_opened),resolution_details=detail where id=item.id;
   update players set evidence=evidence+item.evidence_spent,credibility=least(100,credibility+bonus) where id=item.investigator_id;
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
   update investigations set status='resolved_fail',resolved_at=now(),week_resolved=coalesce((select current_week from season_config where id=1),week_opened),resolution_details=detail where id=item.id;
   update players set credibility=greatest(0,credibility-penalty) where id=item.investigator_id;
   update players set credibility=least(100,credibility+1) where id=item.target_id;
 end if;
 return jsonb_build_object('resolved',true,'success',success,'suspicion',suspicion,'artifact_id',reward);
end; $$;
