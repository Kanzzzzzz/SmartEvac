-- Baseline: the SmartEvac production schema (public) as it existed on
-- 2026-09-25, before this project had any migrations. Everything here was
-- previously created ad hoc in the Supabase SQL Editor.
--
-- Generated from the live database's own catalog, not written by hand: every
-- definition below is the output of Postgres's introspection functions
-- (information_schema.columns, format_type, pg_get_expr, pg_get_constraintdef,
-- pg_get_indexdef, pg_get_functiondef, pg_get_viewdef, pg_policies, aclexplode),
-- read with search_path = pg_catalog so every name is schema-qualified.
-- `supabase db pull` could not be used: it needs Docker, which is not installed.
--
-- Recorded as already applied in the remote migration history
-- (supabase migration repair 20260924000000 --status applied), so
-- `supabase db push` will not try to run it against production again.
--
-- Deliberately NOT included (platform-managed, identical on every Supabase
-- project, or not schema):
--   * extensions (pgcrypto, uuid-ossp, pg_stat_statements, supabase_vault)
--   * the auth, storage, realtime, extensions and other Supabase schemas
--     (checked: no custom triggers, functions, buckets or policies there)
--   * the public schema itself and its ACL
--   * default privileges held by supabase_admin (postgres cannot set them)
--   * data, including identity sequence positions (seed.sql holds the data)
-- There are no triggers, rules, custom types, comments or publications in
-- public to capture.


-- ==========================================================================
-- Tables (columns from information_schema.columns; types via format_type, defaults and generated expressions via pg_get_expr)
-- ==========================================================================

create table public.admin_profiles (
  admin_id uuid not null,
  admin_name text not null,
  role text default 'operator'::text not null,
  created_at timestamp with time zone default now() not null
);

create table public.admin_updates (
  update_id bigint generated always as identity (sequence name public.admin_updates_update_id_seq start with 1 increment by 1 minvalue 1 maxvalue 9223372036854775807 cache 1),
  admin_id uuid,
  target_type text not null,
  target_id text not null,
  update_action text not null,
  old_value text,
  new_value text,
  source text default 'web'::text not null,
  ledger_version bigint not null,
  "timestamp" timestamp with time zone default now() not null
);

create table public.edges (
  edge_id bigint generated always as identity (sequence name public.edges_edge_id_seq start with 1 increment by 1 minvalue 1 maxvalue 9223372036854775807 cache 1),
  source_node_id text not null,
  target_node_id text not null,
  road_name text,
  way_id text,
  base_weight double precision not null
);

create table public.evacuation_centers (
  center_id bigint generated always as identity (sequence name public.evacuation_centers_center_id_seq start with 1 increment by 1 minvalue 1 maxvalue 9223372036854775807 cache 1),
  node_id text not null,
  center_name text not null,
  max_capacity integer not null,
  current_occupancy integer default 0 not null,
  current_status text default 'open'::text not null,
  updated_at timestamp with time zone default now() not null
);

create table public.ledger_meta (
  id boolean default true not null,
  current_version bigint default 0 not null,
  last_published_at timestamp with time zone,
  graph_version text default 'poblacion-v1'::text not null
);

create table public.nodes (
  node_id text not null,
  latitude double precision not null,
  longitude double precision not null,
  is_shelter boolean default false not null,
  in_scope boolean generated always as (((abs((latitude - (10.9500504)::double precision)) <= ((1.25 / 111.32))::double precision) AND (abs((longitude - (122.5028526)::double precision)) <= ((1.25)::double precision / ((111.32)::double precision * GREATEST(LEAST(abs(cos(radians((10.9500504)::double precision))), (1.0)::double precision), (0.000001)::double precision)))))) stored
);

create table public.segment_status (
  segment_id text not null,
  road_name text,
  way_id text,
  status text not null,
  reason text,
  updated_by uuid,
  updated_at timestamp with time zone default now() not null,
  expires_at timestamp with time zone
);


-- ==========================================================================
-- Primary key, unique and check constraints (pg_get_constraintdef)
-- ==========================================================================

alter table public.admin_profiles add constraint admin_profiles_pkey PRIMARY KEY (admin_id);

alter table public.admin_profiles add constraint admin_profiles_role_check CHECK ((role = ANY (ARRAY['operator'::text, 'commander'::text, 'center_manager'::text, 'field_responder'::text])));

alter table public.admin_updates add constraint admin_updates_pkey PRIMARY KEY (update_id);

alter table public.admin_updates add constraint admin_updates_source_check CHECK ((source = ANY (ARRAY['web'::text, 'mobile'::text])));

