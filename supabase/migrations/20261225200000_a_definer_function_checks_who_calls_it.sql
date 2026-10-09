-- A security-definer function checks who calls it.
--
-- These run as their owner, past every table's row-level security, and any
-- signed-in user could call them through the API (the 2026-10-09 review):
--
--   Only ever called by the database's own functions, now not callable by a
--   user at all:
--     post_theatre_fluid_balance      cancelled a surgery's theatre fluids and re-posted them
--     blood_unit_provenance           the donor's name and number behind a unit (no caller)
--     emergency_candidates            blood units, past blood_units' policy
--     patient_childbearing_potential  read by the blood-group checks
--     lab_result_is_critical          read by the lab result functions
--     medication_order_lineage        read by the MAR and dispensing
--     blood_group_refusal_reason      read by issue and transfusion checks
--
--   Called by the app, or by a function that runs as the user, now asking
--   for the permission their callers hold:
--     release_orders_on_arrival            edit_encounter or create_encounter
--     cancel_orders_held_for_arrival       edit_encounter
--     restore_orders_cancelled_with_visit  edit_encounter
--     next_icrc_id                         an active user
--     expire_blood_units                   access_blood_bank or manage_blood_bank
--     transfusion_start_refusal_reason     administer_medication, access_blood_bank or issue_blood
--   The last three still run with no user, for pg_cron and other functions.
--
-- users_with_permission stays callable: profiles and roles are readable by
-- any active user, so it tells nobody anything new. consent_coverage and
-- plan_open_orders stay too: they answer only for an action or plan already
-- known by id, for triggers that run as whoever writes the order.
--
-- DATABASE IMPACT
--   functions  six bodies gain a check (otherwise as they were live); grants narrowed
--   tables / data / RLS / indexes  none

