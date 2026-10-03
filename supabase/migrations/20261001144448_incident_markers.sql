-- Incident markers: a point on the map where an admin reports a hazard (for
-- now only fire). Display only: nothing reads them for routing. They are
-- independent of disaster_state, so a fire can be marked during a typhoon.

-- 1. The audit log gets a target type for them.
alter table public.admin_updates drop constraint admin_updates_target_type_check;
alter table public.admin_updates add constraint admin_updates_target_type_check
  check (target_type = any (array['road'::text, 'center'::text, 'account'::text, 'disaster'::text, 'incident'::text]));

-- 2. The markers. A marker is active until cleared; clearing keeps the row
-- (who cleared it and when) instead of deleting it.
create table public.incident_markers (
  marker_id bigint generated always as identity,
  hazard_type text not null default 'fire',
  latitude double precision not null,
  longitude double precision not null,
  note text,
  active boolean not null default true,
  created_by uuid not null,
  created_at timestamp with time zone not null default now(),
  cleared_by uuid,
  cleared_at timestamp with time zone,
  constraint incident_markers_pkey primary key (marker_id),
  constraint incident_markers_hazard_type_check check (hazard_type = 'fire'),
  constraint incident_markers_latitude_check check (latitude between -90 and 90),
  constraint incident_markers_longitude_check check (longitude between -180 and 180),
  constraint incident_markers_note_check check (note is null or char_length(btrim(note)) between 1 and 500),
  -- Active means not cleared; cleared means both who and when are recorded.
  constraint incident_markers_cleared_check check (
    (active and cleared_by is null and cleared_at is null)
    or (not active and cleared_by is not null and cleared_at is not null)),
  constraint incident_markers_created_by_fkey foreign key (created_by) references public.admin_profiles(admin_id),
  constraint incident_markers_cleared_by_fkey foreign key (cleared_by) references public.admin_profiles(admin_id)
);

-- The map and the Alerts tab only ever ask for the active ones.
create index incident_markers_active_idx on public.incident_markers (created_at desc) where active;

-- Everyone may read them, anonymous included (residents' phones will need
-- them); nobody writes them directly.
alter table public.incident_markers enable row level security;

create policy "public read incident_markers" on public.incident_markers
  as permissive for select to anon, authenticated using (true);

revoke all on table public.incident_markers from anon, authenticated;
grant select on table public.incident_markers to anon, authenticated;
-- The identity sequence would otherwise get Supabase's default sequence
-- grants (usage, select, update) for the API roles; only the functions
-- below, running as the owner, insert rows.
revoke all on sequence public.incident_markers_marker_id_seq from anon, authenticated;

-- 3. Placing a marker. Standard checks (signed in, an admin, owner rights,
-- pinned search_path), any admin may call it (like the road functions).
-- Every incident_markers column reference is qualified (im.): the RETURNS
-- TABLE columns share their names.
create function public.place_incident_marker(
  p_latitude double precision,
  p_longitude double precision,
  p_note text default null,
  p_hazard text default 'fire')
returns table(marker_id bigint, hazard_type text, latitude double precision, longitude double precision, note text, created_at timestamp with time zone, ledger_version bigint)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_note text := nullif(btrim(p_note), '');
  v_row incident_markers%rowtype;
  v_new_version bigint;
begin
  if v_admin is null then
    raise exception 'Not authenticated';
  end if;
  if not exists (select 1 from admin_profiles ap where ap.admin_id = v_admin) then
    raise exception 'Not an admin';
  end if;
  if p_hazard is distinct from 'fire' then
    raise exception 'Invalid hazard: % (only fire can be marked for now)', p_hazard;
  end if;
  if p_latitude is null or p_longitude is null
     or p_latitude not between -90 and 90 or p_longitude not between -180 and 180 then
    raise exception 'Invalid location: %, %', p_latitude, p_longitude;
  end if;
  if char_length(v_note) > 500 then
    raise exception 'Note must be 500 characters or fewer';
  end if;

  insert into incident_markers as im (hazard_type, latitude, longitude, note, created_by)
  values (p_hazard, p_latitude, p_longitude, v_note, v_admin)
  returning im.* into v_row;

  v_new_version := bump_ledger_version();

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'incident', v_row.marker_id::text, 'INCIDENT_MARKER_PLACED', null,
          format('%s at %s, %s', p_hazard, round(p_latitude::numeric, 6), round(p_longitude::numeric, 6)),
          'web', v_new_version);

  return query select v_row.marker_id, v_row.hazard_type, v_row.latitude, v_row.longitude, v_row.note, v_row.created_at, v_new_version;
end;
$function$;

-- 4. Clearing a marker. Same checks, any admin. Clearing one that is already
-- cleared changes nothing and writes nothing.
create function public.clear_incident_marker(p_marker_id bigint)
returns table(marker_id bigint, active boolean, changed boolean, ledger_version bigint)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_row incident_markers%rowtype;
  v_new_version bigint;
begin
  if v_admin is null then
    raise exception 'Not authenticated';
  end if;
  if not exists (select 1 from admin_profiles ap where ap.admin_id = v_admin) then
    raise exception 'Not an admin';
  end if;

  select im.* into v_row from incident_markers im where im.marker_id = p_marker_id for update;
  if not found then
    raise exception 'Unknown marker_id: %', p_marker_id;
  end if;

  if not v_row.active then
    return query select p_marker_id, false, false, (select lm.current_version from ledger_meta lm);
    return;
  end if;

  update incident_markers im
    set active = false, cleared_by = v_admin, cleared_at = now()
    where im.marker_id = p_marker_id;

  v_new_version := bump_ledger_version();

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'incident', p_marker_id::text, 'INCIDENT_MARKER_CLEARED', 'active', 'cleared', 'web', v_new_version);

  return query select p_marker_id, false, true, v_new_version;
end;
$function$;

-- Signed-in users only (admins are checked inside).
revoke all on function public.place_incident_marker(double precision, double precision, text, text) from public, anon, service_role;
grant execute on function public.place_incident_marker(double precision, double precision, text, text) to authenticated;
revoke all on function public.clear_incident_marker(bigint) from public, anon, service_role;
grant execute on function public.clear_incident_marker(bigint) to authenticated;
