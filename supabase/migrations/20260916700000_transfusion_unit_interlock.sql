-- Migration: 20260916700000_transfusion_unit_interlock.sql
-- Description: The bedside check verifies a unit, not a typed string
-- (docs/blood-bank-design.md phase 4). This is the safety objective of the
-- whole blood bank.
--
-- Phase 4a (20260911210000) built the administration half properly: the
-- second nurse's check, the baseline/15-minute/completion vitals, the
-- reaction pathway. What it had nothing to check against was the unit.
-- transfusion_observations.unit_number is free text with no referent, and
-- medication_administration.blood_unit_number likewise, so two nurses have
-- been reading a label aloud and typing what they saw. Nothing could tell
-- that the bag exists, is unexpired, passed screening, or was crossmatched
-- for this patient rather than the one in the next bed. Wrong-unit
-- transfusion is the classic fatal error and it lands exactly there.
--
--   - blood_unit_id, a real foreign key, on both tables. The old text
--     columns stay: they are what was actually typed at the time, and
--     rewriting history to match a unit we matched later would be a
--     fabrication.
--   - The backfill only links what resolves unambiguously against a donation
--     number. Anything else stays null, and the count is reported rather than
--     guessed at.
--   - New starts must carry the key. The constraint is added NOT VALID so it
--     binds every new row without retrospectively invalidating the history
--     that could not have had one.
--   - blood_group_refusal_reason is shared by issue_blood_unit and the
--     bedside, so the two cannot drift apart on the question that matters
--     most: may this blood go into this patient.
--   - Completing a unit, or stopping it for a reaction, marks it transfused.
--     A unit stopped for a reaction does not go back on the shelf; it goes to
--     the laboratory with the patient's sample.

-- ---------------------------------------------------------------------------
-- 1. The key
-- ---------------------------------------------------------------------------
alter table public.transfusion_observations
  add column if not exists blood_unit_id uuid references public.blood_units (id);

alter table public.medication_administration
  add column if not exists blood_unit_id uuid references public.blood_units (id);

create index if not exists transfusion_observations_unit_idx
  on public.transfusion_observations (blood_unit_id)
  where blood_unit_id is not null;

comment on column public.transfusion_observations.unit_number is
  'What was typed at the bedside. Historical: blood_unit_id is the referent from 20260916700000 on.';

-- ---------------------------------------------------------------------------
-- 2. Backfill what resolves, and say what did not
-- ---------------------------------------------------------------------------
do $$
declare
  v_linked    integer;
  v_unlinked  integer;
begin
  update public.transfusion_observations o
     set blood_unit_id = u.id
    from public.blood_units u
   where o.blood_unit_id is null
     and nullif(trim(coalesce(o.unit_number, '')), '') is not null
     and lower(trim(u.donation_number)) = lower(trim(o.unit_number));
  get diagnostics v_linked = row_count;

  update public.medication_administration a
     set blood_unit_id = u.id
    from public.blood_units u
   where a.blood_unit_id is null
     and nullif(trim(coalesce(a.blood_unit_number, '')), '') is not null
     and lower(trim(u.donation_number)) = lower(trim(a.blood_unit_number));

  select count(*) into v_unlinked
    from public.transfusion_observations
   where blood_unit_id is null
     and nullif(trim(coalesce(unit_number, '')), '') is not null;

  raise notice 'Transfusion observations linked to a unit: %. Left unlinked (no such donation number): %.',
    v_linked, v_unlinked;
end $$;

-- ---------------------------------------------------------------------------
-- 3. From here on a start carries the key
-- ---------------------------------------------------------------------------
-- NOT VALID on purpose: every row written from now on is checked, and the
-- history that predates the registry is left as it stands rather than being
-- declared invalid for a key it could never have had.
do $$
begin
  alter table public.medication_administration
    add constraint medication_administration_transfusion_unit_check
    check (event_type is distinct from 'transfusionStart' or blood_unit_id is not null)
    not valid;
exception when duplicate_object then null;
end $$;

-- ---------------------------------------------------------------------------
-- 4. One answer to "may this blood go into this patient"
-- ---------------------------------------------------------------------------
-- Null when it may. Shared by issue_blood_unit and record_transfusion_event
-- so the fridge and the bedside cannot disagree.
create or replace function public.blood_group_refusal_reason(
  p_component  text,
  p_abo        text,
  p_rh         text,
  p_patient_id uuid
)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_group public.patient_confirmed_group;
  v_check record;
