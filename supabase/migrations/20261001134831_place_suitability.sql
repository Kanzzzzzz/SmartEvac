-- Which hazards each place can serve. A typhoon shelter needs a roof and room
-- to stay; an earthquake evacuation ground needs open space away from
-- buildings. The two overlap only partly, so they are separate flags.
-- (Fire is deliberately not covered here.)

-- 1. The flags. Existing rows get the defaults; step 2 sets the exceptions.
alter table public.evacuation_centers
  add column serves_typhoon boolean not null default true,
  add column serves_earthquake boolean not null default false;

-- 2. Seed.
--   Not typhoon shelters: Janiuay Pilot Elementary School, Saint Julian
--   Academy, Janiuay Plaza.
--   Earthquake grounds: all 8 schools and Janiuay Plaza. Janiuay Plaza Dome
--   (roofed), the covered gyms and the sports complex stay false for now.
update public.evacuation_centers
  set serves_typhoon = false
  where center_name in ('Janiuay Pilot Elementary School', 'Saint Julian Academy', 'Janiuay Plaza');

update public.evacuation_centers
  set serves_earthquake = true
  where center_name in (
    'West Visayas State University - Janiuay Campus',
    'Saint Julian Academy',
    'Quipot National High School',
    'Janiuay Pilot Elementary School',
    'Janiuay National Comprehensive High School',
    'Jibolo Elementary School',
    'Madong Central Elementary School',
    'Martin Tirador Memorial Elementary School',
    'Janiuay Plaza');

-- The seed matches by name, so check it hit exactly the intended places.
-- Skipped when the table is empty (a rebuild from migrations alone, before
-- seed.sql has loaded any centers).
do $check$
declare
  v_not_typhoon text;
  v_earthquake text;
begin
  if not exists (select 1 from public.evacuation_centers) then
    return;
  end if;
  select string_agg(center_name, ' | ' order by center_name) into v_not_typhoon
    from public.evacuation_centers where not serves_typhoon;
  select string_agg(center_name, ' | ' order by center_name) into v_earthquake
    from public.evacuation_centers where serves_earthquake;
  if v_not_typhoon is distinct from 'Janiuay Pilot Elementary School | Janiuay Plaza | Saint Julian Academy' then
    raise exception 'serves_typhoon seed did not match the expected centers: %', v_not_typhoon;
  end if;
  if v_earthquake is distinct from
     'Janiuay National Comprehensive High School | Janiuay Pilot Elementary School | Janiuay Plaza | Jibolo Elementary School | '
     'Madong Central Elementary School | Martin Tirador Memorial Elementary School | Quipot National High School | '
     'Saint Julian Academy | West Visayas State University - Janiuay Campus' then
    raise exception 'serves_earthquake seed did not match the expected centers: %', v_earthquake;
  end if;
end
$check$;

-- 3. Expose them on the map view, as the last two columns. CREATE OR REPLACE
-- keeps the view's existing grants; the write privileges are revoked again
-- anyway so the intended state is stated here.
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
    ec.updated_by,
    ec.serves_typhoon,
    ec.serves_earthquake
   FROM public.evacuation_centers ec
     JOIN public.nodes n ON n.node_id = ec.node_id;

revoke insert, update, delete, truncate on table public.map_evacuation_centers from anon, authenticated;

-- 4. The one way to change them. Same shape as set_center_status (signed in,
-- an admin, owner rights, pinned search_path, row lock, no-op writes nothing,
-- update + ledger bump + audit row in one transaction), plus commander only,
-- like set_active_disaster. Audit values list the hazards served:
-- "typhoon+earthquake", "typhoon", "earthquake" or "none".
--
-- Every column reference is qualified: the RETURNS TABLE columns share names
-- with evacuation_centers columns.
create function public.set_place_suitability(p_center_id bigint, p_serves_typhoon boolean, p_serves_earthquake boolean)
returns table(center_id bigint, serves_typhoon boolean, serves_earthquake boolean, changed boolean, ledger_version bigint)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_role text;
  v_center evacuation_centers%rowtype;
  v_old text;
  v_new text;
  v_new_version bigint;
begin
  if v_admin is null then
    raise exception 'Not authenticated';
  end if;
  if not exists (select 1 from admin_profiles ap where ap.admin_id = v_admin) then
    raise exception 'Not an admin';
  end if;
  select ap.role into v_role from admin_profiles ap where ap.admin_id = v_admin;
  if v_role is distinct from 'commander' then
    raise exception 'Only a commander can change what a place serves (your role is %)', v_role;
  end if;
  if p_serves_typhoon is null or p_serves_earthquake is null then
    raise exception 'Both flags must be true or false';
  end if;

  select ec.* into v_center from evacuation_centers ec where ec.center_id = p_center_id for update;
  if not found then
    raise exception 'Unknown center_id: %', p_center_id;
  end if;

  if v_center.serves_typhoon = p_serves_typhoon and v_center.serves_earthquake = p_serves_earthquake then
    return query select p_center_id, p_serves_typhoon, p_serves_earthquake, false,
      (select lm.current_version from ledger_meta lm);
    return;
  end if;

  v_old := coalesce(nullif(concat_ws('+',
             case when v_center.serves_typhoon then 'typhoon' end,
             case when v_center.serves_earthquake then 'earthquake' end), ''), 'none');
  v_new := coalesce(nullif(concat_ws('+',
             case when p_serves_typhoon then 'typhoon' end,
             case when p_serves_earthquake then 'earthquake' end), ''), 'none');

  update evacuation_centers ec
    set serves_typhoon = p_serves_typhoon, serves_earthquake = p_serves_earthquake,
        updated_by = v_admin, updated_at = now()
    where ec.center_id = p_center_id;

  v_new_version := bump_ledger_version();

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'center', p_center_id::text, 'CENTER_SUITABILITY_CHANGED', v_old, v_new, 'web', v_new_version);

  return query select p_center_id, p_serves_typhoon, p_serves_earthquake, true, v_new_version;
end;
$function$;

-- Signed-in users only (commanders are checked inside).
revoke all on function public.set_place_suitability(bigint, boolean, boolean) from public, anon, service_role;
grant execute on function public.set_place_suitability(bigint, boolean, boolean) to authenticated;
