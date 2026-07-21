-- Community vote primitives: every player gets one public ballot; Martial Law needs 5 of 8 approvals.
create or replace function cast_community_vote(p_vote_id uuid, p_voter uuid, p_choice text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare vote_row votes; approvals integer; ballots integer;
begin
  if p_choice not in ('approve','reject') then raise exception 'Vote choice must be approve or reject'; end if;
  select * into vote_row from votes where id = p_vote_id and result is null for update;
  if vote_row.id is null then raise exception 'Vote is closed or unavailable'; end if;
  if vote_row.closes_at <= now() then raise exception 'Voting has closed'; end if;
  if not exists(select 1 from players where id = p_voter) then raise exception 'Unknown voter'; end if;
  insert into vote_ballots(vote_id,voter_id,choice) values(p_vote_id,p_voter,p_choice)
    on conflict(vote_id,voter_id) do update set choice = excluded.choice, cast_at = now();
  select count(*) filter (where choice = 'approve')::integer, count(*)::integer into approvals, ballots from vote_ballots where vote_id = p_vote_id;
  return jsonb_build_object('vote_id',p_vote_id,'approvals',approvals,'ballots',ballots,'choice',p_choice);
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
    if vote_row.vote_type = 'martial_law' then
      law_id := nullif(vote_row.metadata->>'law_id','')::uuid;
      if law_id is not null then
        select * into definition from law_definitions where law_key = 'martial_law';
        if passed then
          expiry := now() + make_interval(hours => coalesce(definition.default_duration_hours,24));
          update council_laws set status = 'enacted', enacted_at = now(), expires_at = expiry where id = law_id and status = 'pending_vote';
          insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at)
            values('global',null,'council_law',coalesce(definition.effect_json,'{}'::jsonb),'martial_law',expiry);
          insert into game_events(event_type,metadata,week,visible_publicly)
            values('law_enacted',jsonb_build_object('title','Martial Law enacted','detail','The community approved Martial Law with at least five of eight votes.','law_id',law_id,'approvals',approvals),vote_row.week,true);
        else
          update council_laws set status = 'vetoed_by_community_vote' where id = law_id and status = 'pending_vote';
          insert into game_events(event_type,metadata,week,visible_publicly)
            values('law_vetoed',jsonb_build_object('title','Martial Law rejected','detail','The community vote did not reach five approvals.','law_id',law_id,'approvals',approvals),vote_row.week,true);
        end if;
      end if;
    end if;
    resolved_count := resolved_count + 1;
  end loop;
  return resolved_count;
end;
$fn$;