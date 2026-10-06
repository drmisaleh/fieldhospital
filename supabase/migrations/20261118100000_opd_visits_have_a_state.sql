-- An outpatient visit has a state, and a booked one is filed on its own day.
--
-- The OPD portal knew only "active" (no discharge) and "completed". A visit
-- booked for next month was an active consultation from the moment it was
-- booked, a patient who never came left a visit open for ever, and nobody
-- could see who was waiting or for how long.
--
-- 1. encounters gains consult_started_at, cancelled_at and cancel_reason.
--    With is_admission_scheduled and is_no_show, which the encounter form
--    already keeps, a visit's state is read off its row (opd_visit_state):
--
--      done            discharge_date_time is set
--      cancelled       cancelled_at is set
--      no-show         is_no_show
--      booked          is_admission_scheduled
--      in consultation consult_started_at is set
--      waiting         otherwise: arrived, not yet seen
--
--    A booked visit's "timestamp" is the time it is booked for, as the
--    encounter form has always filed one; on arrival it becomes the arrival
--    time and admission_date_time keeps what it was booked for.
--
-- 2. set_opd_visit_state moves a visit between them: check in, start the
--    consultation, send back to the queue, no-show, cancel (with a reason),
--    restore. Security invoker: it is an encounter update, under
--    encounters_update (edit_encounter) and the encounter guard like any
--    other.
--
-- 3. execute_encounter_discharge files the OPD follow-up it books on the
--    follow-up's date. It wrote "timestamp" = now() and kept the date in
--    admission_date_time, which nothing on the OPD side reads: the return
--    visit sat in the day's queue as active and never appeared on its day.
--
-- 4. Existing rows: those follow-ups move to their booked day, and visits the
--    OPD portal booked for a later time (open, dated in the future, not
--    flagged) are marked booked.
--
-- 5. outpatient_clinics.quick_orders: the one-tap orders a clinic offers,
--    configured per clinic instead of fixed in the app. Seeded, once, with
--    the list the app carried.
--
-- 6. revert_encounter_discharge found the follow-up's visit-reason note by
--    its time matching the follow-up's, which (3) breaks: the note is now
--    tagged origin = dischargeFollowUp, existing ones before they move.

-- ---------------------------------------------------------------------------
-- 1. The columns, and the state they make.
-- ---------------------------------------------------------------------------
alter table public.encounters
  add column if not exists consult_started_at timestamptz,
  add column if not exists cancelled_at       timestamptz,
  add column if not exists cancel_reason      text;

comment on column public.encounters.consult_started_at is
  'OPD: when a clinician called the patient in. Null while waiting.';
comment on column public.encounters.cancelled_at is
  'OPD: when the visit was cancelled - a booking withdrawn, or a patient who left without being seen.';
comment on column public.encounters.cancel_reason is
  'OPD: why the visit was cancelled.';

alter table public.encounters
  drop constraint if exists encounters_cancel_has_reason;
alter table public.encounters
  add constraint encounters_cancel_has_reason
  check (cancelled_at is null or nullif(trim(cancel_reason), '') is not null);

create or replace function public.opd_visit_state(e public.encounters)
returns text
language sql
stable
set search_path = public
as $$
  select case
    when e.discharge_date_time is not null then 'done'
    when e.cancelled_at is not null        then 'cancelled'
    when e.is_no_show                      then 'noShow'
    when e.is_admission_scheduled          then 'booked'
    when e.consult_started_at is not null  then 'inConsultation'
    else 'waiting'
  end
$$;

comment on function public.opd_visit_state(public.encounters) is
  'An outpatient visit''s state, read off its row: done, cancelled, noShow, booked, inConsultation or waiting.';

revoke execute on function public.opd_visit_state(public.encounters) from public, anon;
grant execute on function public.opd_visit_state(public.encounters) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Moving a visit.
-- ---------------------------------------------------------------------------
create or replace function public.set_opd_visit_state(
  p_encounter_id uuid,
  p_state        text,
  p_reason       text default null
)
returns text
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_enc  public.encounters%rowtype;
  v_from text;
  v_now  timestamptz := now();
