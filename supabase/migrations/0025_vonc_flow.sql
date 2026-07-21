alter table vonc_cosigners add column if not exists target_institution text;

create or replace function open_vonc_vote(p_week integer, p_institution text, p_cosigner uuid, p_fast_track boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare holder uuid; total integer; vote_id uuid;
begin
  if p_institution not in ('media','finance','intelligence') then raise exception 'Invalid institution'; end if;
  select holder_id into holder from institution_terms where week = p_week and institution = p_institution;
  if holder is null then raise exception 'Institution seat is unavailable'; end if;
  if holder = p_cosigner then raise exception 'The institution holder cannot sign their own VoNC'; end if;
  if p_fast_track and not exists(select 1 from council_terms where week = p_week and holder_id = p_cosigner) then raise exception 'Only a Council member can fast-track a VoNC'; end if;
  insert into vonc_cosigners(week,cosigner_id,target_institution) values(p_week,p_cosigner,p_institution) on conflict(week,cosigner_id) do update set target_institution = excluded.target_institution;
  select count(*) into total from vonc_cosigners where week = p_week and target_institution = p_institution;
  if p_fast_track or total >= 4 then
    select id into vote_id from votes where vote_type = 'no_confidence' and week = p_week and result is null and metadata->>'institution' = p_institution limit 1;
    if vote_id is null then
      insert into votes(vote_type,title,description,proposed_by,week,closes_at,metadata) values('no_confidence','Vote of No Confidence', 'Dissolve the current ' || initcap(p_institution) || ' seat and redraw it if approved by five of eight players.', p_cosigner,p_week,now() + interval '6 hours',jsonb_build_object('institution',p_institution,'holder_id',holder)) returning id into vote_id;
    end if;
  end if;
  return jsonb_build_object('institution',p_institution,'cosigners',total,'vote_id',vote_id);
end;
$fn$;

create or replace function resolve_vonc_vote(p_vote_id uuid, p_passed boolean, p_approvals integer) returns void
language plpgsql security definer set search_path = public as $fn$
declare vote_row votes; institution_name text; old_holder uuid; new_holder uuid; current_week integer;
begin
  select * into vote_row from votes where id = p_vote_id for update;
  institution_name := vote_row.metadata->>'institution'; current_week := vote_row.week;
  select holder_id into old_holder from institution_terms where week = current_week and institution = institution_name for update;
  if p_passed then
    select b.bidder_id into new_holder from lobby_bids b join players p on p.id = b.bidder_id where b.week = current_week and b.institution = institution_name and b.bidder_id <> old_holder order by b.influence_bid desc, p.credibility desc, b.placed_at asc limit 1;
    update institution_terms set holder_id = new_holder, selection_method = 'emergency_redraw', winning_bid = null where week = current_week and institution = institution_name;
    insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('vonc_resolved',null,old_holder,jsonb_build_object('title','Vote of No Confidence passed','detail','Institution control was dissolved and redrawn.','institution',institution_name,'new_holder',new_holder,'approvals',p_approvals),current_week,true);
  else
    insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('vonc_resolved',null,old_holder,jsonb_build_object('title','Vote of No Confidence failed','detail','Institution control remains in place.','institution',institution_name,'approvals',p_approvals),current_week,true);
  end if;
  delete from vonc_cosigners where week = current_week and target_institution = institution_name;
end;
$fn$;

create or replace function resolve_due_community_votes() returns integer
language plpgsql security definer set search_path = public as $fn$
declare vote_row votes; approvals integer; law_id uuid; definition law_definitions; expiry timestamptz; resolved_count integer := 0; passed boolean;
begin
  for vote_row in select * from votes where result is null and closes_at <= now() for update loop
    select count(*) filter (where choice = 'approve')::integer into approvals from vote_ballots where vote_id = vote_row.id;
    passed := approvals >= 5;
    update votes set result = case when passed then 'approved' else 'rejected' end where id = vote_row.id;
    if vote_row.vote_type = 'no_confidence' then
      perform resolve_vonc_vote(vote_row.id, passed, approvals);
    elsif vote_row.vote_type = 'martial_law' then
      law_id := nullif(vote_row.metadata->>'law_id','')::uuid;
      if law_id is not null then
        select * into definition from law_definitions where law_key = 'martial_law';
        if passed then
          expiry := now() + make_interval(hours => coalesce(definition.default_duration_hours,24));
          update council_laws set status = 'enacted', enacted_at = now(), expires_at = expiry where id = law_id and status = 'pending_vote';
          insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values('global',null,'council_law',coalesce(definition.effect_json,'{}'::jsonb),'martial_law',expiry);
          insert into game_events(event_type,metadata,week,visible_publicly) values('law_enacted',jsonb_build_object('title','Martial Law enacted','detail','The community approved Martial Law with at least five of eight votes.','law_id',law_id,'approvals',approvals),vote_row.week,true);
        else
          update council_laws set status = 'vetoed_by_community_vote' where id = law_id and status = 'pending_vote';
          insert into game_events(event_type,metadata,week,visible_publicly) values('law_vetoed',jsonb_build_object('title','Martial Law rejected','detail','The community vote did not reach five approvals.','law_id',law_id,'approvals',approvals),vote_row.week,true);
        end if;
      end if;
    end if;
    resolved_count := resolved_count + 1;
  end loop;
  return resolved_count;
end;
$fn$;