create table if not exists admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table admin_users enable row level security;
drop policy if exists "admins can read own admin record" on admin_users;
create policy "admins can read own admin record" on admin_users for select using (user_id = auth.uid());
create or replace function is_admin_user() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from admin_users where user_id = auth.uid());
$$;
insert into admin_users(user_id)
select id from auth.users where lower(email) = lower('admin@gmail.com')
on conflict (user_id) do nothing;