begin
  if auth.uid() is null then
    raise exception 'Changing a visit requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Changing a visit requires the edit_encounter permission.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters
   where id = p_encounter_id
     for update;
  if not found then
    raise exception 'Visit % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;
  if v_enc.type <> 'opd' then
    raise exception 'Only an outpatient visit is checked in, called or marked a no-show.'
      using errcode = '22023';
  end if;

  v_from := public.opd_visit_state(v_enc);
  if v_from = 'done' then
    raise exception 'This visit has been signed off; reopen it before changing it.'
      using errcode = '22023';
  end if;

  case p_state
    -- Arrived, or sent back to the queue.
    when 'waiting' then
      if v_from in ('booked', 'noShow') then
        update public.encounters
           set is_admission_scheduled = false,
               is_no_show             = false,
               admission_date_time    = coalesce(admission_date_time, "timestamp"),
               "timestamp"            = v_now
         where id = v_enc.id;
      elsif v_from = 'inConsultation' then
        update public.encounters set consult_started_at = null where id = v_enc.id;
      else
        raise exception 'A visit that is % cannot be put in the queue.', v_from
          using errcode = '22023';
      end if;

    -- Called in. A booked patient standing at the desk is checked in too.
    when 'inConsultation' then
      if v_from in ('booked', 'noShow') then
        update public.encounters
           set is_admission_scheduled = false,
               is_no_show             = false,
               admission_date_time    = coalesce(admission_date_time, "timestamp"),
               "timestamp"            = v_now,
               consult_started_at     = v_now
         where id = v_enc.id;
      elsif v_from = 'waiting' then
        update public.encounters set consult_started_at = v_now where id = v_enc.id;
      else
        raise exception 'A visit that is % cannot be called in.', v_from
          using errcode = '22023';
      end if;

    when 'noShow' then
      if v_from <> 'booked' then
        raise exception 'Only a booked visit is a no-show; this one is %.', v_from
          using errcode = '22023';
      end if;
      update public.encounters set is_no_show = true where id = v_enc.id;

    -- A booking withdrawn, or a patient who left without being seen.
    when 'cancelled' then
      if nullif(trim(p_reason), '') is null then
        raise exception 'Say why the visit is cancelled.'
          using errcode = '22023';
      end if;
      if v_from not in ('booked', 'noShow', 'waiting') then
        raise exception 'A visit that is % cannot be cancelled.', v_from
          using errcode = '22023';
      end if;
      update public.encounters
         set cancelled_at  = v_now,
             cancel_reason = trim(p_reason),
             is_no_show    = false
       where id = v_enc.id;

    -- Undo a no-show or a cancellation: back to what it was before.
    when 'restore' then
      if v_from not in ('noShow', 'cancelled') then
        raise exception 'Only a no-show or a cancelled visit is restored; this one is %.', v_from
          using errcode = '22023';
      end if;
      update public.encounters
         set is_no_show    = false,
             cancelled_at  = null,
             cancel_reason = null
       where id = v_enc.id;

    else
      raise exception 'Unknown visit state %.', p_state
        using errcode = '22023';
  end case;

  select * into v_enc from public.encounters where id = p_encounter_id;
  return public.opd_visit_state(v_enc);
end;
$$;

comment on function public.set_opd_visit_state(uuid, text, text) is
  'Checks an outpatient visit in (waiting), calls it in (inConsultation), marks a booking a noShow, '
  'cancels it with a reason, or restores a no-show or cancellation. Returns the new state.';

