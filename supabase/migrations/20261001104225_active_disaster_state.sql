-- The "active disaster": one municipality-wide state a commander sets from the
-- web Alerts tab (which hazard, how serious, an optional message). Residents'
-- phones will read it once sync exists; until then it is recorded on the
-- server and in the audit log only.

-- 1. The audit log gets a target type for it.
alter table public.admin_updates drop constraint admin_updates_target_type_check;
alter table public.admin_updates add constraint admin_updates_target_type_check
  check (target_type = any (array['road'::text, 'center'::text, 'account'::text, 'disaster'::text]));

-- 2. One row, like ledger_meta: the primary key is a boolean that must be true.
create table public.disaster_state (
  id boolean not null default true,
  hazard_type text not null default 'none',
  level text not null default 'normal',
  message text,
  -- Who set the current state and when; null until a commander first sets it.
  activated_by uuid,
  activated_at timestamp with time zone,
  constraint disaster_state_pkey primary key (id),
  constraint disaster_state_id_check check (id),
  constraint disaster_state_hazard_type_check
    check (hazard_type = any (array['none'::text, 'typhoon'::text, 'earthquake'::text, 'fire'::text])),
  constraint disaster_state_level_check
    check (level = any (array['normal'::text, 'advisory'::text, 'warning'::text, 'evacuate'::text])),
  -- No hazard means nothing to warn about.
  constraint disaster_state_none_is_normal check (hazard_type <> 'none' or level = 'normal'),
  constraint disaster_state_message_check
    check (message is null or char_length(btrim(message)) between 1 and 500),
  constraint disaster_state_activated_by_fkey
    foreign key (activated_by) references public.admin_profiles(admin_id)
);

insert into public.disaster_state default values;

-- Everyone may read it, anonymous included: residents' phones will need it
-- before anyone signs in. Nobody writes it directly; set_active_disaster does.
alter table public.disaster_state enable row level security;

create policy "public read disaster_state" on public.disaster_state
  as permissive for select to anon, authenticated using (true);

-- New tables in public already start without write privileges for the API
-- roles (20261001101030); this states the intended grants outright.
revoke all on table public.disaster_state from anon, authenticated;
grant select on table public.disaster_state to anon, authenticated;

-- 3. The one way to change it. Same shape as set_center_status: signed in,
-- an admin, owner rights, pinned search_path, update + ledger bump + audit row
-- in one transaction. In addition only a commander may call it.
--
-- Every reference to a disaster_state column is qualified (ds.): the RETURNS
-- TABLE columns share their names, and an unqualified one is ambiguous in
-- PL/pgSQL (the bug that once broke set_segment_status).
create function public.set_active_disaster(p_hazard text, p_level text, p_message text default null)
returns table(hazard_type text, level text, message text, changed boolean, ledger_version bigint)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_admin uuid := auth.uid();
  v_role text;
  v_old disaster_state%rowtype;
  v_message text := nullif(btrim(p_message), '');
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
    raise exception 'Only a commander can change the active disaster (your role is %)', v_role;
  end if;

  if p_hazard is null or p_hazard not in ('none', 'typhoon', 'earthquake', 'fire') then
    raise exception 'Invalid hazard: %', p_hazard;
  end if;
  if p_level is null or p_level not in ('normal', 'advisory', 'warning', 'evacuate') then
    raise exception 'Invalid level: %', p_level;
  end if;
  if p_hazard = 'none' and p_level <> 'normal' then
    raise exception 'With no active disaster the level must be normal';
  end if;
  if char_length(v_message) > 500 then
    raise exception 'Message must be 500 characters or fewer';
  end if;

  -- Lock the row so two commanders cannot interleave.
  select ds.* into v_old from disaster_state ds where ds.id for update;

  -- Nothing to change: no audit row, no ledger bump.
  if v_old.hazard_type = p_hazard and v_old.level = p_level and v_old.message is not distinct from v_message then
    return query select p_hazard, p_level, v_message, false, (select lm.current_version from ledger_meta lm);
    return;
  end if;

  update disaster_state ds
    set hazard_type = p_hazard, level = p_level, message = v_message,
        activated_by = v_admin, activated_at = now()
    where ds.id;

  v_new_version := bump_ledger_version();

  -- old_value / new_value are "hazard/level". A change to the message alone is
  -- recorded under its own action, so it does not read as a no-op.
  insert into admin_updates (admin_id, target_type, target_id, update_action, old_value, new_value, source, ledger_version)
  values (
    v_admin, 'disaster', 'disaster_state',
    case when v_old.hazard_type = p_hazard and v_old.level = p_level then 'DISASTER_MESSAGE_CHANGED' else 'DISASTER_STATE_CHANGED' end,
    v_old.hazard_type || '/' || v_old.level, p_hazard || '/' || p_level, 'web', v_new_version);

  return query select p_hazard, p_level, v_message, true, v_new_version;
end;
$function$;

-- Signed-in users only (commanders are checked inside). New functions are
-- executable by PUBLIC, anon, authenticated and service_role by default.
revoke all on function public.set_active_disaster(text, text, text) from public, anon, service_role;
grant execute on function public.set_active_disaster(text, text, text) to authenticated;
