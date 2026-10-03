-- Catch-up: records a change that was made directly in production (outside
-- the migration history) between 20260925135526 and this migration. It was
-- NOT run from this file: it is recorded as already applied with
-- `supabase migration repair 20260925142358 --status applied`.
-- Definitions below are the catalog's own output (pg_get_constraintdef,
-- pg_get_viewdef), and rebuilding every migration into a scratch schema
-- matches production exactly.
--
-- What changed: evacuation_centers gained updated_by (the admin who last
-- changed the center), and map_evacuation_centers now exposes updated_at and
-- updated_by, for the web Centers tab's "last updated" column.

alter table public.evacuation_centers add column updated_by uuid;

alter table public.evacuation_centers add constraint evacuation_centers_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.admin_profiles(admin_id);

create or replace view public.map_evacuation_centers as
 SELECT ec.center_id,
    ec.center_name,
    ec.max_capacity,
    ec.current_occupancy,
    ec.current_status,
    n.latitude,
    n.longitude,
    n.in_scope,
    ec.updated_at,
    ec.updated_by
   FROM public.evacuation_centers ec
     JOIN public.nodes n ON n.node_id = ec.node_id;
