-- Weekly cadence correction: bids and ballots cast during week N elect the
-- seats FOR week N+1 (previously the close overwrote week N's own seats, so no
-- week ever had sitting holders during play). Seat artifact chances roll here.
create or replace function close_weekly_governance(p_week integer) returns jsonb language plpgsql security definer set search_path = public as $$
declare institution_name text; winner uuid; bid integer; seat integer := 1; council_row record; next_week integer := p_week + 1;
begin
  for institution_name in select unnest(array['media','finance','intelligence']) loop
    winner := null; bid := null;
    select b.bidder_id, b.influence_bid into winner, bid
    from lobby_bids b join players p on p.id = b.bidder_id
    where b.week = p_week and b.institution = institution_name and not p.is_bankrupt
      and not exists(select 1 from institution_terms old where old.week = p_week and old.institution = institution_name and old.holder_id = b.bidder_id)
    order by b.influence_bid desc, p.credibility desc, b.placed_at asc limit 1;
    if winner is not null then
      insert into institution_terms(week,institution,holder_id,selection_method,winning_bid) values(next_week,institution_name,winner,'sealed_lobby',bid)
        on conflict(week,institution) do update set holder_id = excluded.holder_id, selection_method = excluded.selection_method, winning_bid = excluded.winning_bid;
      perform maybe_grant_seat_artifact(winner, institution_name || ' seat');
    end if;
  end loop;
  update lobby_bids set revealed = true where week = p_week;
  for council_row in
    select c.candidate_id, count(*)::integer as votes from council_ballots c join players cp on cp.id = c.candidate_id
    where c.week = p_week and not cp.is_bankrupt
      and not exists(select 1 from council_terms old where old.week = p_week and old.holder_id = c.candidate_id)
    group by c.candidate_id
    order by votes desc, (select credibility from players where id = c.candidate_id) desc, (select created_at from players where id = c.candidate_id) asc
    limit 2
  loop
    insert into council_terms(week,seat_number,holder_id,vote_count) values(next_week,seat,council_row.candidate_id,council_row.votes)
      on conflict(week,seat_number) do update set holder_id = excluded.holder_id, vote_count = excluded.vote_count;
    perform maybe_grant_seat_artifact(council_row.candidate_id, 'council seat');
    seat := seat + 1;
  end loop;
  return jsonb_build_object('week', p_week, 'elected_for_week', next_week, 'institutions', (select count(*) from institution_terms where week = next_week), 'council_seats', seat - 1);
end; $$;

-- VoNC redraw: the current seat came from the previous week's bids, so redraw
-- from those first, falling back to current-week bids.
create or replace function resolve_vonc_vote(p_vote_id uuid, p_passed boolean, p_approvals integer) returns void
language plpgsql security definer set search_path = public as $fn$
declare vote_row votes; institution_name text; old_holder uuid; new_holder uuid; vote_week integer;
begin
  select * into vote_row from votes where id = p_vote_id for update;
  institution_name := vote_row.metadata->>'institution'; vote_week := vote_row.week;
  select holder_id into old_holder from institution_terms where week = vote_week and institution = institution_name for update;
  if p_passed then
    select b.bidder_id into new_holder from lobby_bids b join players p on p.id = b.bidder_id where b.week = vote_week - 1 and b.institution = institution_name and b.bidder_id <> old_holder and not p.is_bankrupt order by b.influence_bid desc, p.credibility desc, b.placed_at asc limit 1;
    if new_holder is null then
      select b.bidder_id into new_holder from lobby_bids b join players p on p.id = b.bidder_id where b.week = vote_week and b.institution = institution_name and b.bidder_id <> old_holder and not p.is_bankrupt order by b.influence_bid desc, p.credibility desc, b.placed_at asc limit 1;
    end if;
    update institution_terms set holder_id = new_holder, selection_method = 'emergency_redraw', winning_bid = null where week = vote_week and institution = institution_name;
    insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('vonc_resolved',null,old_holder,jsonb_build_object('title','Vote of No Confidence passed','detail','Institution control was dissolved and redrawn.','institution',institution_name,'new_holder',new_holder,'approvals',p_approvals),vote_week,true);
  else
    insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('vonc_resolved',null,old_holder,jsonb_build_object('title','Vote of No Confidence failed','detail','Institution control remains in place.','institution',institution_name,'approvals',p_approvals),vote_week,true);
  end if;
  delete from vonc_cosigners where week = vote_week and target_institution = institution_name;
end;
$fn$;
