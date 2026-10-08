-- An ER visit is registered at once, once, with a number nobody else has.
--
-- The ER desk saved a visit as separate writes: the encounter, then its
-- first vitals, then its measurements. When a later write failed the
-- dialog stayed open, and pressing Start again registered the patient a
-- second time. start_er_visit writes all three in one transaction, and a
-- request id (the pharmacy_requests ledger, kind 'er_visit') makes a retry
-- after a lost answer return the visit already made.
--
-- It also says when the patient already has an open ER visit (hint
-- open_er_visit, the visit's id in the detail), so the desk can open that
-- one instead; a second visit is still made when asked for
-- (p_second_visit), since a clearly flagged duplicate does less harm in a
-- busy ER than a wrong merge. An arrival in the future is refused.
--
-- ICRC IDs were worked out on each device from the visits it had loaded,
-- and the field came filled with that guess, so two desks registering at
-- once gave two patients the same number. Now a visit left without one is
-- numbered here, from the day's counter (next_icrc_id, which also steps
-- past any number already typed by hand), in the hospital's time zone. One
-- typed by hand is refused when it is already another patient's. (A
-- follow-up carries its visit's number, so a number is not unique to one
-- encounter, only to one patient.)

-- The day's next number, never one already used that day.
create or replace function public.next_icrc_id(p_day date default current_date)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prefix text := to_char(p_day, 'DD.MM.YY') || '.';
  v_seq int;
  v_used int;
begin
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
$$;

revoke all on function public.next_icrc_id(date) from public, anon;
grant execute on function public.next_icrc_id(date) to authenticated;

-- The hospital's calendar day of a moment (hospital_settings.time_zone).
create or replace function public.hospital_day(p_at timestamptz)
returns date
language sql
stable
security definer
set search_path = public
as $$
  select (p_at at time zone coalesce(
            (select time_zone from public.hospital_settings limit 1), 'UTC'))::date;
$$;

revoke all on function public.hospital_day(timestamptz) from public, anon;
grant execute on function public.hospital_day(timestamptz) to authenticated;

-- A visit the app inserts without a number is numbered here. The
-- database's own inserts (a follow-up, which carries its visit's number)
-- are left as they come.
create or replace function public.encounters_take_icrc_id()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if nullif(trim(coalesce(new.icrc_id, '')), '') is null
     and auth.uid() is not null
     and current_user = 'authenticated' then
    new.icrc_id := public.next_icrc_id(public.hospital_day(new."timestamp"));
  end if;
  return new;
end;
$$;

drop trigger if exists encounters_take_icrc_id on public.encounters;
create trigger encounters_take_icrc_id
  before insert on public.encounters
  for each row execute function public.encounters_take_icrc_id();

-- A number belongs to one patient.
create index if not exists encounters_icrc_id_idx
  on public.encounters (icrc_id) where icrc_id is not null;

create or replace function public.guard_icrc_id_owner()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.icrc_id is null
     or (tg_op = 'UPDATE'
         and new.icrc_id is not distinct from old.icrc_id
         and new.patient_id is not distinct from old.patient_id) then
    return new;
  end if;
  if exists (
    select 1 from public.encounters e
     where e.icrc_id = new.icrc_id
       and e.patient_id <> new.patient_id
       and e.id <> new.id
  ) then
    raise exception 'ICRC ID % is already another patient''s.', new.icrc_id
      using hint = 'icrc_id_taken';
  end if;
  return new;
end;
$$;

drop trigger if exists encounters_guard_icrc_id_owner on public.encounters;
create trigger encounters_guard_icrc_id_owner
  before insert or update of icrc_id, patient_id on public.encounters
  for each row execute function public.guard_icrc_id_owner();

