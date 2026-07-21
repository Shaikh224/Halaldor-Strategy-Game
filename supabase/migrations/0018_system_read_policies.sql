-- Public prediction prompts are readable; individual bets remain private.
drop policy if exists "predictions are public" on public.predictions;
create policy "predictions are public" on public.predictions for select using (true);
