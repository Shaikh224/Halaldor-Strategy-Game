insert into action_costs(action_key,ap_cost,requires_flag) values
('use_artifact',1,'artifacts'),
('create_syndicate',1,'syndicates'),
('invite_syndicate',1,'syndicates')
on conflict(action_key) do update set ap_cost=excluded.ap_cost, requires_flag=excluded.requires_flag, active=true;