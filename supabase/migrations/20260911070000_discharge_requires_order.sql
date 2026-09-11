-- Migration: 20260911070000_discharge_requires_order.sql
-- Description: Every discharge carries out a disposition order.
--
-- Encounters could be ended two ways: the ER end-visit form, which recorded a
-- discharge on the clinician's own authority with no order behind it, and the
-- Execute & Finalize dialog, which carried out an order. They asked for and
-- kept different things - the form had no bedside checklist, condition,
-- instructions or take-home medications - and only the order held the
-- bedside record at all. The form is gone: every encounter, of any type, ends
-- by a clinician ordering the disposition and it being carried out.
--
-- This makes that the only way in the database too:
--   - execute_encounter_discharge refuses a call without a disposition order,
--     and its order-less branches go;
--   - guard_encounter_transitions admits recording or changing a discharge
--     only inside execute_encounter_discharge (app.discharge_order_encounter),
--     for everyone - close_encounter no longer stamps one directly - and
--     refuses an encounter created already discharged. Clearing a discharge,
--     which reopens the visit (revert_encounter_discharge), still takes
--     close_encounter.

-- ---------------------------------------------------------------------------
-- 1. Guard: triage and discharge transitions on encounters.
-- ---------------------------------------------------------------------------
create or replace function public.guard_encounter_transitions()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_by_order  boolean;
  v_recording boolean;
  v_clearing  boolean;
begin
  if auth.uid() is null then
    return new;
  end if;

  -- coalesce matters: an unset setting is null, and a null here would make
  -- the checks below null, which IF reads as false.
  v_by_order :=
    coalesce(current_setting('app.discharge_order_encounter', true), '') = new.id::text;

  if tg_op = 'INSERT' then
    if new.triage_level is not null
       and not public.has_permission('triage_patient') then
      raise exception
        'Assigning a triage level requires the triage_patient permission';
    end if;

    if new.discharge_date_time is not null or new.disposition is not null then
      raise exception
        'An encounter is not created discharged; a discharge is recorded by carrying out a disposition order.';
    end if;

    return new;
  end if;

  if new.triage_level is distinct from old.triage_level
     and not public.has_permission('triage_patient') then
    raise exception
      'Changing the triage level requires the triage_patient permission';
  end if;

  -- Recording or changing a discharge: only by carrying out an order.
  v_recording :=
        (new.discharge_date_time is not null
         and new.discharge_date_time is distinct from old.discharge_date_time)
     or (new.disposition is not null
         and new.disposition is distinct from old.disposition);

  if v_recording and not v_by_order then
    raise exception
      'A discharge is recorded by carrying out a disposition order (Execute & Finalize Discharge).';
  end if;

  -- Clearing one reopens the visit: the same authority as discharging.
  v_clearing :=
        (new.discharge_date_time is null and old.discharge_date_time is not null)
     or (new.disposition is null and old.disposition is not null);

  if v_clearing and not public.has_permission('close_encounter') then
    raise exception
      'Reopening an encounter requires the close_encounter permission';
  end if;

  return new;
end;
$$;

comment on function public.guard_encounter_transitions() is
  'Requires triage_patient to change triage_level; admits a discharge only '
  'from execute_encounter_discharge, and clearing one only with close_encounter.';

