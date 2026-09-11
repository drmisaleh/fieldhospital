-- Migration: 20260911020000_execute_encounter_discharge.sql
-- Description: Carry out a discharge in one transaction, and make executing
-- it the only way a disposition order is marked done.
--
-- SupabaseDatabaseService.executeEncounterDischarge made up to seven separate
-- requests: mark the order, read the encounter, reconcile the follow-up,
-- insert notes, update the encounter. A failure part way left the rest
-- undone - an order executed with no discharge, or a discharge with no
-- admission encounter behind it. Its note inserts also named generic_note and
-- initial_assessment columns that clinical_entries does not have (it keeps one
-- payload column), so every discharge that wrote a note failed after the
-- order had already been marked.
--
-- execute_encounter_discharge does all of it in one call, so it happens
-- completely or not at all. It replaces execute_disposition_order, which only
-- covered the first step.
--
-- A disposition order could also be marked 'executed' or 'completed' by
-- setting its status - a plan card button, the timeline chip, a referral
-- handover button - which recorded nothing about the patient leaving.
-- actions_guard_disposition_status refuses that now: the status of a
-- disposition order reaches 'executed' only inside execute_encounter_discharge.

-- ---------------------------------------------------------------------------
-- 1. A disposition order is executed by discharging through it.
--
-- Cancelling or discontinuing one is still an ordinary status change. The
-- exemption is a transaction-local setting only execute_encounter_discharge
-- sets, the same shape as app.discharge_order_encounter on the encounter
-- guard.
-- ---------------------------------------------------------------------------
create or replace function public.guard_disposition_order_status()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or new.category <> 'disposition' then
    return new;
  end if;

  if new.status not in ('executed', 'completed') then
    return new;
  end if;

  if tg_op = 'UPDATE' and new.status is not distinct from old.status then
    return new;
  end if;

  if coalesce(current_setting('app.executing_disposition_order', true), '') = new.id::text then
    return new;
  end if;

  raise exception
    'A disposition order is carried out by discharging through it, not by setting its status.'
    using errcode = '42501';
end;
$$;

comment on function public.guard_disposition_order_status() is
  'Refuses marking a disposition order executed or completed anywhere but '
  'execute_encounter_discharge.';

drop trigger if exists actions_guard_disposition_status on public.actions;
create trigger actions_guard_disposition_status
  before insert or update of status on public.actions
  for each row execute function public.guard_disposition_order_status();

-- ---------------------------------------------------------------------------
-- 2. execute_encounter_discharge
--
-- Who may call it:
--   with a disposition order - whoever may place a plan, carry one out at the
--     bedside, or discharge on their own authority (create_clinical_plan,
--     nursing_care_plans, close_encounter). Only close_encounter may carry out
--     a different disposition from the one ordered.
--   without one - close_encounter, or edit_encounter for an internal
--     transfer, which moves the patient but discharges no one.
--
-- The patient comes from the encounter and the author from auth.uid(); the
-- client names neither.
--
-- A re-save of the ER end-of-visit form runs this again, so the follow-up is
-- reconciled rather than added: the one the encounter points at, else the
-- newest encounter parented to it, is updated if it is the kind this
-- disposition needs and removed if not. Removing one takes delete_records, as
-- deleting an encounter always has, and fails - rolling everything back - if
-- it already carries clinical records.
--
-- Returns the follow-up encounter's id, or null when there is none.
-- ---------------------------------------------------------------------------
create or replace function public.execute_encounter_discharge(
  p_encounter_id           uuid,
  p_disposition            public.encounter_disposition,
  p_disposition_order_id   uuid        default null,
  p_discharged_at          timestamptz default null,
  p_discharge_summary      text        default null,
  p_checklist              jsonb       default null,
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
  v_raw        text;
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
  if p_disposition_order_id is not null then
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

    -- The disposition as ordered, read the way DispositionActionOrder.fromMap
    -- reads it: the current key or the two older ones, case-insensitive, the
    -- old admission values folded into inpatientAdmission, anything else
    -- dischargeHome.
    v_raw := coalesce(
      v_order.details ->> 'disposition',
      v_order.details ->> 'dispositionType',
      v_order.details ->> 'dischargeType'
    );
    v_ordered := case
      when lower(v_raw) in ('proceededtoadmission', 'scheduledadmission')
        then 'inpatientAdmission'
      else coalesce(
        (select e::text
           from unnest(enum_range(null::public.encounter_disposition)) as e
          where lower(e::text) = lower(v_raw)),
        'dischargeHome')
    end;

    -- A nurse carries the order out as written. Sending the patient
    -- somewhere else is a clinical decision, so it takes the authority to
    -- discharge.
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
                             when p_checklist is null
                               or jsonb_typeof(p_checklist) = 'null'
                               then '{}'::jsonb
                             else jsonb_build_object('checklistItems', p_checklist)
                           end,
           updated_at = v_now
     where id = v_order.id;
    perform set_config('app.executing_disposition_order', '', true);
  elsif p_disposition = 'internalTransfer' then
    if not public.has_permission('edit_encounter') then
      raise exception 'Moving a patient requires the edit_encounter permission.'
        using errcode = '42501';
    end if;
  elsif not public.has_permission('close_encounter') then
    raise exception
      'Recording a discharge without a disposition order requires the close_encounter permission.'
      using errcode = '42501';
  end if;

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
  --    earlier save made.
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

  -- 5. The discharge. A re-save keeps the time the patient actually left.
  --    Under an order the encounter guard admits it through
  --    app.discharge_order_encounter; without one the caller already holds
  --    close_encounter.
  if p_disposition_order_id is not null then
    perform set_config('app.discharge_order_encounter', v_enc.id::text, true);
  end if;
  update public.encounters
     set discharge_date_time    = coalesce(p_discharged_at, discharge_date_time, v_now),
         disposition            = p_disposition,
         discharged_by_id       = v_uid,
         referred_hospital_name = case
           when p_disposition = 'referToHospital'
             then nullif(trim(p_receiving_facility), '')
         end,
         follow_up_encounter_id = v_follow_id
   where id = v_enc.id;
  perform set_config('app.discharge_order_encounter', '', true);

  return v_follow_id;
end;
$$;

comment on function public.execute_encounter_discharge is
  'Records a discharge, internal transfer or other disposition in one '
  'transaction: executes the disposition order if given, reconciles the '
  'follow-up encounter, writes the notes, and stamps the encounter.';

-- Supabase's default privileges grant execute on new public functions to anon
-- as well; the function refuses anon anyway, but it should not be reachable.
revoke execute on function public.execute_encounter_discharge from public, anon;
grant execute on function public.execute_encounter_discharge to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Retire execute_disposition_order (20260910233000, 20260911010000).
-- ---------------------------------------------------------------------------
drop function if exists public.execute_disposition_order(
  uuid, public.encounter_disposition, timestamptz, jsonb
);

-- ---------------------------------------------------------------------------
-- 4. Sanity check
-- ---------------------------------------------------------------------------
do $$
begin
  if to_regprocedure('public.execute_disposition_order(uuid, public.encounter_disposition, timestamptz, jsonb)') is not null then
    raise exception 'execute_disposition_order still exists after migration';
  end if;
  if not exists (
    select 1 from pg_trigger
    where tgname = 'actions_guard_disposition_status'
      and tgrelid = 'public.actions'::regclass
  ) then
    raise exception 'actions_guard_disposition_status is missing after migration';
  end if;
end $$;
