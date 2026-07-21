-- Members must be able to see their own private roster and invitations, while
-- an invitee may see the inviting syndicate's name before deciding.
create or replace function has_pending_syndicate_invite(p_syndicate uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(
    select 1 from syndicate_invites invite
    where invite.syndicate_id = p_syndicate
      and invite.invitee_id = auth_player_id()
      and invite.status = 'pending'
  );
$$;

drop policy if exists "syndicates visible when exposed or member" on syndicates;
create policy "syndicates visible to members or invitees" on syndicates for select using (
  is_exposed or is_syndicate_member(id) or has_pending_syndicate_invite(id)
);

drop policy if exists "syndicate membership" on syndicate_members;
create policy "syndicate roster visible to members" on syndicate_members for select using (
  is_syndicate_member(syndicate_id) or syndicate_is_exposed(syndicate_id)
);

drop policy if exists "syndicate invites parties" on syndicate_invites;
create policy "syndicate invites visible to members and parties" on syndicate_invites for select using (
  inviter_id = auth_player_id()
  or invitee_id = auth_player_id()
  or is_syndicate_member(syndicate_id)
);