create extension if not exists pgcrypto;

create table if not exists game_config (key text primary key, value jsonb not null, description text, updated_at timestamptz default now());
create table if not exists feature_flags (key text primary key, enabled boolean default true, description text);
create table if not exists action_costs (action_key text primary key, ap_cost integer not null, requires_flag text references feature_flags(key), active boolean default true);
create table if not exists season_config (id integer primary key default 1 check (id = 1), season_number integer default 1, started_at timestamptz, ends_at timestamptz, current_week integer default 0, is_paused boolean default false, is_finale boolean default false);
create table if not exists players (id uuid primary key default gen_random_uuid(), auth_user_id uuid references auth.users unique, display_name text not null, ticker text unique not null check (length(ticker)=3), is_admin boolean default false, coins integer default 1000, influence integer default 100, credibility integer default 100, evidence integer default 3, ap_remaining_today integer default 8, ap_last_reset timestamptz default now(), last_active_at timestamptz default now(), npc_mode boolean default false, created_at timestamptz default now());
create table if not exists modifiers (id uuid primary key default gen_random_uuid(), target_type text not null, target_id uuid, modifier_type text not null, value_json jsonb not null, source text, applied_at timestamptz default now(), expires_at timestamptz not null);
create table if not exists game_events (id uuid primary key default gen_random_uuid(), event_type text not null, actor_id uuid references players(id), target_id uuid references players(id), metadata jsonb, week integer not null, visible_publicly boolean default true, created_at timestamptz default now());
create table if not exists stocks (player_id uuid primary key references players(id), price numeric(10,2) default 100, shares_outstanding integer default 100, previous_close numeric(10,2) default 100, volume_24h integer default 0, updated_at timestamptz default now());
create table if not exists shareholdings (id uuid primary key default gen_random_uuid(), holder_id uuid references players(id), stock_player_id uuid references players(id), shares integer not null check (shares > 0), avg_buy_price numeric(10,2) not null, unique(holder_id, stock_player_id));
create table if not exists trades (id uuid primary key default gen_random_uuid(), buyer_id uuid references players(id), seller_id uuid references players(id), stock_player_id uuid references players(id), shares integer not null, price_per_share numeric(10,2) not null, total_coins numeric(12,2) not null, fee_pct_applied numeric(5,2) default 0, trade_type text, executed_at timestamptz default now(), week integer not null);
create table if not exists index_snapshots (id uuid primary key default gen_random_uuid(), player_id uuid references players(id), week integer not null, day date not null, raw_score numeric(10,4) not null, rank integer not null, up_factors jsonb, down_factors jsonb, calculated_at timestamptz default now(), unique(player_id, day));
create table if not exists institution_terms (id uuid primary key default gen_random_uuid(), week integer not null, institution text not null, holder_id uuid references players(id), selection_method text, winning_bid integer, created_at timestamptz default now(), unique(week,institution));
create table if not exists lobby_bids (id uuid primary key default gen_random_uuid(), week integer not null, institution text not null, bidder_id uuid references players(id), influence_bid integer not null, placed_at timestamptz default now(), revealed boolean default false, unique(week,institution,bidder_id));
create table if not exists council_terms (id uuid primary key default gen_random_uuid(), week integer not null, seat_number integer not null check(seat_number in (1,2)), holder_id uuid references players(id), vote_count integer, created_at timestamptz default now(), unique(week,seat_number));
create table if not exists council_ballots (id uuid primary key default gen_random_uuid(), week integer not null, voter_id uuid references players(id), candidate_id uuid references players(id), cast_at timestamptz default now(), unique(week,voter_id));

insert into game_config(key,value,description) values
 ('ap_daily_allowance','8','Daily AP allowance; no rollover.'),
 ('active_window_start','"18:00"','Local active-window start.'),
 ('active_window_end','"23:59"','Local active-window end.'),
 ('index_weights','{"valuation":30,"portfolio":20,"reputation":20,"prediction":10,"institution":10,"investigation":10}','Hidden Index component weights.'),
 ('friction_curve','{"rank_1_2":3,"rank_3_4":1.5,"rank_5_6":0,"rank_7_8":-1}','Trading fee adjustment by public rank.')
on conflict(key) do nothing;
insert into feature_flags(key,enabled,description) values
 ('complaints',true,'Complaint review queue'),('syndicates',true,'Secret three-player syndicates'),('association_indicators',true,'Public repeated-cooperation signals'),('artifacts',true,'Expiring earned artifacts'),('world_events',true,'Weekly Finance-selected events') on conflict(key) do nothing;
insert into action_costs(action_key,ap_cost,requires_flag) values
 ('trade',1,null),('negotiate',1,null),('verify_rumor',1,null),('complaint',1,'complaints'),('predict',1,null),('lobby',2,null),('publish_rumor',2,null),('investigate',3,null) on conflict(action_key) do nothing;

-- RLS is enabled in the production setup after auth policies are installed. The key hidden fields
-- are intentionally not selected by player-facing views: raw Index scores, sealed bids, and unresolved classifications.