CREATE OR REPLACE FUNCTION public.release_orders_on_arrival(p_encounter_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_enc   public.encounters;
  v_name  text;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to check a patient in.' using errcode = '42501';
  end if;
  -- Added (20261225200000): by someone who may open or check in a visit,
  -- as the walk-in trigger and set_opd_visit_state are.
  if not (public.has_permission('edit_encounter') or public.has_permission('create_encounter')) then
    raise exception 'Checking a patient in requires the edit_encounter or create_encounter permission.'
      using errcode = '42501';
  end if;
  select * into v_enc from public.encounters where id = p_encounter_id;
  -- Only once the patient is here: never on a visit still booked.
  if not found or v_enc.type <> 'opd'
     or public.opd_visit_state(v_enc) not in ('waiting', 'ready', 'inConsultation') then
    return 0;
  end if;

  -- Added (20261223200001): what was held for this patient's other visit at
  -- this clinic, due by today, comes with them.
  update public.actions a
     set encounter_id = v_enc.id,
         details      = coalesce(a.details, '{}'::jsonb)
                        || jsonb_build_object('movedFrom', a.encounter_id)
    from public.encounters o
   where a.encounter_id = o.id
     and o.id <> v_enc.id
     and o.patient_id = v_enc.patient_id
     and o.type = 'opd'
     and o.clinic_id is not distinct from v_enc.clinic_id
     and public.opd_visit_state(o) in ('booked', 'noShow')
     and public.hospital_day(o."timestamp") <= public.hospital_day(now())
     and lower(a.status) = 'held'
     and a.details ->> 'releaseOn' = 'arrival';

  select name into v_name from public.profiles where id = auth.uid();
  update public.actions
     set status  = coalesce(nullif(btrim(details ->> 'releaseStatus'), ''), 'requested'),
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'releasedAt',   date_trunc('milliseconds', now()),
           'releasedBy',   coalesce(v_name, 'Staff'),
           'releasedById', auth.uid()
         )
   where encounter_id = p_encounter_id
     and lower(status) = 'held'
     and details ->> 'releaseOn' = 'arrival';
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.cancel_orders_held_for_arrival(p_encounter_id uuid, p_reason text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_enc   public.encounters;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to cancel a visit.' using errcode = '42501';
  end if;
  -- Added (20261225200000): by someone who may change the visit, as
  -- set_opd_visit_state is.
  if not public.has_permission('edit_encounter') then
    raise exception 'Cancelling a visit requires the edit_encounter permission.'
      using errcode = '42501';
  end if;
  select * into v_enc from public.encounters where id = p_encounter_id;
  -- Only with the visit: never on one still going ahead.
  if not found or v_enc.cancelled_at is null then
    return 0;
  end if;
  update public.actions
     set status  = 'cancelled',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'discontinueReason',  'Visit cancelled: ' || coalesce(nullif(trim(p_reason), ''), 'no reason given'),
           'discontinuedAt',     date_trunc('milliseconds', now()),
           'discontinuedById',   auth.uid(),
           -- Added (20261223200000): restoring the visit brings it back.
           'cancelledWithVisit', true
         )
   where encounter_id = p_encounter_id
     and lower(status) = 'held'
     and details ->> 'releaseOn' = 'arrival';
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.restore_orders_cancelled_with_visit(p_encounter_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_enc   public.encounters;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to restore a visit.' using errcode = '42501';
  end if;
  -- Added (20261225200000): by someone who may change the visit, as
  -- set_opd_visit_state is.
  if not public.has_permission('edit_encounter') then
    raise exception 'Restoring a visit requires the edit_encounter permission.'
      using errcode = '42501';
  end if;
  -- Only inside a restore of this very visit, which has run its checks.
  if coalesce(current_setting('app.restoring_visit', true), '') <> p_encounter_id::text then
    raise exception 'Orders come back only with the visit they were cancelled with.'
      using errcode = '42501';
  end if;
  select * into v_enc from public.encounters where id = p_encounter_id;
  if not found or v_enc.cancelled_at is not null then
    return 0;
  end if;
  -- Null rather than removed: keep_order_details puts back a key an update
  -- leaves out.
  update public.actions
     set status  = 'held',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'discontinueReason',  null,
           'discontinuedAt',     null,
           'discontinuedById',   null,
           'cancelledWithVisit', null
         )
   where encounter_id = p_encounter_id
     and lower(status) = 'cancelled'
     and public.cancelled_with_visit(details);
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.next_icrc_id(p_day date DEFAULT CURRENT_DATE)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_prefix text := to_char(p_day, 'DD.MM.YY') || '.';
  v_seq int;
  v_used int;
begin
  -- Added (20261225200000): a signed-in caller is an active user; the
  -- database's own jobs (no user) are not asked.
  if auth.uid() is not null and not public.is_active_user() then
    raise exception 'Only an active user takes an ICRC number.' using errcode = '42501';
  end if;
  insert into public.icrc_day_counters (day, seq)
  values (p_day, 1)
  on conflict (day) do update
    set seq = public.icrc_day_counters.seq + 1
  returning seq into v_seq;

  select max(nullif(regexp_replace(substr(e.icrc_id, length(v_prefix) + 1), '\D', '', 'g'), '')::int)
    into v_used
    from public.encounters e
   where e.icrc_id like v_prefix || '%';

  if v_used is not null and v_used >= v_seq then
    v_seq := v_used + 1;
    update public.icrc_day_counters set seq = v_seq where day = p_day;
  end if;

  return v_prefix || lpad(v_seq::text, 3, '0');
end;
$function$;

CREATE OR REPLACE FUNCTION public.expire_blood_units()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_unit  public.blood_units;
  v_count integer := 0;
