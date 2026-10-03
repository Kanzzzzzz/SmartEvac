-- Help requests: a resident asks for help from the phone, an admin works the
-- request on the web. Residents have no account, so the phone submits as
-- anon, identified only by a random request_id and device_id it generated.
--
-- Nothing here is synced to phones (no ledger bump on a submission) and a
-- submission writes no audit row: it is not an admin action. An admin changing
-- a status is, and writes one.

-- 1. The audit log gets a target type for them.
alter table public.admin_updates drop constraint admin_updates_target_type_check;
alter table public.admin_updates add constraint admin_updates_target_type_check
  check (target_type = any (array['road'::text, 'center'::text, 'account'::text, 'disaster'::text, 'incident'::text, 'help_request'::text]));

-- 2. The requests. request_id is generated on the phone, so a retry after a
-- lost response cannot create a second row. "Open" means new, acknowledged or
-- responding; a device has at most one open request.
create table public.help_requests (
  request_id uuid not null,
  device_id uuid not null,
  latitude double precision not null,
  longitude double precision not null,
  accuracy_m double precision,
  fix_time timestamp with time zone,
  tag text not null,
  note text,
  contact text,
  manual_location boolean not null default false,
  status text not null default 'new',
  received_at timestamp with time zone not null default now(),
  status_by uuid,
  status_at timestamp with time zone,
  constraint help_requests_pkey primary key (request_id),
  constraint help_requests_latitude_check check (latitude between -90 and 90),
  constraint help_requests_longitude_check check (longitude between -180 and 180),
  -- The Janiuay extents: a position outside is a bad fix, not a request
  -- this service can answer.
  constraint help_requests_extent_check check (
    latitude between 10.906 and 11.101 and longitude between 122.358 and 122.578),
  constraint help_requests_accuracy_check check (accuracy_m is null or accuracy_m >= 0),
  constraint help_requests_tag_check check (tag = any (array['trapped', 'injured', 'stranded', 'other'])),
  constraint help_requests_note_check check (note is null or char_length(note) between 1 and 280),
  constraint help_requests_contact_check check (contact is null or char_length(contact) between 1 and 30),
  constraint help_requests_status_check check (
    status = any (array['new', 'acknowledged', 'responding', 'resolved', 'cancelled'])),
  constraint help_requests_status_by_fkey foreign key (status_by) references public.admin_profiles(admin_id)
);

-- At most one open request per device; also what makes the merge in
-- submit_help_request safe against two submissions racing.
create unique index help_requests_one_open_per_device
  on public.help_requests (device_id)
  where status in ('new', 'acknowledged', 'responding');

create index help_requests_received_idx on public.help_requests (received_at desc);

-- Only admins read; nobody writes directly. The security definer functions
-- below (owner rights, which bypass RLS) are the only way in or out.
alter table public.help_requests enable row level security;

create policy "admins read help_requests" on public.help_requests
  as permissive for select to authenticated using ((select public.is_admin()));

revoke all on table public.help_requests from anon, authenticated;
grant select on table public.help_requests to authenticated;

-- 3. The rate limit's memory. A merged submission leaves no new row in
-- help_requests, so submissions are counted here. No policies and no grants:
-- only the functions touch it.
create table public.help_request_submissions (
  device_id uuid not null,
  submitted_at timestamp with time zone not null default now()
);
create index help_request_submissions_device_idx
  on public.help_request_submissions (device_id, submitted_at desc);
create index help_request_submissions_time_idx
  on public.help_request_submissions (submitted_at);

alter table public.help_request_submissions enable row level security;
revoke all on table public.help_request_submissions from anon, authenticated;