alter table public.admin_updates add constraint admin_updates_target_type_check CHECK ((target_type = ANY (ARRAY['road'::text, 'center'::text, 'account'::text])));

alter table public.edges add constraint edges_pkey PRIMARY KEY (edge_id);

alter table public.edges add constraint edges_source_node_id_target_node_id_key UNIQUE (source_node_id, target_node_id);

alter table public.evacuation_centers add constraint evacuation_centers_current_status_check CHECK ((current_status = ANY (ARRAY['open'::text, 'full'::text, 'closed'::text])));

alter table public.evacuation_centers add constraint evacuation_centers_pkey PRIMARY KEY (center_id);

alter table public.ledger_meta add constraint ledger_meta_id_check CHECK (id);

alter table public.ledger_meta add constraint ledger_meta_pkey PRIMARY KEY (id);

alter table public.nodes add constraint nodes_pkey PRIMARY KEY (node_id);

alter table public.segment_status add constraint segment_status_pkey PRIMARY KEY (segment_id);

alter table public.segment_status add constraint segment_status_status_check CHECK ((status = ANY (ARRAY['blocked'::text, 'flooded'::text, 'damaged'::text])));


-- ==========================================================================
-- Foreign keys (pg_get_constraintdef), after every table exists
-- ==========================================================================

alter table public.admin_profiles add constraint admin_profiles_admin_id_fkey FOREIGN KEY (admin_id) REFERENCES auth.users(id) ON DELETE CASCADE;

alter table public.admin_updates add constraint admin_updates_admin_id_fkey FOREIGN KEY (admin_id) REFERENCES public.admin_profiles(admin_id);

alter table public.edges add constraint edges_source_node_id_fkey FOREIGN KEY (source_node_id) REFERENCES public.nodes(node_id);

alter table public.edges add constraint edges_target_node_id_fkey FOREIGN KEY (target_node_id) REFERENCES public.nodes(node_id);

alter table public.evacuation_centers add constraint evacuation_centers_node_id_fkey FOREIGN KEY (node_id) REFERENCES public.nodes(node_id);

alter table public.segment_status add constraint segment_status_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.admin_profiles(admin_id);


-- ==========================================================================
-- Indexes not backing a constraint (pg_get_indexdef)
-- ==========================================================================

CREATE INDEX idx_edges_road_name ON public.edges USING btree (road_name);

CREATE INDEX idx_nodes_in_scope ON public.nodes USING btree (in_scope);


-- ==========================================================================
-- Functions (pg_get_functiondef)
-- ==========================================================================

CREATE OR REPLACE FUNCTION public.bump_ledger_version()
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  new_version bigint;
begin
  update ledger_meta
    set current_version = current_version + 1,
        last_published_at = now()
    where id = true
    returning current_version into new_version;
  return new_version;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_segment_status(p_segment_id text, p_status text, p_reason text DEFAULT NULL::text)
 RETURNS TABLE(segment_id text, status text, ledger_version bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_admin uuid := auth.uid();
  v_old_status text;
  v_new_version bigint;
  v_first text;
  v_second text;
  v_segment_id text;
begin
  -- Normalize to canonical order (smaller node id first) before anything else
  -- uses the id, so a caller that sends the nodes reversed still hits the same
  -- segment_status row that map_road_segments joins on. The comparison is the
  -- same text comparison, in the same collation, as the view's
  -- `source_node_id < target_node_id`. p_segment_id is not used after this.
  if p_segment_id is null or p_segment_id !~ '^[^|]+\|[^|]+$' then
    raise exception 'Invalid segment_id: %', p_segment_id;
  end if;
  v_first := split_part(p_segment_id, '|', 1);
  v_second := split_part(p_segment_id, '|', 2);
  if v_first > v_second then
    v_segment_id := v_second || '|' || v_first;
  else
    v_segment_id := v_first || '|' || v_second;
  end if;

  if v_admin is null then
    raise exception 'Not authenticated';
  end if;

  if p_status not in ('open', 'blocked', 'flooded', 'damaged') then
    raise exception 'Invalid status: %', p_status;
  end if;

  if not exists (
    select 1 from edges
    where source_node_id || '|' || target_node_id = v_segment_id
       or target_node_id || '|' || source_node_id = v_segment_id
  ) then
    raise exception 'Unknown segment_id: %', v_segment_id;
  end if;

  -- Qualified: an unqualified `status` is ambiguous with the RETURNS TABLE column.
  select ss.status into v_old_status from segment_status ss where ss.segment_id = v_segment_id;
  v_old_status := coalesce(v_old_status, 'open');

  if p_status = 'open' then
    delete from segment_status where segment_status.segment_id = v_segment_id;
  else
    insert into segment_status (segment_id, status, reason, updated_by, updated_at)
    values (v_segment_id, p_status, p_reason, v_admin, now())
    -- By constraint name: `on conflict (segment_id)` is ambiguous with the RETURNS TABLE column.
    on conflict on constraint segment_status_pkey do update
      set status = excluded.status, reason = excluded.reason,
          updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  end if;

  v_new_version := bump_ledger_version();

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'road', v_segment_id, 'SEGMENT_STATUS_CHANGED', v_old_status, p_status, 'web', v_new_version);

  return query select v_segment_id, p_status, v_new_version;
