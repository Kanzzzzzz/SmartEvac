-- set_segment_status gets the same admin check as set_center_status and
-- adjust_center_occupancy (copied verbatim from them), so all three reject a
-- signed-in user who has no admin_profiles row with the same message, 'Not an
-- admin'. Before this, such a caller got past the auth check and only failed
-- later, on a foreign-key error from the segment_status / admin_updates insert.
--
-- The body below is the live definition (pg_get_functiondef) with only those
-- three lines added, right after the 'Not authenticated' check, as in the
-- center functions. Same signature, so CREATE OR REPLACE keeps its grants.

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
  if not exists (select 1 from admin_profiles ap where ap.admin_id = v_admin) then
    raise exception 'Not an admin';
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
