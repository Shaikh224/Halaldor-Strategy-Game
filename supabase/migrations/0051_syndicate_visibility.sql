-- The syndicate_members RLS policy references the syndicates table, but players
-- had no SELECT grant on syndicates, so the policy subquery failed and exposed
-- syndicates stayed invisible. Grant read gated by its own RLS: a syndicate row
-- is visible to its members always, and to everyone once exposed.
grant select on syndicates to anon, authenticated;
alter table syndicates enable row level security;
drop policy if exists "syndicates visible when exposed or member" on syndicates;
create policy "syndicates visible when exposed or member" on syndicates for select using (
  is_exposed or exists(select 1 from syndicate_members m where m.syndicate_id = syndicates.id and m.player_id = auth_player_id())
);
