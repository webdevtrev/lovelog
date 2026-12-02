-- =============================================================================
-- Love Log — run purge-photos every hour (pg_cron + pg_net)
-- =============================================================================
-- One-time setup before running this file (SQL editor, not committed to git):
--
--   select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
--   select vault.create_secret('<service-role key>',               'service_role_key');
--
-- and deploy the function:  supabase functions deploy purge-photos --no-verify-jwt
-- =============================================================================

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Re-runnable: replace the job if it already exists.
select cron.unschedule(jobid) from cron.job where jobname = 'purge-review-photos';

select cron.schedule(
  'purge-review-photos',
  '17 * * * *',                       -- hourly, off the top of the hour
  $$
  select net.http_post(
    url     := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
               || '/functions/v1/purge-photos',
    headers := jsonb_build_object(
                 'Content-Type',  'application/json',
                 'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets
                                               where name = 'service_role_key')),
    body    := '{}'::jsonb,
    timeout_milliseconds := 60000
  );
  $$
);

-- Health check for the admin tool: anything stuck after repeated attempts.
create or replace function public.admin_purge_backlog()
returns table (queued bigint, stuck bigint, oldest timestamptz)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return query
  select count(*), count(*) filter (where attempts >= 5), min(queued_at)
  from public.storage_purge_queue;
end $$;

revoke execute on function public.admin_purge_backlog() from public, anon;
grant execute on function public.admin_purge_backlog() to authenticated;
