alter table trade_contracts enable row level security; alter table player_artifacts enable row level security; alter table rumors enable row level security; alter table investigations enable row level security; alter table complaints enable row level security; alter table prediction_bets enable row level security; alter table predictions enable row level security; alter table council_ballots enable row level security;
create policy "contract parties only" on trade_contracts for select using (offerer_id = auth_player_id() or recipient_id = auth_player_id());
create policy "artifact owner only" on player_artifacts for select using (player_id = auth_player_id());
create policy "rumor visibility" on rumors for select using (resolved or publisher_id = auth_player_id() or target_id = auth_player_id());
create policy "investigation parties" on investigations for select using (investigator_id = auth_player_id() or target_id = auth_player_id());
create policy "complaints public" on complaints for select using (status <> 'open' or filer_id = auth_player_id());
create policy "prediction catalog public" on predictions for select using (true);
create policy "prediction bet owner" on prediction_bets for select using (bettor_id = auth_player_id());
create policy "public council ballots" on council_ballots for select using (true);
