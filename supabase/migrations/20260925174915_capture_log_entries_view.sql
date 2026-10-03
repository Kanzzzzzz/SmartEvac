-- Catch-up: records a view that was created directly in production (outside
-- the migration history) after 20260925152616. It was NOT run from this file:
-- it is recorded as already applied with
-- `supabase migration repair 20260925174915 --status applied`.
-- Definition and grants are the catalog's output (pg_get_viewdef, aclexplode),
-- so rebuilding every migration into a scratch schema matches production.
--
-- log_entries is the audit log (admin_updates) joined to admin names, newest
-- first, read by the web Log tab. As created it was an ordinary view: it ran
-- with its owner's rights, bypassing the RLS on admin_updates and
-- admin_profiles, so anon could read it. The next migration fixes that.

create view public.log_entries as
 SELECT au.update_id,
    au.admin_id,
    ap.admin_name,
    au.target_type,
    au.target_id,
    au.update_action,
    au.old_value,
    au.new_value,
    au.source,
    au.ledger_version,
    au."timestamp"
   FROM public.admin_updates au
     LEFT JOIN public.admin_profiles ap ON ap.admin_id = au.admin_id
  ORDER BY au."timestamp" DESC;

revoke all on table public.log_entries from public, anon, authenticated, service_role;
grant maintain, references, select, trigger on table public.log_entries to anon;
grant maintain, references, select, trigger on table public.log_entries to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.log_entries to service_role;
