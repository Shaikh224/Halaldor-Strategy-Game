-- Credibility is bounded 0-100 everywhere else (starting value, index clamp,
-- target bumps); the shared increment helper now honors the same ceiling.
create or replace function increment_credibility(p_player uuid, p_delta integer) returns void
language plpgsql security definer set search_path = public as $$
declare shield modifiers; applied integer := p_delta;
begin
  if p_delta < 0 then
    select * into shield from modifiers where target_type='player' and target_id=p_player and modifier_type='artifact_effect' and expires_at>now() and coalesce((value_json->>'credibility_shield')::boolean,false) order by applied_at limit 1 for update;
    if shield.id is not null then applied := ceil(p_delta / 2.0)::integer; delete from modifiers where id=shield.id; end if;
  end if;
  update players set credibility = least(100, greatest(0, credibility + applied)) where id = p_player;
end; $$;