revoke execute on function public.set_opd_visit_state(uuid, text, text) from public, anon;
grant execute on function public.set_opd_visit_state(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. The OPD follow-up a discharge books is filed on its own date.
--
-- execute_encounter_discharge: unchanged from 20261110100000 except where
-- marked (20261118100000).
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

  -- Added (20261109100000): what happens to each follow-up this encounter
  -- ordered that is still open - kept on the patient, done, or cancelled.
  -- None is left undecided.
  perform public.apply_follow_up_decisions(
    v_enc.id,
    case when jsonb_typeof(p_execution -> 'followUpDecisions') = 'array'
         then p_execution -> 'followUpDecisions'
         else '[]'::jsonb end
  );

  -- Added (20261110100000): a lab draw timed for after the patient has
  -- left - the rest of a series, tomorrow's 06:00 bloods - is cancelled
  -- with them. Nobody wants it, so nobody is asked.
  perform set_config('app.status_reason', 'Patient discharged', true);
  update public.actions
     set status  = 'cancelled',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'cancelReason', 'Patient discharged',
           'cancelledAt', date_trunc('milliseconds', v_now),
           'cancelledBy', v_author,
           'cancelledById', auth.uid())
   where encounter_id = v_enc.id
     and category = 'laboratory'
     and lower(status) in ('requested', 'held')
     and public.lab_draw_at(details) > v_now;
  perform set_config('app.status_reason', '', true);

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
         -- Changed (20261118100000): moved with its booking while it is
         -- still only booked; an arrived visit keeps its arrival time.
         set "timestamp"         = case when is_admission_scheduled
                                        then coalesce(p_opd_follow_up_at, "timestamp")
                                        else "timestamp" end,
             admission_date_time = coalesce(p_opd_follow_up_at, admission_date_time),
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
      -- Changed (20261118100000): the visit is filed on the day it is booked
      -- for, as every booked encounter is, not on the day it was booked.
      v_enc.patient_id, 'opd',
      coalesce(p_opd_follow_up_at, v_now + interval '3 days'),
      v_uid, v_enc.icrc_id,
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
          'physicalExam',       jsonb_build_object('generalAppearance', ''),
          -- Added (20261118100000): how revert_encounter_discharge knows it.
          -- It matched the note's time to the follow-up's, which is now the
          -- day it is booked for.
          'origin',             'dischargeFollowUp'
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
-- 4. Existing rows.
-- ---------------------------------------------------------------------------

-- The visit-reason note each of those follow-ups was written with is known
-- to revert_encounter_discharge by its time matching the follow-up's. Tag it
-- before the follow-up moves, as new ones are tagged.
update public.clinical_entries ce
   set payload = coalesce(ce.payload, '{}'::jsonb)
                 || jsonb_build_object('origin', 'dischargeFollowUp')
  from public.encounters e
 where ce.encounter_id = e.id
   and ce.type = 'initialAssessment'
   and ce.created_at = e."timestamp"
   -- A signed note is a record in its own right, and a revert leaves it.
   and ce.status = 'draft'
   and e.type = 'opd'
   and e.is_admission_scheduled
   and e.parent_encounter_id is not null
   and e.discharge_date_time is null
   and coalesce(ce.payload ->> 'origin', '') <> 'dischargeFollowUp';

-- The follow-ups a discharge booked, filed on the day they were booked, move
-- to the day they are for. Only while still booked: one that has been
-- checked in already carries its arrival time.
update public.encounters
   set "timestamp" = admission_date_time
 where type = 'opd'
   and is_admission_scheduled
   and parent_encounter_id is not null
   and admission_date_time is not null
   and discharge_date_time is null
   and "timestamp" is distinct from admission_date_time;

-- Visits the OPD portal booked ahead were open visits dated in the future.
update public.encounters
   set is_admission_scheduled = true
 where type = 'opd'
   and not is_admission_scheduled
   and not is_no_show
   and discharge_date_time is null
   and "timestamp" > now();