-- ---------------------------------------------------------------------------
-- 2. execute_encounter_discharge: the disposition order is required.
--
-- Unchanged from 20260911030000 except where marked.
-- ---------------------------------------------------------------------------
create or replace function public.execute_encounter_discharge(
  p_encounter_id           uuid,
  p_disposition            public.encounter_disposition,
  p_disposition_order_id   uuid        default null,
  p_discharged_at          timestamptz default null,
  p_discharge_summary      text        default null,
  p_execution              jsonb       default null,
  p_is_daycare             boolean     default false,
  p_is_immediate           boolean     default true,
  p_scheduled_admission_at timestamptz default null,
  p_ward                   text        default null,
  p_bed_number             text        default null,
  p_transfer_reason        text        default null,
  p_clinic_id              uuid        default null,
  p_clinic_name            text        default null,
  p_opd_follow_up_at       timestamptz default null,
  p_opd_reason             text        default null,
  p_receiving_facility     text        default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now        timestamptz := now();
  v_uid        text := auth.uid()::text;
  v_author     text;
  v_role       text;
  v_enc        public.encounters%rowtype;
  v_order      public.actions%rowtype;
  v_ordered    text;
  v_kind       text;
  v_follow     public.encounters%rowtype;
  v_has_follow boolean := false;
  v_matches    boolean := false;
  v_follow_id  uuid;
  v_ward       text := nullif(trim(p_ward), '');
  v_bed        text := nullif(trim(p_bed_number), '');
begin
  if auth.uid() is null then
    raise exception 'Recording a discharge requires a signed-in user.'
      using errcode = '42501';
  end if;

  -- Changed: there is no discharge without a disposition order.
  if p_disposition_order_id is null then
    raise exception
      'A discharge carries out a disposition order. Order the disposition first, then carry it out.'
      using errcode = '22023';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;

  select name, role::text into v_author, v_role
    from public.profiles where id = auth.uid();
  v_author := coalesce(v_author, 'Staff');
  v_role   := coalesce(v_role, 'Provider');

  -- 1. Authority, and the order.
  if not (public.has_permission('close_encounter')
          or public.has_permission('create_clinical_plan')
          or public.has_permission('nursing_care_plans')) then
    raise exception 'You do not have permission to execute disposition orders.'
      using errcode = '42501';
  end if;

  select * into v_order from public.actions
   where id = p_disposition_order_id
     for update;
  if not found then
    raise exception 'Disposition order % was not found.', p_disposition_order_id
      using errcode = 'P0002';
  end if;
  if v_order.category <> 'disposition' then
    raise exception 'Order % is a % order, not a disposition order.',
      v_order.id, v_order.category
      using errcode = '22023';
  end if;
  if v_order.encounter_id <> v_enc.id then
    raise exception 'Disposition order % belongs to another encounter.', v_order.id
      using errcode = '22023';
  end if;
  if v_order.status in ('executed', 'completed', 'cancelled', 'discontinued') then
    raise exception 'This disposition order is already %.', v_order.status
      using errcode = '22023';
  end if;

  v_ordered := public.ordered_disposition(v_order.details);

  -- A nurse carries the order out as written. Sending the patient somewhere
  -- else is a clinical decision, so it takes the authority to discharge.
  if p_disposition::text <> v_ordered
     and not public.has_permission('close_encounter') then
    raise exception
      'This order is for %; carrying out a different disposition requires the close_encounter permission.',
      v_ordered
      using errcode = '42501';
  end if;

  perform set_config('app.executing_disposition_order', v_order.id::text, true);
  update public.actions
     set status     = 'executed',
         details    = coalesce(details, '{}'::jsonb)
                      || jsonb_build_object(
                           'executedById', v_uid,
                           'executedAt',   v_now)
                      || case
                           when p_execution is null
                             or jsonb_typeof(p_execution) <> 'object'
                             then '{}'::jsonb
                           else jsonb_build_object('execution', jsonb_strip_nulls(p_execution))
                         end,
         updated_at = v_now
   where id = v_order.id;
  perform set_config('app.executing_disposition_order', '', true);

  -- 2. An internal transfer moves the patient and leaves the encounter open.
  if p_disposition = 'internalTransfer' then
    update public.encounters
       set ward_number = coalesce(v_ward, ward_number),
           bed_number  = coalesce(v_bed, bed_number)
     where id = v_enc.id;

    insert into public.clinical_entries
      (encounter_id, patient_id, type, author_id, author_name, author_role, created_at, payload)
    values (
      v_enc.id, v_enc.patient_id, 'genericNote', v_uid, v_author, v_role, v_now,
      jsonb_build_object(
        'title',    'Internal Transfer Handover',
        'content',  'Internal Transfer to: ' || coalesce(v_ward, 'Unit')
                    || coalesce(' (Bed ' || v_bed || ')', '')
                    || coalesce(E'\nReason: ' || nullif(trim(p_transfer_reason), ''), ''),
        'category', 'Transfer Handover'
      )
    );
    return null;
  end if;

  -- 3. The follow-up this disposition leaves behind, reconciled with any an
  --    earlier discharge made (a revert removes it, so this is rare now).
  v_kind := case
    when p_disposition = 'scheduleOpd' then 'opd'
    when p_disposition = 'inpatientAdmission' and coalesce(p_is_immediate, true)
      then 'admission'
    when p_disposition = 'inpatientAdmission' then 'scheduledAdmission'
  end;

  if v_enc.follow_up_encounter_id is not null then
    select * into v_follow from public.encounters
     where id = v_enc.follow_up_encounter_id
       for update;
    v_has_follow := found;
  end if;
  if not v_has_follow then
    select * into v_follow from public.encounters
     where parent_encounter_id = v_enc.id
     order by "timestamp" desc
     limit 1
       for update;
    v_has_follow := found;
  end if;

  v_matches := v_has_follow and case v_kind
    when 'opd' then v_follow.type = 'opd'
    when 'admission' then
      v_follow.type = 'admission' and not v_follow.is_admission_scheduled
    when 'scheduledAdmission' then
      v_follow.type = 'admission' and v_follow.is_admission_scheduled
    else false
  end;

  if v_has_follow and not v_matches then
    if not public.has_permission('delete_records') then
      raise exception
        'The earlier % follow-up no longer fits this disposition, and removing it requires the delete_records permission. Cancel it from its own chart, then save again.',
        v_follow.type
        using errcode = '42501';
    end if;
    -- follow_up_encounter_id references it with no ON DELETE rule.
    update public.encounters set follow_up_encounter_id = null where id = v_enc.id;
    begin
      delete from public.encounters where id = v_follow.id;
    exception when foreign_key_violation then
      raise exception
        'The earlier % follow-up already has clinical records, so it cannot be replaced. Cancel it from its own chart, then save again.',
        v_follow.type
        using errcode = '23503';
    end;
  end if;

  if v_matches then
    v_follow_id := v_follow.id;
    if v_kind = 'opd' then
      update public.encounters
         set admission_date_time = coalesce(p_opd_follow_up_at, admission_date_time),
             clinic_id           = coalesce(p_clinic_id, clinic_id),
             clinic_name         = coalesce(nullif(trim(p_clinic_name), ''), clinic_name)
       where id = v_follow.id;
    elsif v_kind = 'scheduledAdmission' then
      update public.encounters
         set is_daycare          = coalesce(p_is_daycare, false),
             admission_date_time = coalesce(p_scheduled_admission_at, admission_date_time),
             ward_number         = coalesce(v_ward, ward_number)
       where id = v_follow.id;
    else
      update public.encounters
         set is_daycare  = coalesce(p_is_daycare, false),
             ward_number = coalesce(v_ward, ward_number),
             bed_number  = coalesce(v_bed, bed_number)
       where id = v_follow.id;
    end if;
  elsif v_kind = 'opd' then
    insert into public.encounters
      (patient_id, type, "timestamp", created_by, icrc_id, admission_date_time,
       parent_encounter_id, is_admission_scheduled, clinic_id, clinic_name)
    values (
      v_enc.patient_id, 'opd', v_now, v_uid, v_enc.icrc_id,
      coalesce(p_opd_follow_up_at, v_now + interval '3 days'),
      v_enc.id, true, p_clinic_id, nullif(trim(p_clinic_name), '')
    )
    returning id into v_follow_id;

    if nullif(trim(p_opd_reason), '') is not null then
      insert into public.clinical_entries
        (encounter_id, patient_id, type, author_id, author_name, author_role, created_at, payload)
      values (
        v_follow_id, v_enc.patient_id, 'initialAssessment', v_uid, v_author, v_role, v_now,
        jsonb_build_object(
          'chiefComplaint',     trim(p_opd_reason),
          'hpi',                '',
          'pastMedicalHistory', '',
          'physicalExam',       jsonb_build_object('generalAppearance', '')
        )
      );
    end if;
  elsif v_kind is not null then
    insert into public.encounters
      (patient_id, type, is_daycare, "timestamp", created_by, icrc_id,
       admission_date_time, ward_number, bed_number, parent_encounter_id,
       is_admission_scheduled)
    values (
      v_enc.patient_id, 'admission', coalesce(p_is_daycare, false), v_now, v_uid,
      v_enc.icrc_id,
      case when v_kind = 'admission' then v_now
           else coalesce(p_scheduled_admission_at, v_now + interval '7 days') end,
      v_ward,
      case when v_kind = 'admission' then v_bed end,
      v_enc.id,
      v_kind = 'scheduledAdmission'
    )
    returning id into v_follow_id;
  end if;

  -- 4. The discharge summary.
  if nullif(trim(p_discharge_summary), '') is not null then
    insert into public.clinical_entries
      (encounter_id, patient_id, type, author_id, author_name, author_role, created_at, payload)
    values (
      v_enc.id, v_enc.patient_id, 'genericNote', v_uid, v_author, v_role, v_now,
      jsonb_build_object(
        'title',    'Discharge Summary',
        'content',  trim(p_discharge_summary),
        'category', 'Discharge Summary'
      )
    );
  end if;

  -- 5. The discharge, admitted by the encounter guard through
  --    app.discharge_order_encounter - the only way one is recorded.
  perform set_config('app.discharge_order_encounter', v_enc.id::text, true);
  update public.encounters
     set discharge_date_time    = coalesce(p_discharged_at, discharge_date_time, v_now),
         disposition            = p_disposition,
         discharged_by_id       = v_uid,
         referred_hospital_name = case
           when p_disposition = 'referToHospital'
             then coalesce(
               nullif(trim(p_receiving_facility), ''),
               nullif(trim(v_order.details ->> 'receivingFacility'), ''))
         end,
         follow_up_encounter_id = v_follow_id
   where id = v_enc.id;
  perform set_config('app.discharge_order_encounter', '', true);

  return v_follow_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Sanity check
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from pg_proc
    where oid = 'public.execute_encounter_discharge(uuid, public.encounter_disposition, uuid, timestamptz, text, jsonb, boolean, boolean, timestamptz, text, text, text, uuid, text, timestamptz, text, text)'::regprocedure
      and prosrc like '%Order the disposition first%'
  ) then
    raise exception 'execute_encounter_discharge does not require an order after migration';
  end if;
end $$;
