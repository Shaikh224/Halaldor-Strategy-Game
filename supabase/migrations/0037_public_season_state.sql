alter table season_config enable row level security;
drop policy if exists "public season state" on season_config;
create policy "public season state" on season_config for select using (true);