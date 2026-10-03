-- request_push: the gate in front of the send-alert Edge function. The
-- function calls it as the signed-in caller and only sends the push when it
-- returns. It checks who may send and how often, and writes the audit row.
--
-- Commander only. At most one request per 30 seconds for the whole system
-- (measured from the last PUSH_REQUESTED row, so no extra table); an advisory
-- lock makes two simultaneous calls take turns instead of both passing.
-- The audit row does not bump the ledger (nothing a phone syncs changed), so
-- it carries the current ledger version.

create function public.request_push(p_title text, p_body text)
returns table(requested_at timestamp with time zone)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_role text;
  v_title text := btrim(p_title);
  v_body text := btrim(p_body);
  v_last timestamp with time zone;
  v_wait integer;
  v_now timestamp with time zone := now();
begin
  if v_admin is null then
    raise exception 'Not authenticated';
  end if;
  if not exists (select 1 from admin_profiles ap where ap.admin_id = v_admin) then
    raise exception 'Not an admin';
  end if;
  select ap.role into v_role from admin_profiles ap where ap.admin_id = v_admin;
  if v_role is distinct from 'commander' then
    raise exception 'Only a commander can send a push alert (your role is %)', v_role;
  end if;

  if v_title is null or v_title = '' or char_length(v_title) > 60 then
    raise exception 'Title is required and must be 60 characters or fewer';
  end if;
  if v_body is null or v_body = '' or char_length(v_body) > 200 then
    raise exception 'Body is required and must be 200 characters or fewer';
  end if;

  perform pg_advisory_xact_lock(hashtext('request_push'));

  select max(au."timestamp") into v_last
    from admin_updates au where au.update_action = 'PUSH_REQUESTED';
  if v_last is not null and v_last > v_now - interval '30 seconds' then
    v_wait := ceil(extract(epoch from (v_last + interval '30 seconds' - v_now)))::integer;
    raise exception 'Wait % seconds before sending another alert', v_wait;
  end if;

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'disaster', 'push', 'PUSH_REQUESTED', null, v_title, 'web',
          (select lm.current_version from ledger_meta lm));

  return query select v_now;
end;
$function$;

revoke all on function public.request_push(text, text) from public, anon, service_role;
grant execute on function public.request_push(text, text) to authenticated;
