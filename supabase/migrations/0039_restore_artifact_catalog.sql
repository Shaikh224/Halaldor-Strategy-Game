insert into artifacts(artifact_type,rarity,name,description,effect_json,default_duration_days)
select 'economic','common','Liquidity Note','Reduce the next market fee by 1 percentage point.','{"fee_discount":1}',7 where not exists(select 1 from artifacts where name='Liquidity Note');
insert into artifacts(artifact_type,rarity,name,description,effect_json,default_duration_days)
select 'political','common','Briefing Pass','Reveal one sealed institution result after the weekly close.','{"reveal_bid":true}',7 where not exists(select 1 from artifacts where name='Briefing Pass');
insert into artifacts(artifact_type,rarity,name,description,effect_json,default_duration_days)
select 'social','rare','Credibility Shield','Reduce one negative credibility outcome.','{"credibility_shield":true}',10 where not exists(select 1 from artifacts where name='Credibility Shield');
insert into artifacts(artifact_type,rarity,name,description,effect_json,default_duration_days)
select 'intelligence','rare','Evidence Cache','Adds one Evidence to the holder when acquired.','{"evidence_bonus":1}',10 where not exists(select 1 from artifacts where name='Evidence Cache');
insert into action_costs(action_key,ap_cost,requires_flag) values('counter_contract',1,null) on conflict(action_key) do update set ap_cost=excluded.ap_cost,active=true;