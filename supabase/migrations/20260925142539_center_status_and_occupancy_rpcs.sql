-- Evacuation center RPCs for the web Centers tab. Each does its update, the
-- ledger bump and the admin_updates audit row(s) atomically, like
-- set_segment_status, so clients never replicate any of it.
--
-- Rules match the mobile app (DatabaseProvider.updateCenterStatus,
-- adjustOccupancy and _syncStatusWithOccupancy):
--   * occupancy is clamped to 0..max_capacity;
--   * status follows occupancy: at capacity -> 'full', below -> 'open';
--   * 'closed' is an explicit admin decision and is never overridden, though
--     a closed center's occupancy can still change;
--   * a center at capacity cannot be reopened: setting 'open' keeps it 'full'.
--
-- Every column reference is qualified: the RETURNS TABLE columns share names
-- with evacuation_centers columns, and an unqualified reference is ambiguous
-- in PL/pgSQL (the cause of both bugs fixed in set_segment_status).

create function public.set_center_status(p_center_id bigint, p_status text)
returns table(center_id bigint, status text, current_occupancy integer, max_capacity integer, changed boolean, ledger_version bigint)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_center evacuation_centers%rowtype;
  v_status text;
  v_new_version bigint;
begin
  if v_admin is null then
    raise exception 'Not authenticated';
  end if;
  if not exists (select 1 from admin_profiles ap where ap.admin_id = v_admin) then
    raise exception 'Not an admin';
  end if;
  if p_status is null or p_status not in ('open', 'full', 'closed') then
    raise exception 'Invalid status: %', p_status;
  end if;

  -- Lock the row so a concurrent occupancy change cannot interleave.
  select ec.* into v_center from evacuation_centers ec where ec.center_id = p_center_id for update;
  if not found then
    raise exception 'Unknown center_id: %', p_center_id;
  end if;

  -- A center at capacity cannot be reopened: it stays full.
  v_status := case
    when p_status = 'open' and v_center.current_occupancy >= v_center.max_capacity then 'full'
    else p_status
  end;

  -- Nothing to change: no audit row, no ledger bump.
  if v_status = v_center.current_status then
    return query select p_center_id, v_status, v_center.current_occupancy, v_center.max_capacity, false,
      (select lm.current_version from ledger_meta lm);
    return;
  end if;

  update evacuation_centers ec
    set current_status = v_status, updated_by = v_admin, updated_at = now()
    where ec.center_id = p_center_id;

  v_new_version := bump_ledger_version();

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'center', p_center_id::text, 'CENTER_STATUS_CHANGED', v_center.current_status, v_status, 'web', v_new_version);

  return query select p_center_id, v_status, v_center.current_occupancy, v_center.max_capacity, true, v_new_version;
end;
$function$;

create function public.adjust_center_occupancy(p_center_id bigint, p_delta integer)
returns table(center_id bigint, current_occupancy integer, applied_delta integer, max_capacity integer, status text, auto_status_changed boolean, ledger_version bigint)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_center evacuation_centers%rowtype;
  v_new_occupancy integer;
  v_applied integer;
  v_new_status text;
  v_new_version bigint;
begin
  if v_admin is null then
    raise exception 'Not authenticated';
  end if;
  if not exists (select 1 from admin_profiles ap where ap.admin_id = v_admin) then
    raise exception 'Not an admin';
  end if;
  if p_delta is null or p_delta = 0 then
    raise exception 'Delta must be a non-zero number of people';
  end if;

  -- Lock the row: two admins adding people at once must not lose an update.
  select ec.* into v_center from evacuation_centers ec where ec.center_id = p_center_id for update;
  if not found then
    raise exception 'Unknown center_id: %', p_center_id;
  end if;

  v_new_occupancy := least(greatest(v_center.current_occupancy + p_delta, 0), v_center.max_capacity);
  v_applied := v_new_occupancy - v_center.current_occupancy;

  -- Clamped to no change (adding to a center at capacity, removing from an
  -- empty one): no audit row, no ledger bump.
  if v_applied = 0 then
    return query select p_center_id, v_center.current_occupancy, 0, v_center.max_capacity, v_center.current_status, false,
      (select lm.current_version from ledger_meta lm);
    return;
  end if;

  -- Status follows occupancy, except closed, which only an admin changes.
  v_new_status := case
    when v_center.current_status = 'closed' then 'closed'
    when v_new_occupancy >= v_center.max_capacity then 'full'
    else 'open'
  end;

  update evacuation_centers ec
    set current_occupancy = v_new_occupancy, current_status = v_new_status,
        updated_by = v_admin, updated_at = now()
    where ec.center_id = p_center_id;

  -- One ledger version for the whole change: the occupancy row and, if the
  -- status flipped, the automatic status row.
  v_new_version := bump_ledger_version();

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'center', p_center_id::text, 'CENTER_OCCUPANCY_CHANGED',
          v_center.current_occupancy::text, v_new_occupancy::text, 'web', v_new_version);

  if v_new_status <> v_center.current_status then
    insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
    values (v_admin, 'center', p_center_id::text, 'CENTER_AUTO_STATUS',
            v_center.current_status, v_new_status, 'web', v_new_version);
  end if;

  return query select p_center_id, v_new_occupancy, v_applied, v_center.max_capacity, v_new_status,
    v_new_status <> v_center.current_status, v_new_version;
end;
$function$;

-- Signed-in admins only. Default privileges in public would otherwise also
-- grant EXECUTE to anon (and PUBLIC has it by default for new functions).
revoke all on function public.set_center_status(bigint, text) from public, anon;
revoke all on function public.adjust_center_occupancy(bigint, integer) from public, anon;
grant execute on function public.set_center_status(bigint, text) to authenticated, service_role;
grant execute on function public.adjust_center_occupancy(bigint, integer) to authenticated, service_role;
