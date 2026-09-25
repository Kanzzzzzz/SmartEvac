-- 1. bump_ledger_version() is SECURITY DEFINER and was executable by PUBLIC,
--    anon and authenticated, so anyone holding the public anon key could call
--    /rest/v1/rpc/bump_ledger_version and advance ledger_meta.current_version
--    (which clients treat as "the road network changed") without changing
--    anything. Its only caller is set_segment_status(), itself SECURITY
--    DEFINER and owned by postgres, so inside it the call runs as postgres and
--    is unaffected by this revoke. postgres (owner) and service_role keep
--    EXECUTE.
revoke all on function public.bump_ledger_version() from public, anon, authenticated;

-- 2. edges_in_scope is unused: map_road_segments replaced it for the web map,
--    nothing in the database depends on it (checked pg_depend, function
--    bodies, policies and view definitions), and neither app queries it. It
--    also still granted INSERT/UPDATE/DELETE/TRUNCATE to anon and
--    authenticated. No CASCADE: if anything did depend on it, fail loudly.
drop view public.edges_in_scope;
