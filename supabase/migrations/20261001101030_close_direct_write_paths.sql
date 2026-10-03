-- Close the remaining direct-write paths. Every write to this schema now goes
-- through a SECURITY DEFINER function that checks is_admin()/auth.uid() and
-- writes the audit trail itself (set_segment_status, set_center_status,
-- adjust_center_occupancy; the functions are owned by postgres, so they never
-- needed the API roles to hold any write privilege). Nothing else should be
-- able to write, so row level security should not be the only thing saying so.

-- 1. The last direct-write policy. "admins insert audit log" only checked
-- auth.role() = 'authenticated', so any signed-in user, admin or not, could
-- insert a forged row into admin_updates and have it appear in the audit log.
-- All real audit rows come from the three functions above.
drop policy "admins insert audit log" on public.admin_updates;

-- 2. Take the write privileges away from the API roles. Until now six tables
-- (admin_profiles, admin_updates, edges, evacuation_centers, ledger_meta,
-- nodes) granted INSERT/UPDATE/DELETE/TRUNCATE to anon and authenticated,
-- leaving row level security as the only guard (and TRUNCATE is not subject
-- to RLS at all). segment_status and the views were already read-only.
-- "all tables" includes views. SELECT, REFERENCES, TRIGGER and MAINTAIN are
-- left as they were, and service_role and the owner are untouched.
revoke insert, update, delete, truncate on all tables in schema public from anon, authenticated;

-- 3. New tables and views stop getting those privileges automatically.
-- Supabase's defaults for postgres (the role that runs migrations, and so
-- owns whatever they create) granted every privilege on new relations in
-- public to anon and authenticated. Objects created by migrations now start
-- read-only for them, so a future table cannot ship writable by accident.
--
-- Not changed, and not changeable from here: the matching defaults for objects
-- created by the supabase_admin role (postgres is not a member of it), and the
-- default grants on sequences and functions. New tables still get SELECT, so
-- remember to enable row level security on each new one.
alter default privileges for role postgres in schema public
  revoke insert, update, delete, truncate on tables from anon, authenticated;
