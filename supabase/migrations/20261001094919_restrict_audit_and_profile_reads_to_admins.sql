-- Admin-only access, enforced by the database instead of by "is signed in".
--
-- Before this, "admins read audit log" and "admins read all profiles" only
-- checked auth.role() = 'authenticated', so any signed-in account (even one
-- with no admin_profiles row) could read the whole audit log and every
-- admin's profile, directly or through log_entries. And "admins write
-- centers", a policy from before set_center_status / adjust_center_occupancy
-- existed, let any signed-in user insert, update or delete evacuation_centers
-- directly, skipping the capacity rules and the audit trail those functions
-- enforce.

-- 1. is_admin(): true when the caller has an admin_profiles row.
--
-- SECURITY DEFINER is required, not just convenient: the admin_profiles
-- policy below calls it, and a function that read admin_profiles with the
-- caller's rights would trigger that same policy again (infinite recursion).
-- Run as the owner, which bypasses RLS, it just looks the row up. search_path
-- is pinned to empty and every name is schema-qualified, so a caller cannot
-- shadow a table or function. STABLE lets the planner evaluate it once per
-- statement rather than once per row.
create function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (select 1 from public.admin_profiles ap where ap.admin_id = auth.uid());
$function$;

-- New functions in public are executable by PUBLIC, anon, authenticated and
-- service_role by default. Only signed-in users ever evaluate these policies
-- (they apply to the authenticated role alone), and service_role bypasses RLS.
revoke all on function public.is_admin() from public, anon, service_role;
grant execute on function public.is_admin() to authenticated;

-- 2. Reads of the audit log and of admin profiles need an admin.
--
-- The policies move from "to public" to "to authenticated". Left on public,
-- they would also be evaluated for anon, which cannot execute is_admin(), so
-- an anonymous read would fail with "permission denied for function" instead
-- of simply returning nothing. This also covers log_entries, a
-- security_invoker view over both tables. (select ...) makes the planner
-- evaluate is_admin() once per query, not once per row.
alter policy "admins read audit log" on public.admin_updates
  to authenticated
  using ((select public.is_admin()));

alter policy "admins read all profiles" on public.admin_profiles
  to authenticated
  using ((select public.is_admin()));

-- 3. evacuation_centers is written only through set_center_status and
-- adjust_center_occupancy (SECURITY DEFINER, owned by postgres, which
-- bypasses RLS), exactly as segment_status is written only through
-- set_segment_status. The leftover direct-write policy goes. Everyone can
-- still read centers ("public read centers").
drop policy "admins write centers" on public.evacuation_centers;
