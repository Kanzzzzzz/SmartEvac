-- Live refresh for the command center: publish row changes on ledger_meta
-- (bumped by every road, center and alert change) and help_requests.
-- Tables already in the publication are skipped. No policy or grant changes:
-- Realtime applies each subscriber's RLS, so help_requests rows reach only
-- admins ("admins read help_requests"); anon has no grant and no policy there.

do $$
declare
  t text;
begin
  foreach t in array array['ledger_meta', 'help_requests'] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