-- ---------------------------------------------------------------------------
-- 5. A clinic's quick orders.
--
-- Each element: { id, kind: medication|laboratory|radiology, group, label,
-- detail, drug, drugProductId, dose, route, frequency, duration, indication,
-- cautions[], tests[], modality, bodySite }. A medication without a dose
-- opens the order form instead of ordering. Seeded once, when the column is
-- added, so a clinic an administrator has emptied stays empty on a re-run.
-- ---------------------------------------------------------------------------
do $do$
begin
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public'
       and table_name   = 'outpatient_clinics'
       and column_name  = 'quick_orders'
  ) then
    alter table public.outpatient_clinics
      add column quick_orders jsonb not null default '[]'::jsonb;

    update public.outpatient_clinics set quick_orders = $seed$[
      {"id": "amoxicillin-500", "kind": "medication", "group": "Antibiotics",
       "label": "Amoxicillin 500 mg", "detail": "PO TDS × 5 days (15 caps)",
       "drug": "Amoxicillin", "dose": "500 mg", "route": "PO", "frequency": "TID", "duration": "5 days"},
      {"id": "ciprofloxacin-500", "kind": "medication", "group": "Antibiotics",
       "label": "Ciprofloxacin 500 mg", "detail": "PO BD × 5 days (10 tabs)",
       "drug": "Ciprofloxacin", "dose": "500 mg", "route": "PO", "frequency": "BID", "duration": "5 days",
       "cautions": ["notInPregnancy"]},
      {"id": "doxycycline-100", "kind": "medication", "group": "Antibiotics",
       "label": "Doxycycline 100 mg", "detail": "PO BD × 7 days (14 caps)",
       "drug": "Doxycycline", "dose": "100 mg", "route": "PO", "frequency": "BID", "duration": "7 days",
       "cautions": ["notInPregnancy"]},
      {"id": "paracetamol-1000", "kind": "medication", "group": "Analgesics",
       "label": "Paracetamol 1000 mg", "detail": "PO QDS PRN × 5 days (20 tabs)",
       "drug": "Paracetamol"},
      {"id": "ibuprofen-400", "kind": "medication", "group": "Analgesics",
       "label": "Ibuprofen 400 mg", "detail": "PO TDS with food × 5 days (15 tabs)",
       "drug": "Ibuprofen", "dose": "400 mg", "route": "PO", "frequency": "TID", "duration": "5 days"},
      {"id": "omeprazole-20", "kind": "medication", "group": "GI",
       "label": "Omeprazole 20 mg", "detail": "PO OD before breakfast × 14 days",
       "drug": "Omeprazole", "dose": "20 mg", "route": "PO", "frequency": "QD", "duration": "14 days"},
      {"id": "ors", "kind": "medication", "group": "GI",
       "label": "Oral Rehydration Salts (ORS)", "detail": "1 sachet in 1 L water PO PRN (4 pkts)",
       "drug": "Oral rehydration salts", "dose": "1 sachet", "route": "PO", "frequency": "AD LIB",
       "indication": "After each loose stool"},
      {"id": "ferrous-folic", "kind": "medication", "group": "Supplements",
       "label": "Ferrous Sulfate + Folic Acid", "detail": "200 mg/0.4 mg PO OD × 30 days",
       "drug": "Ferrous sulfate + folic acid", "dose": "1 tablet", "route": "PO", "frequency": "QD", "duration": "30 days"},
      {"id": "multivitamins", "kind": "medication", "group": "Supplements",
       "label": "Multivitamins Tablet", "detail": "PO OD × 30 days (30 tabs)",
       "drug": "Multivitamins", "dose": "1 tablet", "route": "PO", "frequency": "QD", "duration": "30 days"},
      {"id": "cbc", "kind": "laboratory", "group": "Labs",
       "label": "Complete Blood Count (CBC)", "detail": "Haematology routine work-up",
       "tests": ["Complete Blood Count (CBC)"]},
      {"id": "urinalysis", "kind": "laboratory", "group": "Labs",
       "label": "Urinalysis (Dipstick)", "detail": "Routine urine screening",
       "tests": ["Urinalysis (Dipstick)"]},
      {"id": "malaria-rdt", "kind": "laboratory", "group": "Labs",
       "label": "Malaria RDT", "detail": "Rapid antigen test",
       "tests": ["Malaria Rapid Diagnostic Test"]},
      {"id": "cxr-pa", "kind": "radiology", "group": "Imaging",
       "label": "Chest X-Ray (PA view)", "detail": "Outpatient diagnostic radiology",
       "modality": "X-Ray", "bodySite": "Chest (PA view)"},
      {"id": "pelvic-us", "kind": "radiology", "group": "Imaging",
       "label": "Pelvic / Obstetric US", "detail": "Outpatient ultrasound evaluation",
       "modality": "Ultrasound", "bodySite": "Pelvis / obstetric"}
    ]$seed$::jsonb;
  end if;