begin
  select * into v_group from public.patient_confirmed_group where patient_id = p_patient_id;

  if not found then
    -- No confirmed group: the universal options only. The two-sample rule
    -- doing its work, not being waived.
    if (p_component in ('prbc', 'wholeBlood') and p_abo = 'o' and p_rh = 'negative')
       or (p_component in ('ffp', 'cryoprecipitate') and p_abo = 'ab') then
      return null;
    end if;
    return 'This patient has no confirmed group (two agreeing samples are needed), '
           'so only O negative red cells or AB plasma may be given.';
  end if;

  select * into v_check from public.check_blood_compatibility(
    p_component, v_group.abo, v_group.rh, p_abo, p_rh,
    public.patient_childbearing_potential(p_patient_id));

  if not v_check.allowed then
    return v_check.reason;
  end if;
  return null;
end;
$$;

comment on function public.blood_group_refusal_reason(text, text, text, uuid) is
  'Why this unit may not go into this patient, or null. Shared by issue and the bedside.';

-- ---------------------------------------------------------------------------
-- 5. The five checks, at the bedside
-- ---------------------------------------------------------------------------
-- Null when the unit may be hung for this patient, else why not. This is the
-- interlock: what two nurses reading a label cannot verify, this does.
create or replace function public.transfusion_start_refusal_reason(
  p_blood_unit_id uuid,
  p_patient_id    uuid
)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_unit public.blood_units;
begin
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
$$;

comment on function public.transfusion_start_refusal_reason(uuid, uuid) is
  'Why this unit may not be hung for this patient, or null. The bedside interlock.';

