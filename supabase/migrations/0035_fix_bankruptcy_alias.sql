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
  update players set is_bankrupt=false where is_bankrupt and exists(select 1 from bankruptcy_events be where be.player_id=players.id and be.status='wiped_out' and be.badge_expires_at <= now());
  return jsonb_build_object('processed',total,'wiped_out',wiped);
end; $fn$;