-- 4. Submitting. Callable by anon and authenticated. Every help_requests
-- column reference is qualified (hr.): the RETURNS TABLE columns share names.
--
--   * invalid input is rejected before anything is counted or written;
--   * more than 20 submissions from one device_id in 10 minutes is rejected;
--   * the same request_id again is the same request (idempotent): an open one
--     is refreshed with the new details, a closed one is returned unchanged,
--     and a request_id that belongs to another device is refused;
--   * a device that already has an open request under a different request_id
--     gets that one updated and its request_id returned, which the phone adopts.
create function public.submit_help_request(
  p_request_id uuid,
  p_device_id uuid,
  p_latitude double precision,
  p_longitude double precision,
  p_tag text,
  p_accuracy_m double precision default null,
  p_fix_time timestamp with time zone default null,
  p_note text default null,
  p_contact text default null,
  p_manual_location boolean default false)
returns table(request_id uuid, status text, received_at timestamp with time zone, merged boolean)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_note text := nullif(btrim(p_note), '');
  v_contact text := nullif(btrim(p_contact), '');
  v_manual boolean := coalesce(p_manual_location, false);
  v_row help_requests%rowtype;
begin
  if p_request_id is null or p_device_id is null then
    raise exception 'request_id and device_id are required';
  end if;
  if p_latitude is null or p_longitude is null
     or p_latitude not between -90 and 90 or p_longitude not between -180 and 180 then
    raise exception 'Invalid location: %, %', p_latitude, p_longitude;
  end if;
  if p_latitude not between 10.906 and 11.101 or p_longitude not between 122.358 and 122.578 then
    raise exception 'Location is outside the Janiuay area';
  end if;
  if p_accuracy_m is not null and (p_accuracy_m < 0 or p_accuracy_m = 'NaN'::double precision) then
    raise exception 'Invalid accuracy: %', p_accuracy_m;
  end if;
  if p_tag is null or p_tag not in ('trapped', 'injured', 'stranded', 'other') then
    raise exception 'Invalid tag: %', p_tag;
  end if;
  if char_length(v_note) > 280 then
    raise exception 'Note must be 280 characters or fewer';
  end if;
  if char_length(v_contact) > 30 then
    raise exception 'Contact must be 30 characters or fewer';
  end if;

  -- One submission at a time per device, so the count below and the merge
  -- cannot race with another call from the same phone.
  perform pg_advisory_xact_lock(hashtextextended(p_device_id::text, 0));

  delete from help_request_submissions hs where hs.submitted_at < now() - interval '1 hour';
  if (select count(*) from help_request_submissions hs
        where hs.device_id = p_device_id and hs.submitted_at > now() - interval '10 minutes') >= 20 then
    raise exception 'Too many requests from this device. Try again in a few minutes.';
  end if;
  insert into help_request_submissions (device_id) values (p_device_id);

  -- The same request again.
  select hr.* into v_row from help_requests hr where hr.request_id = p_request_id for update;
  if found then
    if v_row.device_id <> p_device_id then
      raise exception 'request_id belongs to another device';
    end if;
    if v_row.status not in ('new', 'acknowledged', 'responding') then
      return query select v_row.request_id, v_row.status, v_row.received_at, false;
      return;
    end if;
  else
    -- A different request from a device that already has one open.
    select hr.* into v_row from help_requests hr
      where hr.device_id = p_device_id and hr.status in ('new', 'acknowledged', 'responding')
      for update;
  end if;

  if v_row.request_id is not null then
    update help_requests hr
      set latitude = p_latitude, longitude = p_longitude, accuracy_m = p_accuracy_m,
          fix_time = p_fix_time, tag = p_tag, note = v_note,
          contact = coalesce(v_contact, hr.contact), manual_location = v_manual
      where hr.request_id = v_row.request_id;
    return query select v_row.request_id, v_row.status, v_row.received_at, true;
    return;
  end if;

  insert into help_requests as hr (request_id, device_id, latitude, longitude, accuracy_m, fix_time, tag, note, contact, manual_location)
  values (p_request_id, p_device_id, p_latitude, p_longitude, p_accuracy_m, p_fix_time, p_tag, v_note, v_contact, v_manual)
  returning hr.* into v_row;

  return query select v_row.request_id, v_row.status, v_row.received_at, false;
