-- Send heartbeat updates to connected leaderboard clients immediately.
do $$
begin
  alter publication supabase_realtime add table public.player_presence;
exception
  when duplicate_object then null;
end;
$$;