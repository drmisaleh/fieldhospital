-- Migration: 20261109100000_follow_ups_outlive_their_visit.sql
-- Description: A follow-up belongs to the patient, not to the visit that
-- ordered it: it stays open until someone says it was done or why it is
-- withdrawn, the clinician who ordered it is told when it falls due, and the
-- encounter's attending when it is a day overdue.
--
-- A follow-up order ('Repeat CT in 48 h') is an actions row, category
-- followUp, its target date in details.targetDate. Until now nothing read the
-- date: once the visit closed the order was out of sight, and the day it fell
-- due passed unremarked - the failure follow-ups exist to prevent.
--
--   1. follow_up_target_at(): the target date as a timestamptz, immutable so
--      it can be indexed; the sweep's index.
--   2. close_follow_up() (internal), complete_follow_up() and
--      cancel_follow_up(): Done with an optional note, Cancelled with a
--      reason - one write each, the reason on the order's history. Cancelled
--      reads as withdrawn, not done (action_is_open, the app's standing);
--      discontinue_order's 'discontinued' would read as done.
--   3. A completed plan no longer waits on its follow-ups: they outlive it.
--      A cancelled plan still does - withdrawing a plan says nothing about
--      whether the follow-up it ordered is still wanted.
--   4. execute_encounter_discharge applies a decision for each open follow-up
--      the encounter ordered - keep (it stays on the patient), done or
--      cancel - from p_execution.followUpDecisions, and refuses a discharge
--      that leaves one undecided.
--   5. sweep_follow_ups(), every 15 minutes under pg_cron: follow_up_due to
--      the ordering clinician when the target date passes, follow_up_overdue
--      to the encounter's attending (20261108100000) a day later.
--
-- No column is added or dropped on actions.

-- ---------------------------------------------------------------------------
-- 1. The target date, indexable.
-- ---------------------------------------------------------------------------
-- The app writes targetDate as UTC ISO-8601 with a Z (AppDateTimeUtils), so
-- the cast does not depend on the session time zone and immutable is honest.
-- A malformed value is no date rather than an error inside an index.
create or replace function public.follow_up_target_at(p_details jsonb)
returns timestamptz
language plpgsql
immutable
set search_path = public
as $$
begin
  return nullif(btrim(p_details ->> 'targetDate'), '')::timestamptz;
exception when others then
  return null;
end;
$$;

comment on function public.follow_up_target_at(jsonb) is
  'A follow-up order''s details.targetDate as a timestamptz, or null.';

create index if not exists actions_follow_up_target_idx
  on public.actions (public.follow_up_target_at(details))
  where category = 'followUp';

-- ---------------------------------------------------------------------------
-- 2. Closing a follow-up: done, or cancelled with a reason.
-- ---------------------------------------------------------------------------
-- Internal: callers decide who may. p_status is 'completed' or 'cancelled'.
create or replace function public.close_follow_up(
  p_action_id uuid,
  p_status    text,
  p_note      text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action public.actions;
  v_note   text := nullif(btrim(p_note), '');
  v_name   text;
  v_now    timestamptz := date_trunc('milliseconds', now());
begin
  if p_status not in ('completed', 'cancelled') then
    raise exception 'A follow-up is closed as completed or cancelled, not %.', p_status
      using errcode = '22023';
  end if;
  if p_status = 'cancelled' and v_note is null then
    raise exception 'A follow-up is cancelled with a reason.' using errcode = 'P0001';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That follow-up no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category::text <> 'followUp' then
    raise exception 'Order % is not a follow-up.', p_action_id using errcode = '22023';
  end if;
  if not public.action_is_open(v_action) then
    raise exception 'This follow-up is already closed.' using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.status_reason', coalesce(v_note, ''), true);
  update public.actions
     set status  = p_status,
         details = coalesce(details, '{}'::jsonb) || case p_status
           when 'completed' then jsonb_strip_nulls(jsonb_build_object(
             'completedAt', v_now,
             'completedBy', coalesce(v_name, 'Staff'),
             'completedById', auth.uid(),
             'completionNote', v_note))
           else jsonb_build_object(
             'cancelReason', v_note,
             'cancelledAt', v_now,
             'cancelledBy', coalesce(v_name, 'Staff'),
             'cancelledById', auth.uid())
         end
   where id = v_action.id;
  perform set_config('app.status_reason', '', true);
end;
$$;

comment on function public.close_follow_up(uuid, text, text) is
  'Internal: closes an open follow-up as completed (optional note) or '
  'cancelled (reason). Callers check who may.';

revoke execute on function public.close_follow_up(uuid, text, text) from public, anon, authenticated;

-- Done: whoever may update a follow-up today (actions_update) - the doctors
-- who place orders and the nurses who carry out nursing care.
create or replace function public.complete_follow_up(p_action_id uuid, p_note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in to mark a follow-up done.' using errcode = '42501';
  end if;
  if not (public.has_permission('create_clinical_plan')
          or public.has_permission('nursing_care_plans')) then
    raise exception 'Marking a follow-up done is for clinicians and nurses.'
      using errcode = '42501';
  end if;
  perform public.close_follow_up(p_action_id, 'completed', p_note);
end;
$$;

comment on function public.complete_follow_up(uuid, text) is
  'Marks an open follow-up done, with an optional note.';

revoke execute on function public.complete_follow_up(uuid, text) from public, anon;
grant execute on function public.complete_follow_up(uuid, text) to authenticated, service_role;

-- Cancelled: a clinical decision, so for whoever may place orders.
create or replace function public.cancel_follow_up(p_action_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in to cancel a follow-up.' using errcode = '42501';
  end if;
  if not public.has_permission('create_clinical_plan') then
    raise exception 'Cancelling a follow-up is for whoever may place orders.'
      using errcode = '42501';
  end if;
  perform public.close_follow_up(p_action_id, 'cancelled', p_reason);
end;
$$;

comment on function public.cancel_follow_up(uuid, text) is
  'Withdraws an open follow-up with a reason, for whoever may place orders.';

revoke execute on function public.cancel_follow_up(uuid, text) from public, anon;
grant execute on function public.cancel_follow_up(uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. A completed plan does not wait on its follow-ups.
--
-- Unchanged from 20261104100000 except where marked.
-- ---------------------------------------------------------------------------
create or replace function public.plan_open_orders(p_plan_id uuid, p_closing_as text)
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(title order by title), '{}')
    from (
      select a.title from public.actions a
       where a.plan_id = p_plan_id and public.action_is_open(a)
         -- Added: a follow-up outlives a plan that is finished; it stays on
         -- the patient until it is done or cancelled itself.
         and not (a.category::text = 'followUp' and p_closing_as = 'completed')
      union all
      select m.medication_name from public.medication_orders m
       where m.plan_id = p_plan_id
         and lower(m.status::text) not in ('completed', 'discontinued', 'cancelled')
    ) open_orders
$$;

comment on function public.plan_open_orders(uuid, text) is
  'The titles of a plan''s orders and medications still open; closing it as '
  'completed, its follow-ups do not count.';

revoke execute on function public.plan_open_orders(uuid, text) from public, anon;
grant execute on function public.plan_open_orders(uuid, text) to authenticated, service_role;

-- The one-argument form stays for anything calling it: every open order.
create or replace function public.plan_open_orders(p_plan_id uuid)
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select public.plan_open_orders(p_plan_id, null)
$$;

revoke execute on function public.plan_open_orders(uuid) from public, anon;
grant execute on function public.plan_open_orders(uuid) to authenticated, service_role;

create or replace function public.guard_plan_close()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_open text[];
begin
  if new.status::text in ('completed', 'cancelled')
     and old.status::text in ('active', 'draft') then
    -- Changed: closing as completed leaves its follow-ups open.
    v_open := public.plan_open_orders(new.id, new.status::text);
    if cardinality(v_open) > 0 then
      raise exception '% still open: %. Finish or cancel % first.',
        case when cardinality(v_open) = 1 then '1 order is'
             else cardinality(v_open) || ' orders are' end,
        array_to_string(v_open[1:3], ', ')
          || case when cardinality(v_open) > 3
                  then ' and ' || (cardinality(v_open) - 3) || ' more' else '' end,
        case when cardinality(v_open) = 1 then 'it' else 'them' end
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Every discharge decides on the follow-ups its encounter ordered.
-- ---------------------------------------------------------------------------
-- Internal, called by execute_encounter_discharge. p_decisions is
-- [{actionId, decision: keep|done|cancel, note}]. Every open follow-up of
-- the encounter must have one; a decision for anything else is refused.
create or replace function public.apply_follow_up_decisions(
  p_encounter_id uuid,
  p_decisions    jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_open      uuid[];
  v_undecided text[];
  d           record;
begin
  select coalesce(array_agg(a.id), '{}') into v_open
    from public.actions a
   where a.encounter_id = p_encounter_id
     and a.category = 'followUp'
     and public.action_is_open(a);

  select coalesce(array_agg(a.title order by a.title), '{}') into v_undecided
    from public.actions a
   where a.id = any (v_open)
     and not exists (
       select 1 from jsonb_array_elements(coalesce(p_decisions, '[]'::jsonb)) x
        where public.try_uuid(x ->> 'actionId') = a.id
          and x ->> 'decision' in ('keep', 'done', 'cancel'));

  if cardinality(v_undecided) > 0 then
    raise exception
      'Decide what happens to each open follow-up before the discharge: %.',
      array_to_string(v_undecided, ', ')
      using errcode = 'P0001';
  end if;

  for d in
    select public.try_uuid(x ->> 'actionId') as action_id,
           x ->> 'decision' as decision,
           x ->> 'note' as note
      from jsonb_array_elements(coalesce(p_decisions, '[]'::jsonb)) x
  loop
    if d.action_id is null or not (d.action_id = any (v_open)) then
      raise exception 'A follow-up decision names an order that is not an open follow-up of this encounter.'
        using errcode = '22023';
    end if;
    if d.decision = 'done' then
      perform public.close_follow_up(d.action_id, 'completed', d.note);
    elsif d.decision = 'cancel' then
      if not public.has_permission('create_clinical_plan') then
        raise exception 'Cancelling a follow-up is for whoever may place orders.'
          using errcode = '42501';
      end if;
      perform public.close_follow_up(d.action_id, 'cancelled', d.note);
    end if;
    -- keep: nothing to write. It stays open, on the patient.
  end loop;
end;
$$;

comment on function public.apply_follow_up_decisions(uuid, jsonb) is
  'Internal: applies the discharge''s keep/done/cancel decision to each open '
  'follow-up of the encounter, refusing if one is undecided.';

revoke execute on function public.apply_follow_up_decisions(uuid, jsonb) from public, anon, authenticated;

-- execute_encounter_discharge: unchanged from 20260911070000 except where
-- marked.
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
-- 5. The reminder: due to the orderer, overdue to the attending.
-- ---------------------------------------------------------------------------
-- An inactive orderer (left the mission) or a missing or inactive attending
-- falls through to whoever may place orders on duty: telling too many people
-- is recoverable, telling nobody is not. p_lookback keeps the first run from
-- raising every follow-up that was ever missed. Dedupe is per follow-up and
-- target date, so a re-dated follow-up is reminded of again, and a run every
-- 15 minutes tells each person once.
create or replace function public.sweep_follow_ups(
  p_escalate_after interval default '24 hours',
  p_lookback       interval default '7 days'
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sent      integer := 0;
  v_fallback  uuid[];
  v_orderer   uuid;
  v_attending uuid;
  v_to        uuid[];
  r           record;
begin
  for r in
    select a.id, a.patient_id, a.encounter_id, a.title, a.requested_by_id,
           public.follow_up_target_at(a.details) as due_at,
           a.details ->> 'targetDate' as due_key,
           e.attending_id,
           p.name as patient_name
      from public.actions a
      join public.encounters e on e.id = a.encounter_id
      left join public.patients p on p.id = a.patient_id
     where a.category = 'followUp'
       and public.follow_up_target_at(a.details) <= now()
       and public.follow_up_target_at(a.details) > now() - p_lookback
       and public.action_is_open(a)
  loop
    select id into v_orderer from public.profiles
     where id = public.try_uuid(r.requested_by_id) and is_active;
    select id into v_attending from public.profiles
     where id = r.attending_id and is_active;

    if v_orderer is null or v_attending is null then
      v_fallback := coalesce(v_fallback,
                             public.responders_with_permission('create_clinical_plan'));
    end if;

    -- Due: the orderer, else the attending, else whoever is on.
    v_to := case
      when v_orderer is not null then array[v_orderer]
      when v_attending is not null then array[v_attending]
      else v_fallback
    end;
    v_sent := v_sent + public.notify_users(
      p_recipients    => v_to,
      p_category      => 'follow_up_due',
      p_severity      => 'warning',
      p_title         => 'Follow-up due: ' || coalesce(r.patient_name, 'a patient')
                         || ' - ' || r.title,
      p_body          => 'Due ' || to_char(r.due_at at time zone 'UTC', 'DD Mon HH24:MI')
                         || ' UTC. Mark it done, or cancel it with a reason.',
      p_dedupe_suffix => r.id::text || ':' || coalesce(r.due_key, ''),
      p_patient_id    => r.patient_id,
      p_encounter_id  => r.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => r.id,
      p_action_route  => '/encounters/' || r.encounter_id::text || '/orders'
    );

    -- Overdue: the attending (else whoever is on), and the orderer too.
    if r.due_at <= now() - p_escalate_after then
      select coalesce(array_agg(distinct x), '{}'::uuid[]) into v_to
        from unnest(
               case when v_attending is not null then array[v_attending]
                    else v_fallback end
               || array[v_orderer]
             ) as x
       where x is not null;
      v_sent := v_sent + public.notify_users(
        p_recipients    => v_to,
        p_category      => 'follow_up_overdue',
        p_severity      => 'warning',
        p_title         => 'Follow-up overdue: ' || coalesce(r.patient_name, 'a patient')
                           || ' - ' || r.title,
        p_body          => 'Was due ' || to_char(r.due_at at time zone 'UTC', 'DD Mon HH24:MI')
                           || ' UTC and is still open.',
        p_dedupe_suffix => r.id::text || ':' || coalesce(r.due_key, ''),
        p_patient_id    => r.patient_id,
        p_encounter_id  => r.encounter_id,
        p_source_table  => 'actions',
        p_source_id     => r.id,
        p_action_route  => '/encounters/' || r.encounter_id::text || '/orders'
      );
    end if;
  end loop;

  return v_sent;
end;
$$;

comment on function public.sweep_follow_ups(interval, interval) is
  'Reminds the orderer of a follow-up when it falls due, and the encounter''s '
  'attending once it is overdue. Every 15 minutes under pg_cron.';

revoke execute on function public.sweep_follow_ups(interval, interval) from public, anon, authenticated;
grant execute on function public.sweep_follow_ups(interval, interval) to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('follow-ups-sweep')
      where exists (select 1 from cron.job where jobname = 'follow-ups-sweep');
    perform cron.schedule('follow-ups-sweep', '*/15 * * * *',
                          $cron$select public.sweep_follow_ups();$cron$);
  else
    raise notice 'pg_cron is not installed; sweep_follow_ups() is installed but not scheduled.';
  end if;
end;
$$;

-- To stop it without dropping anything:
--   select cron.unschedule('follow-ups-sweep');
