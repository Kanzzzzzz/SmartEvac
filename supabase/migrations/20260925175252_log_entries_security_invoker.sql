-- log_entries was an ordinary view, so it ran with its owner's (postgres)
-- rights and skipped the RLS on admin_updates and admin_profiles. Both only
-- allow signed-in reads, yet anyone with the public anon key could read the
-- whole audit log, admin names included, through this view.
--
-- security_invoker makes the view run with the caller's rights, so the
-- tables' own RLS applies: exactly what reading admin_updates directly gives.
-- Signed-in admins (the web Log tab) still see every row with its admin name.
-- anon also loses all privileges on the view, so it is refused outright
-- rather than just seeing zero rows.
alter view public.log_entries set (security_invoker = true);

revoke all on table public.log_entries from anon;
