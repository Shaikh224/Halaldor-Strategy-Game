alter table halaldor_times_issues enable row level security;
drop policy if exists "public Times issues" on halaldor_times_issues;
create policy "public Times issues" on halaldor_times_issues for select using (true);
alter table halaldor_times_drafts enable row level security;
drop policy if exists "public Times drafts" on halaldor_times_drafts;
create policy "public Times drafts" on halaldor_times_drafts for select using (true);