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