end;
$function$;


-- ==========================================================================
-- Views (pg_get_viewdef)
-- ==========================================================================

create view public.edges_in_scope as
 SELECT e.edge_id,
    e.source_node_id,
    e.target_node_id,
    e.road_name,
    e.way_id,
    e.base_weight,
    sn.in_scope OR tn.in_scope AS in_scope
   FROM public.edges e
     JOIN public.nodes sn ON sn.node_id = e.source_node_id
     JOIN public.nodes tn ON tn.node_id = e.target_node_id;

create view public.map_evacuation_centers as
 SELECT ec.center_id,
    ec.center_name,
    ec.max_capacity,
    ec.current_occupancy,
    ec.current_status,
    n.latitude,
    n.longitude,
    n.in_scope
   FROM public.evacuation_centers ec
     JOIN public.nodes n ON n.node_id = ec.node_id;

create view public.map_road_segments as
 SELECT e.edge_id,
    e.source_node_id,
    e.target_node_id,
    (e.source_node_id || '|'::text) || e.target_node_id AS segment_id,
    e.road_name,
    e.way_id,
    e.base_weight,
    sn.latitude AS source_lat,
    sn.longitude AS source_lng,
    tn.latitude AS target_lat,
    tn.longitude AS target_lng,
    sn.in_scope OR tn.in_scope AS in_scope,
    COALESCE(ss.status, 'open'::text) AS status,
    ss.reason,
    ss.updated_by,
    ss.updated_at
   FROM public.edges e
     JOIN public.nodes sn ON sn.node_id = e.source_node_id
     JOIN public.nodes tn ON tn.node_id = e.target_node_id
     LEFT JOIN public.segment_status ss ON ss.segment_id = ((e.source_node_id || '|'::text) || e.target_node_id)
  WHERE e.source_node_id < e.target_node_id;


-- ==========================================================================
-- Row level security
-- ==========================================================================

alter table public.admin_profiles enable row level security;

alter table public.admin_updates enable row level security;

alter table public.edges enable row level security;

alter table public.evacuation_centers enable row level security;

alter table public.ledger_meta enable row level security;

alter table public.nodes enable row level security;

alter table public.segment_status enable row level security;


-- ==========================================================================
-- Policies (pg_policies)
-- ==========================================================================

create policy "admins read all profiles" on public.admin_profiles as permissive for select to public using ((auth.role() = 'authenticated'::text));

create policy "admins insert audit log" on public.admin_updates as permissive for insert to public with check ((auth.role() = 'authenticated'::text));

create policy "admins read audit log" on public.admin_updates as permissive for select to public using ((auth.role() = 'authenticated'::text));

create policy "public read edges" on public.edges as permissive for select to public using (true);

create policy "admins write centers" on public.evacuation_centers as permissive for all to public using ((auth.role() = 'authenticated'::text)) with check ((auth.role() = 'authenticated'::text));

create policy "public read centers" on public.evacuation_centers as permissive for select to public using (true);

create policy "public read ledger_meta" on public.ledger_meta as permissive for select to public using (true);

create policy "public read nodes" on public.nodes as permissive for select to public using (true);

create policy "public read segment_status" on public.segment_status as permissive for select to public using (true);


-- ==========================================================================
-- Table, view and sequence grants (aclexplode over the stored ACL; revoke first so the result does not depend on default privileges)
-- ==========================================================================

revoke all on table public.admin_profiles from public, anon, authenticated, service_role;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.admin_profiles to anon;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.admin_profiles to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.admin_profiles to service_role;

revoke all on table public.admin_updates from public, anon, authenticated, service_role;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.admin_updates to anon;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.admin_updates to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.admin_updates to service_role;

