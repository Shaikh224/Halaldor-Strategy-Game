-- Supabase production enables pg_cron. Jobs are idempotent through job_runs.claim_job.
create extension if not exists pg_cron;
select cron.schedule('halaldor-daily', '5 18 * * *', $$select net.http_post(url := current_setting('app.settings.supabase_url') || '/functions/v1/process-daily', headers := jsonb_build_object('Content-Type','application/json'))$$);
select cron.schedule('halaldor-rumors', '15 * * * *', $$select net.http_post(url := current_setting('app.settings.supabase_url') || '/functions/v1/resolve-rumors', headers := jsonb_build_object('Content-Type','application/json'))$$);
select cron.schedule('halaldor-index', '20 18 * * *', $$select net.http_post(url := current_setting('app.settings.supabase_url') || '/functions/v1/calculate-index', headers := jsonb_build_object('Content-Type','application/json'))$$);
select cron.schedule('halaldor-weekly', '30 18 * * 0', $$select net.http_post(url := current_setting('app.settings.supabase_url') || '/functions/v1/process-weekly', headers := jsonb_build_object('Content-Type','application/json'))$$);
