-- Break the syndicates <-> syndicate_members RLS policy recursion with
-- security-definer helpers, open the association indicator read path, keep
-- rumor price impacts at 4-decimal precision, and breach contracts the moment
-- a party enters bankruptcy (not only at liquidation).

create or replace function is_syndicate_member(p_syndicate uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from syndicate_members m where m.syndicate_id = p_syndicate and m.player_id = auth_player_id());
$$;
create or replace function syndicate_is_exposed(p_syndicate uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_exposed from syndicates s where s.id = p_syndicate), false);
$$;
drop policy if exists "syndicates visible when exposed or member" on syndicates;
create policy "syndicates visible when exposed or member" on syndicates for select using (
  is_exposed or is_syndicate_member(id)
);
drop policy if exists "syndicate membership" on syndicate_members;
create policy "syndicate membership" on syndicate_members for select using (
  player_id = auth_player_id() or syndicate_is_exposed(syndicate_id)
);

-- Public "frequently aligned" badge read path.
grant select on association_pairs to anon, authenticated;
alter table association_pairs enable row level security;
drop policy if exists "frequently aligned pairs public" on association_pairs;
create policy "frequently aligned pairs public" on association_pairs for select using (cooperation_count >= 2);

-- A 0.005 near-zero impact was rounding up to 0.01 at numeric(5,2).
alter table rumors alter column price_impact type numeric(6,4);

-- Breach-on-bankruptcy happens immediately when the grace period opens.
create or replace function sweep_bankruptcy(p_force_finale boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare p players; b bankruptcy_events; item player_lifestyle_assets; holding shareholdings; share_price numeric; proceeds integer; value integer; total integer := 0; wiped integer := 0;
begin
  for p in select * from players where coins < 0 for update loop
    if not exists(select 1 from bankruptcy_events where player_id=p.id and status='grace_period') then
      insert into bankruptcy_events(player_id,grace_deadline,amount_owed) values(p.id,now()+interval '24 hours',abs(p.coins));
      update players set is_bankrupt=true where id=p.id;
      -- An accepted promise a bankrupt party can no longer stand behind breaches immediately.
      update trade_contracts set status='breached', responded_at=now() where status='accepted' and fulfilled_at is null and (offerer_id=p.id or recipient_id=p.id);
      insert into game_events(event_type,actor_id,metadata,week,visible_publicly) values('bankruptcy_declared',p.id,jsonb_build_object('title','Bankruptcy declared','detail','A 24-hour grace period opened; open contracts breached'),coalesce((select current_week from season_config where id=1),0),true);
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
