insert into action_costs(action_key,ap_cost,requires_flag) values('create_syndicate',1,'syndicates'),('invite_syndicate',1,'syndicates') on conflict(action_key) do update set ap_cost=excluded.ap_cost, requires_flag=excluded.requires_flag, active=true;
create table if not exists syndicate_invites (
  id uuid primary key default gen_random_uuid(),
  syndicate_id uuid not null references syndicates(id) on delete cascade,
  inviter_id uuid not null references players(id),
  invitee_id uuid not null references players(id),
  status text not null default 'pending',
  created_at timestamptz default now(),
  responded_at timestamptz,
  unique(syndicate_id,invitee_id)
);
alter table syndicate_invites enable row level security;
drop policy if exists "syndicate invites parties" on syndicate_invites; create policy "syndicate invites parties" on syndicate_invites for select using (inviter_id = auth_player_id() or invitee_id = auth_player_id());

create or replace function create_syndicate(p_player uuid, p_name text) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare syndicate_id uuid;
begin
  if not exists(select 1 from feature_flags where key = 'syndicates' and enabled) then raise exception 'Syndicates are disabled'; end if;
  if length(trim(coalesce(p_name,''))) < 2 then raise exception 'Syndicate name is required'; end if;
  insert into syndicates(name) values(trim(p_name)) returning id into syndicate_id;
  insert into syndicate_members(syndicate_id,player_id) values(syndicate_id,p_player);
  return syndicate_id;
end;
$fn$;

create or replace function invite_to_syndicate(p_syndicate uuid, p_inviter uuid, p_invitee uuid) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare invite_id uuid; members integer;
begin
  if not exists(select 1 from syndicate_members where syndicate_id = p_syndicate and player_id = p_inviter) then raise exception 'Only a member can invite'; end if;
  if p_inviter = p_invitee then raise exception 'Choose another player'; end if;
  select count(*) into members from syndicate_members where syndicate_id = p_syndicate;
  if members >= 3 then raise exception 'A Syndicate can have at most three players'; end if;
  insert into syndicate_invites(syndicate_id,inviter_id,invitee_id) values(p_syndicate,p_inviter,p_invitee) on conflict(syndicate_id,invitee_id) do update set status='pending', responded_at=null returning id into invite_id;
  return invite_id;
end;
$fn$;

create or replace function respond_syndicate_invite(p_invite uuid, p_player uuid, p_accept boolean) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare invite syndicate_invites; members integer;
begin
  select * into invite from syndicate_invites where id = p_invite and invitee_id = p_player and status = 'pending' for update;
  if invite.id is null then raise exception 'Invite unavailable'; end if;
  if p_accept then
    select count(*) into members from syndicate_members where syndicate_id = invite.syndicate_id;
    if members >= 3 then raise exception 'A Syndicate can have at most three players'; end if;
    insert into syndicate_members(syndicate_id,player_id) values(invite.syndicate_id,p_player) on conflict do nothing;
    update syndicate_invites set status='accepted', responded_at=now() where id=p_invite;
  else update syndicate_invites set status='rejected', responded_at=now() where id=p_invite; end if;
  return jsonb_build_object('invite_id',p_invite,'status',case when p_accept then 'accepted' else 'rejected' end);
end;
$fn$;

create or replace function update_association_indicators() returns integer
language plpgsql security definer set search_path = public as $fn$
declare changed integer := 0; pair record; a uuid; b uuid;
begin
  for pair in select actor_id, target_id from game_events where actor_id is not null and target_id is not null and created_at > now() - interval '7 days' and actor_id <> target_id loop
    a := least(pair.actor_id,pair.target_id); b := greatest(pair.actor_id,pair.target_id);
    insert into association_pairs(player_a_id,player_b_id,cooperation_count,diminishing_multiplier,last_cooperated_at)
      values(a,b,1,1,now()) on conflict(player_a_id,player_b_id) do update set cooperation_count=association_pairs.cooperation_count+1, diminishing_multiplier=greatest(0.4,association_pairs.diminishing_multiplier-0.05), last_cooperated_at=now();
    changed := changed + 1;
  end loop;
  return changed;
end;
$fn$;

create or replace view public_association_pairs with (security_invoker = true) as
select player_a_id,player_b_id,cooperation_count,diminishing_multiplier,last_cooperated_at
from association_pairs where cooperation_count >= 2;
grant select on public_association_pairs to anon, authenticated;