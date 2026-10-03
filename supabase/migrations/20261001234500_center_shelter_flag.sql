-- One flag per center: is it a designated evacuation shelter? This replaces
-- the typhoon/earthquake split from migration 20261001134831. serves_typhoon
-- becomes is_shelter (same values: roofed, people stay, occupancy tracked),
-- and serves_earthquake is dropped; earthquake and fire remain advisory
-- hazards in disaster_state, which this migration does not touch.
--
-- Not to be confused with nodes.is_shelter (baseline), which marks the road
-- graph node a center sits on.

-- 1. The view depends on both columns, so it goes first and comes back in
-- step 3 (CREATE OR REPLACE cannot drop a column).
drop view public.map_evacuation_centers;

-- 2. The flag. The rename keeps every center's value and the default (true).
alter table public.evacuation_centers rename column serves_typhoon to is_shelter;
alter table public.evacuation_centers drop column serves_earthquake;

-- 3. The map view again, with is_shelter as the last column. A recreated view
-- gets the default privileges, so the grants are stated in full (as in the
-- baseline) and the write privileges revoked again explicitly.
create view public.map_evacuation_centers as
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
    ec.is_shelter
   FROM public.evacuation_centers ec
     JOIN public.nodes n ON n.node_id = ec.node_id;

revoke all on table public.map_evacuation_centers from public, anon, authenticated, service_role;
grant maintain, references, select, trigger on table public.map_evacuation_centers to anon;
grant maintain, references, select, trigger on table public.map_evacuation_centers to authenticated;
grant delete, insert, maintain, references, select, trigger, truncate, update on table public.map_evacuation_centers to service_role;
revoke insert, update, delete, truncate on table public.map_evacuation_centers from anon, authenticated;

-- 4. The old setter goes. Its audit rows (CENTER_SUITABILITY_CHANGED) stay in
-- admin_updates; the Log tab shows them under a legacy label.
drop function public.set_place_suitability(bigint, boolean, boolean);

-- 5. The one way to change the flag. Same shape as set_place_suitability
-- (signed in, an admin, commander only, owner rights, pinned search_path, row
-- lock, no-op writes nothing, update + ledger bump + audit row in one
-- transaction). Audit values are 'shelter' / 'not_shelter'.
--
-- Every column reference is qualified: the RETURNS TABLE columns share names
-- with evacuation_centers columns.
create function public.set_center_shelter(p_center_id bigint, p_is_shelter boolean)
returns table(center_id bigint, is_shelter boolean, changed boolean, ledger_version bigint)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_role text;
  v_center evacuation_centers%rowtype;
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
    raise exception 'Only a commander can change whether a center is a shelter (your role is %)', v_role;
  end if;
  if p_is_shelter is null then
    raise exception 'p_is_shelter must be true or false';
  end if;

  select ec.* into v_center from evacuation_centers ec where ec.center_id = p_center_id for update;
  if not found then
    raise exception 'Unknown center_id: %', p_center_id;
  end if;

  if v_center.is_shelter = p_is_shelter then
    return query select p_center_id, p_is_shelter, false, (select lm.current_version from ledger_meta lm);
    return;
  end if;

  update evacuation_centers ec
    set is_shelter = p_is_shelter, updated_by = v_admin, updated_at = now()
    where ec.center_id = p_center_id;

  v_new_version := bump_ledger_version();

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'center', p_center_id::text, 'CENTER_SHELTER_CHANGED',
          case when v_center.is_shelter then 'shelter' else 'not_shelter' end,
          case when p_is_shelter then 'shelter' else 'not_shelter' end,
          'web', v_new_version);

  return query select p_center_id, p_is_shelter, true, v_new_version;
end;
$function$;

-- Signed-in users only (commanders are checked inside).
revoke all on function public.set_center_shelter(bigint, boolean) from public, anon, service_role;
grant execute on function public.set_center_shelter(bigint, boolean) to authenticated;
