create table if not exists stock_price_history (
  id uuid primary key default gen_random_uuid(),
  stock_player_id uuid not null references players(id) on delete cascade,
  price numeric(10,2) not null,
  volume_24h integer not null default 0,
  week integer not null default 0,
  recorded_at timestamptz not null default now()
);

create index if not exists stock_price_history_lookup on stock_price_history(stock_player_id, recorded_at desc);
alter table stock_price_history enable row level security;
drop policy if exists "public stock price history" on stock_price_history;
create policy "public stock price history" on stock_price_history for select using (true);
grant select on stock_price_history, institution_terms, council_terms, votes, world_events to anon, authenticated;

create or replace function record_stock_price_history() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  if tg_op = 'INSERT' or new.price is distinct from old.price then
    insert into stock_price_history(stock_player_id,price,volume_24h,week)
    values(new.player_id,new.price,new.volume_24h,coalesce((select current_week from season_config where id=1),0));
  end if;
  return new;
end; $$;

drop trigger if exists stocks_price_history on stocks;
create trigger stocks_price_history after insert or update of price on stocks
for each row execute function record_stock_price_history();

insert into stock_price_history(stock_player_id,price,volume_24h,week)
select s.player_id,s.price,s.volume_24h,coalesce((select current_week from season_config where id=1),0)
from stocks s where not exists(select 1 from stock_price_history h where h.stock_player_id=s.player_id);

drop policy if exists "council laws public when enacted" on council_laws;
create policy "council laws public when enacted" on council_laws for select using (
  status <> 'proposed'
  or proposed_by = auth_player_id()
  or cosigned_by = auth_player_id()
  or exists(select 1 from council_terms where week = council_laws.week and holder_id = auth_player_id())
);
