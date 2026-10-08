-- A patient moves between beds and wards, and the move is kept.
--
-- A ward patient's bed was set when they were admitted and changed only by
-- editing the encounter, which kept no record; an internal transfer to
-- another ward kept the old bed number, so the patient landed in a bed of
-- the new ward nobody chose (or was refused it, now that a bed holds one
-- patient). The only trace of a transfer was a handover note.
--
-- move_bed moves an arrived, open admission to another bed of its ward or
-- of another active ward, for whoever edits encounters. The bed is checked
-- as any other (encounters_take_bed: a number within the ward, or
-- Overflow, and not one already held), the ward's gender and service line
-- as on admission (encounters_sync_unit). Every move is kept in bed_moves,
-- with who and why. A transfer carried out from a disposition order is kept
-- there too, and to another ward takes only the bed it names.
--
-- The bed and ward of a patient in a bed are no longer changed by editing
-- the encounter: a signed-in user's direct change is refused.

create table if not exists public.bed_moves (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete restrict,
  from_ward_id uuid references public.wards(id) on delete restrict,
  from_bed text,
  to_ward_id uuid references public.wards(id) on delete restrict,
  to_bed text,
  reason text,
  moved_at timestamptz not null default now(),
  moved_by uuid,
  moved_by_name text not null default 'Staff'
);

create index if not exists bed_moves_encounter_idx on public.bed_moves (encounter_id, moved_at);

alter table public.bed_moves enable row level security;

drop policy if exists bed_moves_select on public.bed_moves;
create policy bed_moves_select on public.bed_moves
  for select using (public.is_active_user());

revoke all on public.bed_moves from anon;
revoke insert, update, delete on public.bed_moves from authenticated;
grant select on public.bed_moves to authenticated;

create or replace function public.move_bed(
  p_encounter_id uuid,
  p_ward_id uuid,
  p_bed text,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
  v_ward public.wards%rowtype;
  v_bed text := public.normalise_bed(p_bed);
  v_name text;
  v_after public.encounters%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Sign in to move a patient.' using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Moving a patient between beds requires the edit_encounter permission.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % not found', p_encounter_id;
  end if;
  if v_enc.type <> 'admission'
     or v_enc.discharge_date_time is not null
     or v_enc.cancelled_at is not null
     or coalesce(v_enc.is_no_show, false)
     or coalesce(v_enc.is_admission_scheduled, false) then
    raise exception 'Only a patient in a bed is moved: this admission is closed or not yet arrived.'
      using hint = 'not_in_bed';
  end if;

  select * into v_ward from public.wards where id = p_ward_id;
  if not found or not v_ward.is_active then
    raise exception 'That ward is not in use.';
  end if;
  if v_enc.ward_id is not distinct from p_ward_id and v_enc.bed_number is not distinct from v_bed then
    return;
  end if;

  update public.encounters
     set ward_id = p_ward_id,
         ward_number = p_ward_id::text,
         bed_number = v_bed
   where id = p_encounter_id
  returning * into v_after;

  select coalesce(p.name, 'Staff') into v_name from public.profiles p where p.id = auth.uid();
  insert into public.bed_moves
    (encounter_id, from_ward_id, from_bed, to_ward_id, to_bed, reason, moved_by, moved_by_name)
  values (p_encounter_id, v_enc.ward_id, v_enc.bed_number, v_after.ward_id, v_after.bed_number,
          nullif(trim(coalesce(p_reason, '')), ''), auth.uid(), coalesce(v_name, 'Staff'));
end;
$$;

revoke all on function public.move_bed(uuid, uuid, text, text) from public, anon;
grant execute on function public.move_bed(uuid, uuid, text, text) to authenticated;

-- A patient in a bed changes bed or ward only through move_bed (or a
-- transfer order), which keep the move.
create or replace function public.guard_bed_move()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is null or current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if old.type = 'admission'
     and old.discharge_date_time is null
     and old.cancelled_at is null
     and coalesce(old.is_no_show, false) = false
     and coalesce(old.is_admission_scheduled, false) = false
     and (new.bed_number is distinct from old.bed_number
          or new.ward_id is distinct from old.ward_id
          or new.ward_number is distinct from old.ward_number) then
    raise exception 'A patient is moved between beds with Move bed, which keeps the move.'
      using hint = 'use_move_bed';
  end if;
  return new;
end;
$$;

drop trigger if exists encounters_guard_bed_move on public.encounters;
create trigger encounters_guard_bed_move
  before update of bed_number, ward_id, ward_number on public.encounters
  for each row execute function public.guard_bed_move();

-- execute_encounter_discharge, as 20261118100000 left it, but for the
-- internal transfer's bed and its record in bed_moves.
create or replace function public.execute_encounter_discharge(p_encounter_id uuid, p_disposition encounter_disposition, p_disposition_order_id uuid DEFAULT NULL::uuid, p_discharged_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_discharge_summary text DEFAULT NULL::text, p_execution jsonb DEFAULT NULL::jsonb, p_is_daycare boolean DEFAULT false, p_is_immediate boolean DEFAULT true, p_scheduled_admission_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ward text DEFAULT NULL::text, p_bed_number text DEFAULT NULL::text, p_transfer_reason text DEFAULT NULL::text, p_clinic_id uuid DEFAULT NULL::uuid, p_clinic_name text DEFAULT NULL::text, p_opd_follow_up_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_opd_reason text DEFAULT NULL::text, p_receiving_facility text DEFAULT NULL::text)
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
$function$;
