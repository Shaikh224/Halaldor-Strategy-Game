-- Seasons now support 4-8 players. Vote thresholds derive from the live player
-- count: community/emergency/Martial Law votes need a simple majority of all
-- players (5 of 8, 3 of 4; a tie fails), and a VoNC opens at half the floor.
insert into game_config(key,value,description) values
 ('min_players','4','Minimum players required to start a season.'),
 ('max_players','8','Maximum players a season can hold.')
on conflict(key) do nothing;

create or replace function vote_pass_threshold() returns integer
language sql stable security definer set search_path = public as $$
  select (count(*) / 2 + 1)::integer from players;
$$;

create or replace function apply_martial_law_result(p_law_id uuid,p_week integer,p_approvals integer) returns void
language plpgsql security definer set search_path=public as $$
declare threshold integer := vote_pass_threshold();
begin
 if p_approvals >= threshold then
   update council_laws set status='enacted',enacted_at=now(),expires_at=now()+interval '24 hours' where id=p_law_id and status='pending_vote';
   perform apply_council_law_effect(p_law_id);
 else
   update council_laws set status='vetoed_by_community_vote' where id=p_law_id and status='pending_vote';
 end if;
 insert into game_events(event_type,metadata,week,visible_publicly) values(case when p_approvals>=threshold then 'law_enacted' else 'law_vetoed' end,jsonb_build_object('title',case when p_approvals>=threshold then 'Martial Law enacted' else 'Martial Law rejected' end,'detail','A community majority of '||threshold||' approvals was required.','law_id',p_law_id,'approvals',p_approvals),p_week,true);
end; $$;

create or replace function resolve_due_community_votes() returns integer
language plpgsql security definer set search_path=public as $$
declare vote_row votes; approvals integer; law_id uuid; resolved_count integer:=0; passed boolean; threshold integer := vote_pass_threshold();
begin
 for vote_row in select * from votes where result is null and closes_at<=now() for update loop
   select count(*) filter(where choice='approve')::integer into approvals from vote_ballots where vote_id=vote_row.id;
   passed:=approvals>=threshold;
   update votes set result=case when passed then 'approved' else 'rejected' end where id=vote_row.id;
   if vote_row.vote_type='no_confidence' then perform resolve_vonc_vote(vote_row.id,passed,approvals);
   elsif vote_row.vote_type='martial_law' then law_id:=nullif(vote_row.metadata->>'law_id','')::uuid; if law_id is not null then perform apply_martial_law_result(law_id,vote_row.week,approvals); end if;
   end if;
   resolved_count:=resolved_count+1;
 end loop;
 return resolved_count;
end; $$;

create or replace function open_vonc_vote(p_week integer, p_institution text, p_cosigner uuid, p_fast_track boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare holder uuid; total integer; vote_id uuid; needed integer;
begin
  select ceil(count(*) / 2.0)::integer into needed from players;
  if p_institution not in ('media','finance','intelligence') then raise exception 'Invalid institution'; end if;
  select holder_id into holder from institution_terms where week = p_week and institution = p_institution;
  if holder is null then raise exception 'Institution seat is unavailable'; end if;
  if holder = p_cosigner then raise exception 'The institution holder cannot sign their own VoNC'; end if;
  if p_fast_track and not exists(select 1 from council_terms where week = p_week and holder_id = p_cosigner) then raise exception 'Only a Council member can fast-track a VoNC'; end if;
  insert into vonc_cosigners(week,cosigner_id,target_institution) values(p_week,p_cosigner,p_institution) on conflict(week,cosigner_id) do update set target_institution = excluded.target_institution;
  select count(*) into total from vonc_cosigners where week = p_week and target_institution = p_institution;
  if p_fast_track or total >= needed then
    select id into vote_id from votes where vote_type = 'no_confidence' and week = p_week and result is null and metadata->>'institution' = p_institution limit 1;
    if vote_id is null then
      insert into votes(vote_type,title,description,proposed_by,week,closes_at,metadata) values('no_confidence','Vote of No Confidence', 'Dissolve the current ' || initcap(p_institution) || ' seat and redraw it if a community majority approves.', p_cosigner,p_week,now() + interval '6 hours',jsonb_build_object('institution',p_institution,'holder_id',holder)) returning id into vote_id;
    end if;
  end if;
  return jsonb_build_object('institution',p_institution,'cosigners',total,'needed',needed,'vote_id',vote_id);
end;
$fn$;