-- The ER desk's registration.
create or replace function public.start_er_visit(
  p_visit jsonb,
  p_vitals jsonb default null,
  p_measurements jsonb default null,
  p_second_visit boolean default false,
  p_request_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_prior jsonb;
  v_patient uuid := nullif(p_visit ->> 'patient_id', '')::uuid;
  v_at timestamptz := coalesce(nullif(p_visit ->> 'timestamp', '')::timestamptz, now());
  v_open public.encounters%rowtype;
  v_icrc text := nullif(trim(coalesce(p_visit ->> 'icrc_id', '')), '');
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sign in to register a patient.' using errcode = '42501';
  end if;
  if not public.has_permission('create_encounter') then
    raise exception 'Registering an ER visit requires the create_encounter permission.'
      using errcode = '42501';
  end if;

  v_prior := public._pharmacy_request(p_request_id, 'er_visit');
  if v_prior is not null then
    return (select jsonb_build_object('id', e.id, 'icrc_id', e.icrc_id)
              from public.encounters e
             where e.id = (v_prior ->> 'result')::uuid);
  end if;

  if v_patient is null or not exists (select 1 from public.patients where id = v_patient) then
    raise exception 'Choose the patient first.';
  end if;
  if v_at > now() + interval '5 minutes' then
    raise exception 'The arrival time is in the future.' using hint = 'arrival_in_future';
  end if;

  if not coalesce(p_second_visit, false) then
    select * into v_open
      from public.encounters e
     where e.patient_id = v_patient
       and e.type = 'er'
       and e.discharge_date_time is null
       and e.cancelled_at is null
       and coalesce(e.is_no_show, false) = false
     order by e."timestamp" desc
     limit 1;
    if found then
      raise exception 'This patient already has an open ER visit.'
        using hint = 'open_er_visit', detail = v_open.id::text;
    end if;
  end if;

  if p_vitals is not null and not public.has_permission('record_vitals') then
    raise exception 'Recording vitals requires the record_vitals permission: leave them for the nurse.'
      using errcode = '42501';
  end if;
  if p_measurements is not null and not public.has_permission('record_anthropometrics') then
    raise exception 'Recording measurements requires the record_anthropometrics permission.'
      using errcode = '42501';
  end if;

  v_icrc := coalesce(v_icrc, public.next_icrc_id(public.hospital_day(v_at)));

  insert into public.encounters (
    patient_id, type, "timestamp", created_by, icrc_id, triage_level,
    casualty_tag, referral_source, referred_hospital_name, arrival_mode,
    arrival_mobility, accompanied_by, service_line_id, er_room_id
  ) values (
    v_patient, 'er', v_at, v_uid::text, v_icrc,
    nullif(p_visit ->> 'triage_level', '')::public.er_triage_level,
    nullif(p_visit ->> 'casualty_tag', ''),
    nullif(p_visit ->> 'referral_source', ''),
    nullif(p_visit ->> 'referred_hospital_name', ''),
    nullif(p_visit ->> 'arrival_mode', ''),
    nullif(p_visit ->> 'arrival_mobility', ''),
    nullif(p_visit ->> 'accompanied_by', ''),
    nullif(p_visit ->> 'service_line_id', '')::uuid,
    nullif(p_visit ->> 'er_room_id', '')::uuid
  )
  returning id into v_id;

  if p_vitals is not null then
    insert into public.vitals (
      patient_id, encounter_id, "timestamp", temperature, heart_rate,
      blood_pressure, spo2, created_by, taken_by, is_critical, critical_summary
    ) values (
      v_patient, v_id, v_at,
      nullif(p_vitals ->> 'temperature', '')::numeric,
      nullif(p_vitals ->> 'heart_rate', '')::int,
      nullif(p_vitals ->> 'blood_pressure', ''),
      nullif(p_vitals ->> 'spo2', '')::int,
      v_uid::text, v_uid::text,
      coalesce((p_vitals ->> 'is_critical')::boolean, false),
      nullif(p_vitals ->> 'critical_summary', '')
    );
  end if;

  if p_measurements is not null then
    insert into public.anthropometrics (
      patient_id, encounter_id, "timestamp", weight, height, muac,
      recorded_by_id, created_by
    ) values (
      v_patient, v_id, v_at,
      nullif(p_measurements ->> 'weight', '')::numeric,
      nullif(p_measurements ->> 'height', '')::numeric,
      nullif(p_measurements ->> 'muac', '')::numeric,
      v_uid::text, v_uid::text
    );
  end if;

  perform public._pharmacy_request_done(p_request_id, v_id);
  return jsonb_build_object('id', v_id, 'icrc_id', v_icrc);
end;
$$;

revoke all on function public.start_er_visit(jsonb, jsonb, jsonb, boolean, uuid) from public, anon;
grant execute on function public.start_er_visit(jsonb, jsonb, jsonb, boolean, uuid) to authenticated;