end
$do$;

alter table public.outpatient_clinics
  drop constraint if exists outpatient_clinics_quick_orders_is_array;
alter table public.outpatient_clinics
  add constraint outpatient_clinics_quick_orders_is_array
  check (jsonb_typeof(quick_orders) = 'array');

comment on column public.outpatient_clinics.quick_orders is
  'The one-tap orders the clinic offers on the OPD consultation screen, in order.';

-- ---------------------------------------------------------------------------
-- 6. Reverting a discharge still removes the follow-up it booked.
--
-- revert_encounter_discharge: unchanged from 20260911060000 except where
-- marked (20261118100000).
-- ---------------------------------------------------------------------------
create or replace function public.revert_encounter_discharge(p_encounter_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_closed     constant text[] := array['executed', 'completed', 'cancelled', 'discontinued'];
  v_enc        public.encounters%rowtype;
  v_follow     public.encounters%rowtype;
  v_has_follow boolean := false;
  v_order      public.actions%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Reverting a visit requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('close_encounter') then
    raise exception 'Reverting a discharge requires the close_encounter permission.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;
  if v_enc.discharge_date_time is null and v_enc.disposition is null then
    raise exception 'This visit has not been ended, so there is nothing to revert.'
      using errcode = '22023';
  end if;

  -- The follow-up the discharge made: the one the encounter points at, else
  -- the newest encounter parented to it.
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

  -- 1. The discharge, and the pointer, which has to go before the follow-up
  --    can. The encounter guard admits this: the caller holds close_encounter.
  update public.encounters
     set discharge_date_time    = null,
         disposition            = null,
         discharged_by_id       = null,
         referred_hospital_name = null,
         follow_up_encounter_id = null
   where id = v_enc.id;

  -- 2. The follow-up.
  if v_has_follow then
    -- Changed (20261118100000): the note the discharge wrote is tagged. Its
    -- time no longer matches the follow-up's, which is the booked day.
    delete from public.clinical_entries
     where encounter_id = v_follow.id
       and type = 'initialAssessment'
       and (payload ->> 'origin' = 'dischargeFollowUp'
            or created_at = v_follow."timestamp");
    begin
      delete from public.encounters where id = v_follow.id;
    exception when foreign_key_violation then
      raise exception
        'The % follow-up already has clinical records, so the visit was not reverted. Handle it from its own chart first.',
        v_follow.type
        using errcode = '23503';
    end;
  end if;

  -- 3. The order that discharge carried out is unfulfilled again - unless
  --    another has been opened since, which the one-open rule would refuse.
  select * into v_order from public.actions
   where category = 'disposition'
     and encounter_id = v_enc.id
     and status = 'executed'
   order by coalesce((details ->> 'executedAt')::timestamptz, updated_at) desc
   limit 1
     for update;

  if found and not exists (
    select 1 from public.actions
     where category = 'disposition'
       and encounter_id = v_enc.id
       and not (status = any(v_closed))
  ) then
    update public.actions
       set status     = case
                          when nullif(details ->> 'dispatchedAt', '') is not null
                            then 'dispatched'
                          else 'ordered'
                        end,
           details    = (coalesce(details, '{}'::jsonb)
                          - 'executedById' - 'executedAt' - 'execution')
                        || jsonb_build_object(
                             'revertedById', auth.uid()::text,
                             'revertedAt',   now()),
           updated_at = now()
     where id = v_order.id;
  end if;
end;
$$;

revoke execute on function public.revert_encounter_discharge(uuid) from public, anon;
grant execute on function public.revert_encounter_discharge(uuid) to authenticated;
