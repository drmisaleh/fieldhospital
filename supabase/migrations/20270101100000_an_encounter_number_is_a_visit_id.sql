-- The number a visit takes when it is registered (dd.mm.yy.nnn) was called
-- the ICRC ID, after the organisation this was first built for. The app is
-- generic now: it is the visit ID. The column, the day counter table, the
-- numbering and guard functions, their triggers and the index are renamed;
-- the two functions whose bodies read the column are redefined to the new
-- name, unchanged otherwise. Data is untouched.

alter table public.encounters rename column icrc_id to visit_id;
alter index public.encounters_icrc_id_idx rename to encounters_visit_id_idx;

alter table public.icrc_day_counters rename to visit_day_counters;
alter table public.visit_day_counters rename constraint icrc_day_counters_pkey to visit_day_counters_pkey;
alter policy icrc_day_counters_select on public.visit_day_counters rename to visit_day_counters_select;

alter function public.next_icrc_id(date) rename to next_visit_id;
alter function public.encounters_take_icrc_id() rename to encounters_take_visit_id;
alter function public.guard_icrc_id_owner() rename to guard_visit_id_owner;
alter trigger encounters_take_icrc_id on public.encounters rename to encounters_take_visit_id;
alter trigger encounters_guard_icrc_id_owner on public.encounters rename to encounters_guard_visit_id_owner;

comment on column public.encounters.visit_id is
  'The visit''s number, dd.mm.yy.nnn: given by next_visit_id on registration unless the desk typed one.';
comment on table public.visit_day_counters is
  'One row a day: how many visit numbers next_visit_id has given out.';

-- ---------------------------------------------------------------------------
-- The bodies that named the old column.
-- ---------------------------------------------------------------------------
create or replace function public.next_visit_id(p_day date default current_date)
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
  -- A signed-in caller is an active user; the database's own jobs (no user)
  -- are not asked (20261225200000).
  if auth.uid() is not null and not public.is_active_user() then
    raise exception 'Only an active user takes a visit number.' using errcode = '42501';
  end if;
  insert into public.visit_day_counters (day, seq)
  values (p_day, 1)
  on conflict (day) do update
    set seq = public.visit_day_counters.seq + 1
  returning seq into v_seq;

  select max(nullif(regexp_replace(substr(e.visit_id, length(v_prefix) + 1), '\D', '', 'g'), '')::int)
    into v_used
    from public.encounters e
   where e.visit_id like v_prefix || '%';

  if v_used is not null and v_used >= v_seq then
    v_seq := v_used + 1;
    update public.visit_day_counters set seq = v_seq where day = p_day;
  end if;

  return v_prefix || lpad(v_seq::text, 3, '0');
end;
$$;

comment on function public.next_visit_id(date) is
  'The day''s next visit number (dd.mm.yy.nnn), past any already used; row-locked so two desks never share one.';

-- The rename kept its grants; stated again so they can be read here.
revoke execute on function public.next_visit_id(date) from public, anon;
grant execute on function public.next_visit_id(date) to authenticated;

create or replace function public.encounters_take_visit_id()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if nullif(trim(coalesce(new.visit_id, '')), '') is null
     and auth.uid() is not null
     and current_user = 'authenticated' then
    new.visit_id := public.next_visit_id(public.hospital_day(new."timestamp"));
  end if;
  return new;
end;
$$;

create or replace function public.guard_visit_id_owner()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.visit_id is null
     or (tg_op = 'UPDATE'
         and new.visit_id is not distinct from old.visit_id
         and new.patient_id is not distinct from old.patient_id) then
    return new;
  end if;
  if exists (
    select 1 from public.encounters e
     where e.visit_id = new.visit_id
       and e.patient_id <> new.patient_id
       and e.id <> new.id
  ) then
    raise exception 'Visit ID % is already another patient''s.', new.visit_id
      using hint = 'visit_id_taken';
  end if;
  return new;
end;
$$;

