-- Lifestyle assets, bankruptcy recovery, and the server-side guards for resolved edge cases.
create table if not exists lifestyle_asset_definitions (
  asset_key text primary key,
  name text not null,
  tier integer not null check (tier > 0),
  rank_requirement integer,
  cost_coins integer not null check (cost_coins > 0)
);
create table if not exists player_lifestyle_assets (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references players(id),
  asset_key text not null references lifestyle_asset_definitions(asset_key),
  purchased_at timestamptz not null default now(),
  purchase_price integer not null check (purchase_price > 0),
  liquidated boolean not null default false,
  liquidated_at timestamptz
);
create table if not exists bankruptcy_events (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references players(id),
  triggered_at timestamptz not null default now(),
  grace_deadline timestamptz not null,
  status text not null default 'grace_period' check (status in ('grace_period','self_resolved','force_liquidated','wiped_out')),
  amount_owed integer not null,
  resolved_at timestamptz,
  badge_expires_at timestamptz
);
alter table players add column if not exists is_bankrupt boolean not null default false;
create unique index if not exists open_bankruptcy_per_player on bankruptcy_events(player_id) where status = 'grace_period';

insert into lifestyle_asset_definitions(asset_key,name,tier,rank_requirement,cost_coins) values
 ('gold_bar','Gold Bar',1,null,200),('sports_car','Sports Car',2,5,500),
 ('yacht','Yacht',3,3,1000),('private_jet','Private Jet',4,1,2500)
on conflict(asset_key) do update set name=excluded.name,tier=excluded.tier,rank_requirement=excluded.rank_requirement,cost_coins=excluded.cost_coins;

alter table lifestyle_asset_definitions enable row level security;
alter table player_lifestyle_assets enable row level security;
alter table bankruptcy_events enable row level security;
create policy "lifestyle catalog is public" on lifestyle_asset_definitions for select using (true);
create policy "owned lifestyle assets" on player_lifestyle_assets for select using (player_id = auth_player_id());
create policy "own bankruptcy status" on bankruptcy_events for select using (player_id = auth_player_id());

create or replace view my_player_state as
 select id, auth_user_id, display_name, ticker, coins, influence, credibility, evidence,
        ap_remaining_today, last_active_at, is_admin, is_bankrupt
 from players where auth_user_id = auth.uid();
grant select on lifestyle_asset_definitions, player_lifestyle_assets, bankruptcy_events, my_player_state to authenticated;
create or replace view public_player_ranks as
 select p.id,p.display_name,p.ticker,p.is_bankrupt,latest.rank,latest.up_factors,latest.down_factors
 from players p left join lateral (select rank,up_factors,down_factors from index_snapshots s where s.player_id=p.id order by day desc limit 1) latest on true;
grant select on public_player_ranks to anon, authenticated;

