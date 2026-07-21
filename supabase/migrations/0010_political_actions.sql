create or replace function place_lobby_bid(p_bidder uuid, p_institution text, p_week integer, p_bid integer) returns jsonb language plpgsql security definer set search_path = public as $$
declare available integer;
begin
  if p_institution not in ('media','finance','intelligence') or p_bid < 1 then raise exception 'Invalid institution bid'; end if;
  if exists(select 1 from lobby_bids where bidder_id = p_bidder and institution = p_institution and week = p_week) then raise exception 'Bid already placed for this institution'; end if;
  select influence into available from players where id = p_bidder for update; if available < p_bid then raise exception 'Not enough Influence'; end if;
  update players set influence = influence - p_bid where id = p_bidder;
  insert into lobby_bids(week, institution, bidder_id, influence_bid, revealed) values(p_week, p_institution, p_bidder, p_bid, false);
  return jsonb_build_object('institution', p_institution, 'week', p_week, 'bid', p_bid);
end; $$;

create or replace function second_complaint(p_complaint uuid, p_player uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare total integer;
begin
  insert into complaint_seconds(complaint_id, seconder_id) values(p_complaint, p_player) on conflict do nothing;
  select count(*) into total from complaint_seconds where complaint_id = p_complaint;
  if total >= 3 then update complaints set status = 'escalated', escalated_at = now() where id = p_complaint and status = 'open'; end if;
  return jsonb_build_object('seconds', total, 'escalated', total >= 3);
end; $$;