CREATE OR REPLACE FUNCTION public.start_er_visit(p_visit jsonb, p_vitals jsonb DEFAULT NULL::jsonb, p_measurements jsonb DEFAULT NULL::jsonb, p_second_visit boolean DEFAULT false, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_prior jsonb;
  v_patient uuid := nullif(p_visit ->> 'patient_id', '')::uuid;
  v_at timestamptz := coalesce(nullif(p_visit ->> 'timestamp', '')::timestamptz, now());
  v_open public.encounters%rowtype;
  v_visit_id text := nullif(trim(coalesce(p_visit ->> 'visit_id', '')), '');
  v_id uuid;
  v_line text;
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
    return (select jsonb_build_object('id', e.id, 'visit_id', e.visit_id)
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

  v_visit_id := coalesce(v_visit_id, public.next_visit_id(public.hospital_day(v_at)));

  insert into public.encounters (
    patient_id, type, "timestamp", created_by, visit_id, triage_level,
    casualty_tag, referral_source, referring_facility, arrival_mode,
    arrival_mobility, accompanied_by, service_line_id, er_room_id,
    chief_complaint
  ) values (
    v_patient, 'er', v_at, v_uid::text, v_visit_id,
    nullif(p_visit ->> 'triage_level', '')::public.er_triage_level,
    nullif(p_visit ->> 'casualty_tag', ''),
    nullif(p_visit ->> 'referral_source', ''),
    nullif(trim(coalesce(p_visit ->> 'referring_facility', '')), ''),
    nullif(p_visit ->> 'arrival_mode', ''),
    nullif(p_visit ->> 'arrival_mobility', ''),
    nullif(p_visit ->> 'accompanied_by', ''),
    nullif(p_visit ->> 'service_line_id', '')::uuid,
    nullif(p_visit ->> 'er_room_id', '')::uuid,
    nullif(trim(coalesce(p_visit ->> 'chief_complaint', '')), '')
  )
  returning id into v_id;

  -- The complaints, and the line the board reads, composed from them.
  if jsonb_typeof(p_visit -> 'complaints') = 'array'
     and jsonb_array_length(p_visit -> 'complaints') > 0 then
    v_line := public._write_encounter_complaints(v_id, p_visit -> 'complaints');
    update public.encounters set chief_complaint = v_line where id = v_id;
    perform public._add_complaint_modules(v_id, p_visit -> 'modules');
  end if;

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
  return jsonb_build_object('id', v_id, 'visit_id', v_visit_id);
end;
$function$;



CREATE OR REPLACE FUNCTION public.execute_encounter_discharge(p_encounter_id uuid, p_disposition encounter_disposition, p_disposition_order_id uuid DEFAULT NULL::uuid, p_discharged_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_discharge_summary text DEFAULT NULL::text, p_execution jsonb DEFAULT NULL::jsonb, p_is_daycare boolean DEFAULT false, p_is_immediate boolean DEFAULT true, p_scheduled_admission_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ward text DEFAULT NULL::text, p_bed_number text DEFAULT NULL::text, p_transfer_reason text DEFAULT NULL::text, p_clinic_id uuid DEFAULT NULL::uuid, p_clinic_name text DEFAULT NULL::text, p_opd_follow_up_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_opd_reason text DEFAULT NULL::text, p_receiving_facility text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    -- To another ward the old bed number is not a bed there: the patient
    -- is unplaced until a bed is given (20261224200001). The move is kept.
    update public.encounters
       set ward_number = coalesce(v_ward, ward_number),
           bed_number  = case
             when v_ward is not null
                  and public.resolve_ward_id(v_ward) is distinct from v_enc.ward_id
               then v_bed
             else coalesce(v_bed, bed_number)
           end
     where id = v_enc.id;

    insert into public.bed_moves
      (encounter_id, from_ward_id, from_bed, to_ward_id, to_bed, reason, moved_by, moved_by_name)
    select e.id, v_enc.ward_id, v_enc.bed_number, e.ward_id, e.bed_number,
           coalesce(nullif(trim(p_transfer_reason), ''), 'Internal transfer'),
           auth.uid(), coalesce(v_author, 'Staff')
      from public.encounters e
     where e.id = v_enc.id;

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
      (patient_id, type, "timestamp", created_by, visit_id, admission_date_time,
       parent_encounter_id, is_admission_scheduled, clinic_id, clinic_name)
    values (
      -- Changed (20261118100000): the visit is filed on the day it is booked
      -- for, as every booked encounter is, not on the day it was booked.
      v_enc.patient_id, 'opd',
      coalesce(p_opd_follow_up_at, v_now + interval '3 days'),
      v_uid, v_enc.visit_id,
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
      (patient_id, type, is_daycare, "timestamp", created_by, visit_id,
       admission_date_time, ward_number, bed_number, parent_encounter_id,
       is_admission_scheduled)
    values (
      v_enc.patient_id, 'admission', coalesce(p_is_daycare, false), v_now, v_uid,
      v_enc.visit_id,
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
$function$;


