-- Nightly housekeeping at 09:00 UTC (3–4 am Central): fill the 90-day horizon, clear old home
-- addresses, purge last year's names. Scheduled jobs also count as database activity, which
-- helps keep a free-tier project from pausing.
create extension if not exists pg_cron with schema pg_catalog;

select cron.schedule('gather-nightly', '0 9 * * *', $$select public.run_nightly()$$);