begin
  -- Added (20261225200000): run from the blood bank, or by the hourly job
  -- (no user).
  if auth.uid() is not null
     and not (public.has_permission('access_blood_bank') or public.has_permission('manage_blood_bank')) then
    raise exception 'The expiry sweep is run from the blood bank.' using errcode = '42501';
  end if;
  for v_unit in
    select * from public.blood_units
     where status in ('quarantine', 'available', 'reserved', 'crossmatched', 'returned')
       and public.blood_unit_use_by(component, expires_at, thawed_at) <= now()
     for update
  loop
    insert into public.blood_unit_events
      (blood_unit_id, from_status, to_status, performed_by, reason)
    values (v_unit.id, v_unit.status, 'discarded', 'Expiry sweep', 'expired');
    update public.blood_units
       set status = 'discarded', discarded_at = now(), discard_reason = 'expired',
           reserved_for_patient_id = null, updated_at = now()
     where id = v_unit.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.transfusion_start_refusal_reason(p_blood_unit_id uuid, p_patient_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_unit public.blood_units;
begin
  -- Added (20261225200000): asked by whoever gives blood or works the
  -- blood bank; it names the unit and where it is.
  if auth.uid() is not null
     and not (public.has_permission('administer_medication')
              or public.has_permission('access_blood_bank')
              or public.has_permission('issue_blood')) then
    raise exception 'Checking a unit for transfusion requires the administer_medication permission.'
      using errcode = '42501';
  end if;
  select * into v_unit from public.blood_units where id = p_blood_unit_id;
  if not found then
    return 'That unit is not in the registry.';
  end if;

  -- 1. It left the fridge for someone.
  if v_unit.status <> 'issued' then
    return format('Unit %s is %s, not issued.', v_unit.donation_number, v_unit.status);
  end if;

  -- 2. For this patient.
  if v_unit.reserved_for_patient_id is distinct from p_patient_id then
    return format('Unit %s was issued for another patient.', v_unit.donation_number);
  end if;

  -- 3. Still in date.
  if public.blood_unit_use_by(v_unit.component, v_unit.expires_at, v_unit.thawed_at) <= now() then
    return format('Unit %s is past its use-by.', v_unit.donation_number);
  end if;

  -- 4. Screened.
  if not public.blood_screening_complete(v_unit.screening) then
    return format('Unit %s has not completed screening.', v_unit.donation_number);
  end if;

  -- 5. Compatible.
  return public.blood_group_refusal_reason(
    v_unit.component, v_unit.abo, v_unit.rh, p_patient_id);
end;
$function$;

-- Called only by the database's own functions (owned by postgres, which
-- keeps EXECUTE).
revoke execute on function public.post_theatre_fluid_balance(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.blood_unit_provenance(uuid) from public, anon, authenticated;
revoke execute on function public.emergency_candidates(text, uuid) from public, anon, authenticated;
revoke execute on function public.patient_childbearing_potential(uuid) from public, anon, authenticated;
revoke execute on function public.lab_result_is_critical(uuid) from public, anon, authenticated;
revoke execute on function public.medication_order_lineage(uuid) from public, anon, authenticated;
revoke execute on function public.blood_group_refusal_reason(text, text, text, uuid) from public, anon, authenticated;

-- Callable by a signed-in user, checked inside; never by anon, for whom
-- auth.uid() is null like the database's own jobs.
revoke execute on function public.release_orders_on_arrival(uuid) from public, anon;
revoke execute on function public.cancel_orders_held_for_arrival(uuid, text) from public, anon;
revoke execute on function public.restore_orders_cancelled_with_visit(uuid) from public, anon;
revoke execute on function public.next_icrc_id(date) from public, anon;
revoke execute on function public.expire_blood_units() from public, anon;
revoke execute on function public.transfusion_start_refusal_reason(uuid, uuid) from public, anon;
grant execute on function public.release_orders_on_arrival(uuid) to authenticated, service_role;
grant execute on function public.cancel_orders_held_for_arrival(uuid, text) to authenticated, service_role;
grant execute on function public.restore_orders_cancelled_with_visit(uuid) to authenticated, service_role;
grant execute on function public.next_icrc_id(date) to authenticated, service_role;
grant execute on function public.expire_blood_units() to authenticated, service_role;
grant execute on function public.transfusion_start_refusal_reason(uuid, uuid) to authenticated, service_role;