create or replace function purchase_lifestyle_asset(p_player uuid, p_asset_key text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare asset lifestyle_asset_definitions; player_row players; current_rank integer; new_id uuid;
begin
  select * into asset from lifestyle_asset_definitions where asset_key = p_asset_key;
  if asset.asset_key is null then raise exception 'Lifestyle asset is unavailable'; end if;
  select * into player_row from players where id = p_player for update;
  select rank into current_rank from index_snapshots where player_id = p_player order by day desc limit 1;
  if asset.rank_requirement is not null and coalesce(current_rank,999) > asset.rank_requirement then
    raise exception 'Requires rank % or better', asset.rank_requirement;
  end if;
  if player_row.coins < asset.cost_coins then raise exception 'Not enough Coins'; end if;
  update players set coins = coins - asset.cost_coins, last_active_at = now() where id = p_player;
  insert into player_lifestyle_assets(player_id,asset_key,purchase_price) values(p_player,p_asset_key,asset.cost_coins) returning id into new_id;
  insert into game_events(event_type,actor_id,metadata,week,visible_publicly)
    values('lifestyle_asset_purchased',p_player,jsonb_build_object('title',asset.name || ' acquired','detail','A cosmetic status asset joined the collection','asset_key',p_asset_key),coalesce((select current_week from season_config where id=1),0),true);
  return jsonb_build_object('asset_id',new_id,'asset_key',p_asset_key,'price',asset.cost_coins);
end; $fn$;

create or replace function liquidate_lifestyle_asset(p_player uuid, p_asset_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare item player_lifestyle_assets; value integer;
begin
  select * into item from player_lifestyle_assets where id=p_asset_id and player_id=p_player and not liquidated for update;
  if item.id is null then raise exception 'Lifestyle asset is unavailable'; end if;
  value := floor(item.purchase_price * 0.5);
  update player_lifestyle_assets set liquidated=true, liquidated_at=now() where id=item.id;
  update players set coins=coins+value where id=p_player;
  return jsonb_build_object('asset_id',item.id,'buyback',value);
end; $fn$;

create or replace function sweep_bankruptcy(p_force_finale boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare p players; b bankruptcy_events; item player_lifestyle_assets; holding shareholdings; price numeric; proceeds integer; value integer; total integer := 0; wiped integer := 0;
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
    -- An accepted promise that a bankrupt party can no longer cover breaches immediately.
    update trade_contracts set status='breached', responded_at=now() where status='accepted' and fulfilled_at is null and (offerer_id=p.id or recipient_id=p.id);
    for item in select * from player_lifestyle_assets where player_id=p.id and not liquidated order by purchase_price asc, purchased_at asc for update loop
      value := floor(item.purchase_price * 0.5); update player_lifestyle_assets set liquidated=true,liquidated_at=now() where id=item.id; update players set coins=coins+value where id=p.id;
      exit when (select coins from players where id=p.id) >= 0;
    end loop;
    for holding in select * from shareholdings where holder_id=p.id and stock_player_id <> p.id order by shares desc, id asc for update loop
      select price into price from stocks where player_id=holding.stock_player_id for update; proceeds := floor(coalesce(price,0)*holding.shares);
      update shareholdings set shares=0 where id=holding.id; delete from shareholdings where id=holding.id; update players set coins=coins+proceeds where id=p.id;
      insert into trades(buyer_id,seller_id,stock_player_id,shares,price_per_share,total_coins,fee_pct_applied,trade_type,week)
        values(null,p.id,holding.stock_player_id,holding.shares,coalesce(price,0),proceeds,0,'forced_liquidation',coalesce((select current_week from season_config where id=1),0));
      exit when (select coins from players where id=p.id) >= 0;
    end loop;
    if (select coins from players where id=p.id) >= 0 then
      update bankruptcy_events set status='force_liquidated',resolved_at=now() where id=b.id; update players set is_bankrupt=false where id=p.id;
    else
      update players set coins=0,is_bankrupt=true,credibility=greatest(0,credibility-5) where id=p.id;
      update bankruptcy_events set status='wiped_out',resolved_at=now(),badge_expires_at=now()+interval '7 days' where id=b.id; wiped := wiped+1;
    end if;
    total := total+1;
  end loop;
  update players set is_bankrupt=false where is_bankrupt and exists(select 1 from bankruptcy_events be where be.player_id=players.id and be.status='wiped_out' and b.badge_expires_at <= now());
  return jsonb_build_object('processed',total,'wiped_out',wiped);
end; $fn$;

create or replace function law_modifier(p_target uuid, p_action text) returns boolean language sql stable security definer set search_path=public as $fn$
 select exists(select 1 from modifiers where target_type='player' and target_id=p_target and modifier_type in ('law','council_law') and expires_at>now() and ((value_json->>'block_action')=p_action or (coalesce((value_json->>'ap_frozen')::boolean,false) and p_action in ('trade','lobby','publish_rumor','use_artifact','cosign_law'))));
$fn$;

create or replace function place_lobby_bid(p_bidder uuid,p_institution text,p_week integer,p_bid integer) returns jsonb
language plpgsql security definer set search_path=public as $fn$
declare bid_id uuid; available integer;
begin
 if p_institution not in ('media','finance','intelligence') or p_bid < 1 then raise exception 'Invalid institution bid'; end if;
 if exists(select 1 from players where id=p_bidder and is_bankrupt) then raise exception 'Bankrupt players cannot lobby'; end if;
 if exists(select 1 from lobby_bids where bidder_id=p_bidder and institution=p_institution and week=p_week) then raise exception 'Bid already placed for this institution'; end if;
 select influence into available from players where id=p_bidder for update; if available < p_bid then raise exception 'Not enough Influence'; end if;
 update players set influence=influence-p_bid where id=p_bidder;
 insert into lobby_bids(week,institution,bidder_id,influence_bid,revealed) values(p_week,p_institution,p_bidder,p_bid,false) returning id into bid_id;
 return jsonb_build_object('id',bid_id,'institution',p_institution,'week',p_week,'bid',p_bid);
end; $fn$;
create or replace function cosign_council_law(p_law_id uuid,p_actor uuid) returns jsonb
language plpgsql security definer set search_path=public as $fn$
declare law council_laws; definition law_definitions; expires timestamptz; vote_id uuid;
begin
 select * into law from council_laws where id=p_law_id and status='proposed' for update; if law.id is null then raise exception 'Law proposal unavailable'; end if;
 if law.cosign_deadline < now() then update council_laws set status='lapsed' where id=p_law_id; raise exception 'Law proposal expired'; end if;
 if exists(select 1 from players where id=p_actor and is_bankrupt) then raise exception 'Bankrupt players cannot co-sign Laws'; end if;
 if law_modifier(p_actor,'cosign_law') then raise exception 'Jailed players cannot co-sign Laws'; end if;
 if not exists(select 1 from council_terms where week=law.week and holder_id=p_actor and holder_id<>law.proposed_by) then raise exception 'Only the other Council member can co-sign'; end if;
 select * into definition from law_definitions where law_key=law.law_key; expires:=case when definition.default_duration_hours is null then null else now()+make_interval(hours=>definition.default_duration_hours) end;
 if definition.requires_community_vote then
  insert into votes(vote_type,title,description,proposed_by,week,closes_at,metadata) values('martial_law',definition.name,definition.description,law.proposed_by,law.week,now()+interval '6 hours',jsonb_build_object('law_id',p_law_id)) returning id into vote_id;
  update council_laws set cosigned_by=p_actor,community_vote_id=vote_id,status='pending_vote' where id=p_law_id; return jsonb_build_object('law_id',p_law_id,'status','pending_vote','vote_id',vote_id);
 end if;
 update council_laws set cosigned_by=p_actor,status='enacted',enacted_at=now(),expires_at=expires where id=p_law_id;
 insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values(case when law.target_id is null then 'global' else 'player' end,law.target_id,'council_law',definition.effect_json,'council_law',coalesce(expires,now()+interval '1 minute'));
 return jsonb_build_object('law_id',p_law_id,'status','enacted');
end; $fn$;
