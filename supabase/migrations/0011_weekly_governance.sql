create or replace function close_weekly_governance(p_week integer) returns jsonb language plpgsql security definer set search_path = public as $$
declare institution_name text; winner uuid; bid integer; seat integer := 1; council_row record;
begin
  for institution_name in select unnest(array['media','finance','intelligence']) loop
    select b.bidder_id, b.influence_bid into winner, bid from lobby_bids b join players p on p.id = b.bidder_id where b.week = p_week and b.institution = institution_name and not exists(select 1 from institution_terms old where old.week = p_week - 1 and old.institution = institution_name and old.holder_id = b.bidder_id) order by b.influence_bid desc, p.credibility desc, b.placed_at asc limit 1;
    if winner is not null then insert into institution_terms(week,institution,holder_id,selection_method,winning_bid) values(p_week,institution_name,winner,'sealed_lobby',bid) on conflict(week,institution) do update set holder_id = excluded.holder_id, selection_method = excluded.selection_method, winning_bid = excluded.winning_bid; end if;
  end loop;
  update lobby_bids set revealed = true where week = p_week;
  for council_row in select c.candidate_id, count(*)::integer as votes from council_ballots c where c.week = p_week and not exists(select 1 from council_terms old where old.week = p_week - 1 and old.holder_id = c.candidate_id) group by c.candidate_id order by votes desc, (select credibility from players where id = c.candidate_id) desc, (select created_at from players where id = c.candidate_id) asc limit 2 loop
    insert into council_terms(week,seat_number,holder_id,vote_count) values(p_week,seat,council_row.candidate_id,council_row.votes) on conflict(week,seat_number) do update set holder_id = excluded.holder_id, vote_count = excluded.vote_count; seat := seat + 1;
  end loop;
  return jsonb_build_object('week', p_week, 'institutions', (select count(*) from institution_terms where week = p_week), 'council_seats', seat - 1);
end; $$;