revoke all on sequence public.admin_updates_update_id_seq from public, anon, authenticated, service_role;
grant select, update, usage on sequence public.admin_updates_update_id_seq to anon;
grant select, update, usage on sequence public.admin_updates_update_id_seq to authenticated;
grant select, update, usage on sequence public.admin_updates_update_id_seq to service_role;

revoke all on table public.edges from public, anon, authenticated, service_role;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.edges to anon;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.edges to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.edges to service_role;

revoke all on sequence public.edges_edge_id_seq from public, anon, authenticated, service_role;
grant select, update, usage on sequence public.edges_edge_id_seq to anon;
grant select, update, usage on sequence public.edges_edge_id_seq to authenticated;
grant select, update, usage on sequence public.edges_edge_id_seq to service_role;

revoke all on table public.edges_in_scope from public, anon, authenticated, service_role;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.edges_in_scope to anon;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.edges_in_scope to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.edges_in_scope to service_role;

revoke all on table public.evacuation_centers from public, anon, authenticated, service_role;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.evacuation_centers to anon;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.evacuation_centers to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.evacuation_centers to service_role;

revoke all on sequence public.evacuation_centers_center_id_seq from public, anon, authenticated, service_role;
grant select, update, usage on sequence public.evacuation_centers_center_id_seq to anon;
grant select, update, usage on sequence public.evacuation_centers_center_id_seq to authenticated;
grant select, update, usage on sequence public.evacuation_centers_center_id_seq to service_role;

revoke all on table public.ledger_meta from public, anon, authenticated, service_role;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.ledger_meta to anon;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.ledger_meta to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.ledger_meta to service_role;

revoke all on table public.map_evacuation_centers from public, anon, authenticated, service_role;
grant maintain, references, select, trigger on table public.map_evacuation_centers to anon;
grant maintain, references, select, trigger on table public.map_evacuation_centers to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.map_evacuation_centers to service_role;

revoke all on table public.map_road_segments from public, anon, authenticated, service_role;
grant maintain, references, select, trigger on table public.map_road_segments to anon;
grant maintain, references, select, trigger on table public.map_road_segments to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.map_road_segments to service_role;

revoke all on table public.nodes from public, anon, authenticated, service_role;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.nodes to anon;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.nodes to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.nodes to service_role;

revoke all on table public.segment_status from public, anon, authenticated, service_role;
grant maintain, references, select, trigger on table public.segment_status to anon;
grant maintain, references, select, trigger on table public.segment_status to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.segment_status to service_role;


-- ==========================================================================
-- Function grants (aclexplode over proacl)
-- ==========================================================================

revoke all on function public.bump_ledger_version() from public, anon, authenticated, service_role;
grant execute on function public.bump_ledger_version() to public;
grant execute on function public.bump_ledger_version() to anon;
grant execute on function public.bump_ledger_version() to authenticated;
grant execute on function public.bump_ledger_version() to service_role;

revoke all on function public.set_segment_status(p_segment_id text, p_status text, p_reason text) from public, anon, authenticated, service_role;
grant execute on function public.set_segment_status(p_segment_id text, p_status text, p_reason text) to anon;
grant execute on function public.set_segment_status(p_segment_id text, p_status text, p_reason text) to authenticated;
grant execute on function public.set_segment_status(p_segment_id text, p_status text, p_reason text) to service_role;


-- ==========================================================================
-- Default privileges held by postgres in schema public (pg_default_acl)
-- ==========================================================================

alter default privileges for role postgres in schema public grant select, update, usage on sequences to anon;

alter default privileges for role postgres in schema public grant select, update, usage on sequences to authenticated;

alter default privileges for role postgres in schema public grant select, update, usage on sequences to postgres;

alter default privileges for role postgres in schema public grant select, update, usage on sequences to service_role;

alter default privileges for role postgres in schema public grant execute on functions to anon;

alter default privileges for role postgres in schema public grant execute on functions to authenticated;

alter default privileges for role postgres in schema public grant execute on functions to postgres;

alter default privileges for role postgres in schema public grant execute on functions to service_role;

alter default privileges for role postgres in schema public grant delete, insert, maintain, references, select, trigger, truncate, update on tables to anon;

alter default privileges for role postgres in schema public grant delete, insert, maintain, references, select, trigger, truncate, update on tables to authenticated;

alter default privileges for role postgres in schema public grant delete, insert, maintain, references, select, trigger, truncate, update on tables to postgres;

alter default privileges for role postgres in schema public grant delete, insert, maintain, references, select, trigger, truncate, update on tables to service_role;
