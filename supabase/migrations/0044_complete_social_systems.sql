alter table rumors add column if not exists source text;
alter table rumors add column if not exists verified_by uuid references players(id);
alter table rumors add column if not exists verified_at timestamptz;

insert into game_config(key,value,description) values
 ('investigation_success_credibility_bonus','5','Credibility awarded for a successful investigation.'),
 ('investigation_failure_credibility_penalty','5','Credibility lost for a failed investigation.'),
 ('investigation_target_index_penalty','2','Index penalty modifier applied to an investigated target.'),
 ('artifact_grant_chance','0.35','Chance of an artifact reward from eligible systems.'),
 ('rumor_true_credibility_bonus','5','Credibility awarded for a true rumor.'),
 ('rumor_false_credibility_penalty','10','Credibility lost for a false rumor.'),
 ('rumor_high_evidence_extra_penalty','5','Additional penalty for a false high-evidence rumor.'),
 ('rumor_price_impact','0.05','Base stock price movement from a resolved rumor.'),
 ('prediction_lock_hours','0','Prediction lock offset before resolution.')
on conflict(key) do nothing;

create or replace function start_investigation(p_investigator uuid,p_target uuid,p_type text,p_evidence integer default 1) returns uuid
language plpgsql security definer set search_path=public as $$
declare season_week integer; new_id uuid; available integer; minimum integer;
begin
 if p_target is null or p_target=p_investigator then raise exception 'An investigation needs another player as its target'; end if;
 select coalesce((value #>> '{}')::integer,1) into minimum from game_config where key='investigation_min_evidence';
 if p_evidence<minimum then raise exception 'At least % Evidence is required',minimum; end if;
 if exists(select 1 from players where id=p_investigator and (npc_mode or is_bankrupt)) then raise exception 'NPC or bankrupt players cannot investigate'; end if;
 if exists(select 1 from investigations where investigator_id=p_investigator and target_id=p_target and investigation_type=p_type and status in ('active','resolved_fail')) then raise exception 'A recent investigation of this target and type already exists'; end if;
 select evidence into available from players where id=p_investigator for update; if coalesce(available,0)<p_evidence then raise exception 'Not enough Evidence'; end if;
 select current_week into season_week from season_config where id=1;
 update players set evidence=evidence-p_evidence,last_active_at=now() where id=p_investigator;
 insert into investigations(investigator_id,target_id,investigation_type,evidence_spent,week_opened) values(p_investigator,p_target,p_type,p_evidence,coalesce(season_week,0)) returning id into new_id;
 return new_id;
end; $$;

create or replace function resolve_investigation(p_investigation uuid) returns jsonb
language plpgsql security definer set search_path=public as $$
declare item investigations; success boolean; bonus integer; penalty integer; target_penalty numeric; chance numeric; reward uuid;
begin
 select * into item from investigations where id=p_investigation and status='active' for update; if item.id is null then return jsonb_build_object('resolved',false,'reason','already resolved'); end if;
 success:=item.evidence_spent>=coalesce((select (value #>> '{}')::integer from game_config where key='investigation_min_evidence'),1);
 select coalesce((value #>> '{}')::integer,5) into bonus from game_config where key='investigation_success_credibility_bonus';
 select coalesce((value #>> '{}')::integer,5) into penalty from game_config where key='investigation_failure_credibility_penalty';
 select coalesce((value #>> '{}')::numeric,2) into target_penalty from game_config where key='investigation_target_index_penalty';
 select coalesce((value #>> '{}')::numeric,0.35) into chance from game_config where key='artifact_grant_chance';
 if success then
   update investigations set status='resolved_success',resolved_at=now(),week_resolved=coalesce((select current_week from season_config where id=1),week_opened),resolution_details='Evidence supported the investigation.' where id=item.id;
   update players set evidence=evidence+item.evidence_spent,credibility=greatest(0,credibility+bonus) where id=item.investigator_id;
   insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values('player',item.target_id,'investigation_penalty',jsonb_build_object('index_penalty',target_penalty),'investigation',now()+interval '7 days');
   if random()<=chance then select grant_random_artifact(item.investigator_id,'successful investigation',7) into reward; end if;
 else
   update investigations set status='resolved_fail',resolved_at=now(),week_resolved=coalesce((select current_week from season_config where id=1),week_opened),resolution_details='The claim was not supported.' where id=item.id;
   update players set credibility=greatest(0,credibility-penalty) where id=item.investigator_id;
   update players set credibility=least(100,credibility+1) where id=item.target_id;
 end if;
 return jsonb_build_object('resolved',true,'success',success,'artifact_id',reward);
end; $$;

create or replace function cast_community_vote(p_vote_id uuid,p_voter uuid,p_choice text) returns jsonb
language plpgsql security definer set search_path=public as $$
declare vote_row votes; approvals integer; ballots integer;
begin
 if p_choice not in ('approve','reject') then raise exception 'Vote choice must be approve or reject'; end if;
 if exists(select 1 from players where id=p_voter and npc_mode) then raise exception 'NPC players abstain from votes'; end if;
 select * into vote_row from votes where id=p_vote_id and result is null for update; if vote_row.id is null then raise exception 'Vote is closed or unavailable'; end if;
 if vote_row.closes_at<=now() then raise exception 'Voting has closed'; end if;
 insert into vote_ballots(vote_id,voter_id,choice) values(p_vote_id,p_voter,p_choice) on conflict(vote_id,voter_id) do update set choice=excluded.choice,cast_at=now();
 select count(*) filter(where choice='approve')::integer,count(*)::integer into approvals,ballots from vote_ballots where vote_id=p_vote_id;
 return jsonb_build_object('vote_id',p_vote_id,'approvals',approvals,'ballots',ballots,'choice',p_choice);
end; $$;

create or replace function choose_times_headline(p_player uuid,p_week integer,p_index integer,p_rumor_id uuid default null) returns jsonb
language plpgsql security definer set search_path=public as $$
declare draft_row halaldor_times_drafts; option_count integer;
begin
 if not exists(select 1 from institution_terms where week=p_week and institution='media' and holder_id=p_player) then raise exception 'Only the Media holder can choose the Times headline'; end if;
 select * into draft_row from halaldor_times_drafts where week=p_week and status='pending_media' for update;
 if draft_row.id is null then raise exception 'No pending Times draft exists'; end if;
 select jsonb_array_length(draft_row.breaking_news_options) into option_count;
 if p_index<0 or p_index>=coalesce(option_count,0) then raise exception 'Invalid headline choice'; end if;
 if p_rumor_id is not null and not exists(select 1 from jsonb_array_elements(coalesce(draft_row.rumor_mill_candidates,'[]'::jsonb)) item where item->>'id'=p_rumor_id::text) then raise exception 'Rumor is not in this Times draft'; end if;
 update halaldor_times_drafts set chosen_breaking_news_index=p_index,chosen_rumor_id=coalesce(p_rumor_id,chosen_rumor_id) where id=draft_row.id;
 return jsonb_build_object('week',p_week,'chosen_index',p_index,'rumor_id',p_rumor_id);
end; $$;
create or replace function create_institution_action(p_actor uuid,p_week integer,p_institution text,p_action_type text,p_target uuid default null,p_metadata jsonb default '{}'::jsonb,p_requires_two_of_three boolean default true,p_requires_council_signoff boolean default false) returns uuid
language plpgsql security definer set search_path=public as $$
declare term institution_terms; action_id uuid; martial boolean;
begin
 select exists(select 1 from modifiers where target_type='global' and modifier_type='council_law' and expires_at>now() and coalesce((value_json->>'martial_law')::boolean,false)) into martial;
 select * into term from institution_terms where week=p_week and institution=p_institution and holder_id=p_actor for update;
 if term.id is null and martial and exists(select 1 from council_terms where week=p_week and holder_id=p_actor) then select * into term from institution_terms where week=p_week and institution=p_institution limit 1; end if;
 if term.id is null then raise exception 'Only the current institution holder or Martial Law Council can use this power'; end if;
 if exists(select 1 from players where id=p_actor and (npc_mode or is_bankrupt)) then raise exception 'NPC or bankrupt players cannot use institution powers'; end if;
 if p_action_type not in ('choose_headline','highlight_rumor','interview','postpone_investigation','call_emergency_vote','choose_world_event','start_investigation','request_audit','use_clue') then raise exception 'Unknown institution power'; end if;
 if exists(select 1 from institution_actions where institution_term_id=term.id and action_type=p_action_type) then raise exception 'This institution power has already been used this week'; end if;
 insert into institution_actions(institution_term_id,actor_id,action_type,target_id,metadata,requires_two_of_three,requires_council_signoff,approval_status,council_signoff_status,visible_from)
 values(term.id,p_actor,p_action_type,p_target,p_metadata,p_requires_two_of_three,p_requires_council_signoff,case when p_requires_two_of_three then 'pending' else 'approved' end,case when p_requires_council_signoff then 'pending' else 'n/a' end,now()+interval '7 days') returning id into action_id;
 insert into game_events(event_type,actor_id,target_id,metadata,week,visible_publicly) values('institution_action',p_actor,p_target,jsonb_build_object('title','Institution power used','detail',p_action_type,'institution',p_institution,'action_id',action_id),p_week,false);
 return action_id;
end; $$;
create or replace function apply_council_law_effect(p_law_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare law council_laws; definition law_definitions; target players; pct numeric; amount numeric; intelligence uuid; term_id uuid; current_week integer; reward uuid;
begin
 select * into law from council_laws where id=p_law_id; if law.id is null then raise exception 'Law not found'; end if;
 select * into definition from law_definitions where law_key=law.law_key;
 select current_week into current_week from season_config where id=1;
 if law.target_id is not null then select * into target from players where id=law.target_id for update; end if;
 if law.law_key='stimulus_package' and target.id is not null then update players set influence=influence+3,evidence=evidence+2 where id=target.id;
 elsif law.law_key='seizure' and target.id is not null then pct:=coalesce((definition.effect_json->>'coins_pct')::numeric,5); amount:=floor(greatest(target.coins,0)*pct/100); update players set coins=coins-amount where id=target.id; update treasury set balance=balance+amount,updated_at=now() where id=1;
 elsif law.law_key='public_records_act' and target.id is not null then update game_events set visible_publicly=true where actor_id=target.id and event_type='trade' and id in (select id from game_events where actor_id=target.id and event_type='trade' order by created_at desc limit 5);
 elsif law.law_key='order_investigation' and target.id is not null then
   select holder_id,id into intelligence,term_id from institution_terms where week=current_week and institution='intelligence';
   if intelligence is not null and term_id is not null and not exists(select 1 from institution_actions where institution_term_id=term_id and action_type='start_investigation') then
     insert into institution_actions(institution_term_id,actor_id,action_type,target_id,metadata,requires_two_of_three,requires_council_signoff,approval_status,council_signoff_status,visible_from) values(term_id,intelligence,'start_investigation',target.id,jsonb_build_object('ordered_by_council',true,'law_id',p_law_id),false,false,'approved','n/a',now());
     insert into investigations(investigator_id,target_id,investigation_type,evidence_spent,week_opened) values(intelligence,target.id,'ordered_by_council',0,current_week);
   end if;
 elsif law.law_key='pardon' and target.id is not null then delete from modifiers where target_type='player' and target_id=target.id and modifier_type in ('law','council_law');
 end if;
 insert into modifiers(target_type,target_id,modifier_type,value_json,source,expires_at) values(case when law.target_id is null then 'global' else 'player' end,law.target_id,'council_law',definition.effect_json,'council_law',coalesce(law.expires_at,now()+interval '1 minute'));
 return jsonb_build_object('law_id',p_law_id,'law_key',law.law_key,'applied',true);
end; $$;