end;
$function$;

-- 5. The phone asks how its request is doing. Only the status and when it was
-- received come back; an unknown id returns no row.
create function public.get_help_request_status(p_request_id uuid)
returns table(status text, received_at timestamp with time zone)
language sql
stable
security definer
set search_path = public
as $function$
  select hr.status, hr.received_at from help_requests hr where hr.request_id = p_request_id;
$function$;

-- 6. The resident withdraws a request, only while it is still open. Anyone
-- holding the request_id (a random uuid only that phone knows) may do it. An
-- unknown id returns no row; a closed one is returned unchanged.
create function public.cancel_help_request(p_request_id uuid)
returns table(request_id uuid, status text, changed boolean)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_row help_requests%rowtype;
begin
  select hr.* into v_row from help_requests hr where hr.request_id = p_request_id for update;
  if not found then
    return;
  end if;
  if v_row.status not in ('new', 'acknowledged', 'responding') then
    return query select v_row.request_id, v_row.status, false;
    return;
  end if;
  update help_requests hr set status = 'cancelled', status_by = null, status_at = now()
    where hr.request_id = p_request_id;
  return query select v_row.request_id, 'cancelled'::text, true;
end;
$function$;

-- 7. An admin works a request. Any admin; standard checks (signed in, an
-- admin, owner rights, pinned search_path). Setting the status it already has
-- changes nothing and writes nothing. The audit row carries the current ledger
-- version without bumping it: nothing phones sync has changed.
create function public.set_help_request_status(p_request_id uuid, p_status text)
returns table(request_id uuid, status text, changed boolean)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_row help_requests%rowtype;
begin
  if v_admin is null then
    raise exception 'Not authenticated';
  end if;
  if not exists (select 1 from admin_profiles ap where ap.admin_id = v_admin) then
    raise exception 'Not an admin';
  end if;
  if p_status is null or p_status not in ('new', 'acknowledged', 'responding', 'resolved', 'cancelled') then
    raise exception 'Invalid status: %', p_status;
  end if;

  select hr.* into v_row from help_requests hr where hr.request_id = p_request_id for update;
  if not found then
    raise exception 'Unknown request_id: %', p_request_id;
  end if;

  if v_row.status = p_status then
    return query select p_request_id, p_status, false;
    return;
  end if;

  if p_status in ('new', 'acknowledged', 'responding') and exists (
    select 1 from help_requests hr
      where hr.device_id = v_row.device_id and hr.request_id <> p_request_id
        and hr.status in ('new', 'acknowledged', 'responding')) then
    raise exception 'This device already has another open request';
  end if;

  update help_requests hr set status = p_status, status_by = v_admin, status_at = now()
    where hr.request_id = p_request_id;

  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (v_admin, 'help_request', p_request_id::text, 'HELP_REQUEST_STATUS_CHANGED', v_row.status, p_status, 'web',
          (select lm.current_version from ledger_meta lm));

  return query select p_request_id, p_status, true;
end;
$function$;

-- Grants. Default privileges in public would give anon, authenticated and
-- service_role execute; state exactly who may call what.
revoke all on function public.submit_help_request(uuid, uuid, double precision, double precision, text, double precision, timestamp with time zone, text, text, boolean) from public, anon, authenticated, service_role;
grant execute on function public.submit_help_request(uuid, uuid, double precision, double precision, text, double precision, timestamp with time zone, text, text, boolean) to anon, authenticated;

revoke all on function public.get_help_request_status(uuid) from public, anon, authenticated, service_role;
grant execute on function public.get_help_request_status(uuid) to anon, authenticated;

revoke all on function public.cancel_help_request(uuid) from public, anon, authenticated, service_role;
grant execute on function public.cancel_help_request(uuid) to anon, authenticated;

-- Signed-in users only (admins are checked inside).
revoke all on function public.set_help_request_status(uuid, text) from public, anon, service_role;
grant execute on function public.set_help_request_status(uuid, text) to authenticated;
