-- A syndicate has three total seats. Pending invitations reserve a seat so one
-- member cannot invite an unlimited number of players before anyone responds.
create or replace function invite_to_syndicate(p_syndicate uuid, p_inviter uuid, p_invitee uuid) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare invite_id uuid; occupied integer;
begin
  if not exists(select 1 from syndicate_members where syndicate_id = p_syndicate and player_id = p_inviter) then raise exception 'Only a member can invite'; end if;
  if p_inviter = p_invitee then raise exception 'Choose another player'; end if;
  if exists(select 1 from syndicate_members where syndicate_id = p_syndicate and player_id = p_invitee) then raise exception 'This player is already a member'; end if;
  if exists(select 1 from syndicate_invites where syndicate_id = p_syndicate and invitee_id = p_invitee and status = 'pending') then raise exception 'This player already has a pending invitation'; end if;
  select count(*) into occupied from syndicate_members where syndicate_id = p_syndicate;
  select occupied + count(*) into occupied from syndicate_invites where syndicate_id = p_syndicate and status = 'pending';
  if occupied >= 3 then raise exception 'All three syndicate seats are filled or reserved'; end if;
  insert into syndicate_invites(syndicate_id,inviter_id,invitee_id,status) values(p_syndicate,p_inviter,p_invitee,'pending') returning id into invite_id;
  return invite_id;
end;
$fn$;