-- ---------------------------------------------------------------------------
-- 6. issue_blood_unit shares the group answer
-- ---------------------------------------------------------------------------
create or replace function public.issue_blood_unit(
  p_blood_unit_id uuid,
  p_patient_id    uuid,
  p_destination   text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_unit    public.blood_units;
  v_xm      public.blood_current_crossmatch;
  v_refusal text;
begin
  if not public.has_permission('issue_blood') then
    raise exception 'You do not have permission to issue blood.' using errcode = '42501';
  end if;

  select * into v_unit from public.blood_units where id = p_blood_unit_id for update;
  if not found then
    raise exception 'Unit % was not found.', p_blood_unit_id using errcode = 'P0002';
  end if;

  if v_unit.status <> 'crossmatched' then
    raise exception 'Unit % is %, not crossmatched.',
      v_unit.donation_number, v_unit.status using errcode = 'P0001';
  end if;
  if v_unit.reserved_for_patient_id is distinct from p_patient_id then
    raise exception 'Unit % is held for another patient.',
      v_unit.donation_number using errcode = 'P0001';
  end if;
  if public.blood_unit_use_by(v_unit.component, v_unit.expires_at, v_unit.thawed_at) <= now() then
    raise exception 'Unit % is past its use-by.', v_unit.donation_number using errcode = 'P0001';
  end if;
  if not public.blood_screening_complete(v_unit.screening) then
    raise exception 'Unit % has not completed screening.',
      v_unit.donation_number using errcode = 'P0001';
  end if;

  select * into v_xm from public.blood_current_crossmatch where blood_unit_id = v_unit.id;
  if not found or v_xm.patient_id <> p_patient_id then
    raise exception 'Unit % has no compatible crossmatch for this patient.',
      v_unit.donation_number using errcode = 'P0001';
  end if;
  if v_xm.specimen_valid_until <= now() then
    raise exception 'The crossmatch specimen for unit % expired at %; draw a fresh one.',
      v_unit.donation_number, v_xm.specimen_valid_until using errcode = 'P0001';
  end if;

  v_refusal := public.blood_group_refusal_reason(
    v_unit.component, v_unit.abo, v_unit.rh, p_patient_id);
  if v_refusal is not null then
    raise exception '%', v_refusal using errcode = 'P0001';
  end if;

  perform public.record_blood_unit_event(
    v_unit, 'issued', coalesce(nullif(trim(coalesce(p_destination, '')), ''), 'Issued'),
    p_patient_id);
  update public.blood_units
     set status = 'issued', issued_at = now(), updated_at = now()
   where id = v_unit.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. The bedside, with the interlock
-- ---------------------------------------------------------------------------
-- As 20260911210000, plus: a start names a real unit and is refused unless
-- all five checks pass, and a completion or a reaction marks that unit
-- transfused.
create or replace function public.record_transfusion_event(
  p_order_id       uuid,
  p_observation    jsonb,
  p_administration jsonb default null,
  p_vitals         jsonb default null,
  p_hold_reason    text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       text := auth.uid()::text;
  v_order     public.medication_orders%rowtype;
  v_event     text := p_administration ->> 'event_type';
  v_timepoint text := p_observation ->> 'timepoint';
  v_at        timestamptz := coalesce(nullif(p_observation ->> 'observed_at', '')::timestamptz, now());
  v_unit_mar  uuid := nullif(p_observation ->> 'administration_id', '')::uuid;
  v_by        text := coalesce(nullif(p_administration ->> 'administered_by_id', ''), auth.uid()::text);
  v_vitals_id uuid;
  v_admin_id  uuid;
  v_obs_id    uuid;
  v_unit_id   uuid;
  v_refusal   text;
  v_unit      public.blood_units;
begin
  if auth.uid() is null then
    raise exception 'Recording a transfusion requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Recording a transfusion requires the administer_medication permission.'
      using errcode = '42501';
  end if;

  if coalesce(v_timepoint, '') not in ('baseline', 'fifteenMinutes', 'completion', 'reaction') then
    raise exception 'Not a transfusion observation.' using errcode = '22023';
  end if;
  if p_administration is not null
     and coalesce(v_event, '') not in ('transfusionStart', 'transfusionComplete', 'reaction') then
    raise exception 'Not a transfusion event: a unit is started, completed or stopped for a reaction.'
      using errcode = '22023';
  end if;
  if p_hold_reason is not null and v_timepoint <> 'reaction' then
    raise exception 'Only a reaction holds a transfusion order.' using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found then
    raise exception 'Medication order % no longer exists.', p_order_id using errcode = 'P0002';
  end if;
  if coalesce(v_order.therapy_category, '') <> 'bloodProduct' then
    raise exception 'Medication order % is not a blood order.', p_order_id using errcode = '22023';
  end if;
  if v_order.status::text <> 'active' then
    raise exception 'This transfusion order is %, so nothing more can be given on it.',
      case v_order.status::text when 'onHold' then 'on hold' else v_order.status::text end
      using errcode = '22023';
  end if;
  if v_unit_mar is not null and not exists (
    select 1 from public.medication_administration
     where id = v_unit_mar
       and medication_order_id = v_order.id
       and event_type = 'transfusionStart'
  ) then
    raise exception 'That unit was not started on this order.' using errcode = '22023';
  end if;

  -- Which unit this step is about: named on a start, carried from the start
  -- on every step after it. A later step cannot name a different one.
  if v_event = 'transfusionStart' then
    v_unit_id := nullif(p_administration ->> 'blood_unit_id', '')::uuid;
  else
    select blood_unit_id into v_unit_id
      from public.medication_administration where id = v_unit_mar;
  end if;

  -- The second nurse's check, and the interlock behind it.
  if v_event = 'transfusionStart' then
    if nullif(p_administration ->> 'witness_id', '') is null then
      raise exception 'A second nurse must check the unit before it is started.'
        using errcode = '42501';
    end if;
    if p_administration ->> 'witness_id' = v_by then
      raise exception 'The second check must be by another nurse.' using errcode = '42501';
    end if;
    if nullif(p_administration ->> 'blood_unit_number', '') is null then
      raise exception 'Record the unit''s number before starting it.' using errcode = '22023';
    end if;
    if v_unit_id is null then
      raise exception 'Scan or select the unit: a typed number is not enough to start a transfusion.'
        using errcode = '22023';
    end if;

    -- What two people reading a label cannot verify.
    v_refusal := public.transfusion_start_refusal_reason(v_unit_id, v_order.patient_id);
    if v_refusal is not null then
      raise exception '%', v_refusal using errcode = 'P0001';
    end if;
  end if;

  -- 1. The vitals.
  if p_vitals is not null then
    insert into public.vitals
      (patient_id, encounter_id, "timestamp", blood_pressure, heart_rate, temperature,
       respiratory_rate, spo2, created_by, taken_by, is_critical, critical_summary)
    values (
      v_order.patient_id,
      v_order.encounter_id,
      coalesce(nullif(p_vitals ->> 'timestamp', '')::timestamptz, v_at),
      nullif(p_vitals ->> 'blood_pressure', ''),
      (p_vitals ->> 'heart_rate')::int,
      (p_vitals ->> 'temperature')::numeric,
      (p_vitals ->> 'respiratory_rate')::int,
      (p_vitals ->> 'spo2')::int,
      coalesce(nullif(p_vitals ->> 'created_by', ''), v_uid),
      coalesce(nullif(p_vitals ->> 'taken_by', ''), v_uid),
      coalesce((p_vitals ->> 'is_critical')::boolean, false),
      nullif(p_vitals ->> 'critical_summary', '')
    )
    returning id into v_vitals_id;
  end if;

  -- 2. The MAR record.
  if p_administration is not null then
    insert into public.medication_administration
    select * from jsonb_populate_record(
      null::public.medication_administration,
      p_administration || jsonb_build_object(
        'id',                  gen_random_uuid(),
        'medication_order_id', v_order.id,
        'patient_id',          v_order.patient_id,
        'encounter_id',        v_order.encounter_id,
        'medication_name',     v_order.medication_name,
        'blood_unit_id',       to_jsonb(v_unit_id),
        'administered_time',   coalesce(nullif(p_administration -> 'administered_time', 'null'::jsonb),
                                        to_jsonb(v_at)),
        'administered_by_id',  v_by,
        'is_amended',          false,
        'amended_by_id',       null,
        'amendment_reason',    null,
        'amended_at',          null,
        'created_at',          now()
      )
    )
    returning id into v_admin_id;
  end if;

  -- 3. The observation, against the unit's start.
  insert into public.transfusion_observations
    (patient_id, encounter_id, medication_order_id, administration_id, unit_number,
     blood_unit_id, timepoint, observed_at, vitals_id, recorded_by_id, reaction, notes)
  values (
    v_order.patient_id,
    v_order.encounter_id,
    v_order.id,
    coalesce(v_unit_mar, v_admin_id),
    nullif(p_observation ->> 'unit_number', ''),
    v_unit_id,
    v_timepoint,
    v_at,
    v_vitals_id,
    coalesce(nullif(p_observation ->> 'recorded_by_id', ''), v_uid),
    case when jsonb_typeof(p_observation -> 'reaction') = 'object' then p_observation -> 'reaction' end,
    nullif(p_observation ->> 'notes', '')
  )
  returning id into v_obs_id;

  -- 4. The unit's own end. A completion or a reaction is terminal for the
  --    bag: a unit stopped for a reaction does not go back on the shelf, it
  --    goes to the laboratory with the patient's sample.
  if v_unit_id is not null and v_event in ('transfusionComplete', 'reaction') then
    select * into v_unit from public.blood_units where id = v_unit_id for update;
    if found and v_unit.status = 'issued' then
      perform public.record_blood_unit_event(
        v_unit, 'transfused',
        case when v_event = 'reaction' then 'Stopped for a reaction' else 'Transfused' end,
        v_order.patient_id);
      update public.blood_units
         set status = 'transfused', updated_at = now()
       where id = v_unit.id;
    end if;
  end if;

  -- 5. After a reaction, the order waits for a doctor.
  if p_hold_reason is not null then
    update public.medication_orders
       set status = 'onHold', updated_at = now()
     where id = v_order.id;
    insert into public.medication_order_actions
      (id, medication_order_id, medication_name, action_type, performed_by_id, performed_at, reason)
    values
      (gen_random_uuid(), v_order.id, v_order.medication_name, 'hold', v_uid, v_at, p_hold_reason);
  end if;

  return coalesce(v_admin_id, v_obs_id);
end;
$$;

comment on function public.record_transfusion_event(uuid, jsonb, jsonb, jsonb, text) is
  'One step of a unit, in one transaction. A start is refused unless the unit is issued to this patient, in date, screened and compatible.';
