create or replace view my_player_state as
  select id, auth_user_id, display_name, ticker, coins, influence, credibility, evidence, ap_remaining_today, last_active_at, is_admin
  from players where auth_user_id = auth.uid();
