-- Migration: 20260908170000_notifications_phase2.sql
-- Description: Phase 2 of the notification system - critical observations,
--   acknowledgement, on-duty addressing, and the remaining event sources
--   (surgery scheduling, immediate triage).
--
-- Three things arrive together here, and they belong together:
--
--   1. `vitals` learns whether what was recorded is outside critical limits.
--   2. `notifications` learns what "someone has taken responsibility for this"
--      means, as a timestamp rather than as widget state.
--   3. Addressing stops being "everyone who could act" and becomes "everyone
--      on duty who can act", using the duty roster from 20260908090000.
--
-- Phase 3 keeps the time-based sources (medication doses due and overdue, which
-- need pg_cron because nothing writes a row when a dose becomes due) and
-- escalation of unacknowledged critical alerts.

-- ---------------------------------------------------------------------------
-- 1. Criticality on vitals.
--
--    The classification is computed by the client and stored here, rather than
--    recomputed in SQL. That is deliberate and it is a trade:
--
--    The thresholds live in Dart (ClinicalThresholds in
--    lib/data/models/clinical_value_interpretation.dart) and already drive
--    every colour and warning the clinician sees. Restating them in plpgsql
--    would create a second copy that silently drifts from the first, and the
--    failure mode of drift is a chart that shows a value in red while the
--    database considers it unremarkable - or the reverse. One source of truth,
--    evaluated at the moment of writing, is worth more here than defence
--    against a client that lies about its own observations; a clinician who
--    wanted to suppress an alert could simply record a different number.
--
--    What this does buy is that the *fan-out* stays server-side: the client
--    says "this reading is critical", and the database alone decides who is
--    told and records that they were.
-- ---------------------------------------------------------------------------
alter table public.vitals
  add column if not exists is_critical      boolean not null default false,
  add column if not exists critical_summary text;

comment on column public.vitals.is_critical is
  'Set by the writing client from ClinicalThresholds. Drives notify_on_critical_vital().';
comment on column public.vitals.critical_summary is
  'Human-readable list of the values that breached, e.g. "SpO2 82% - Critical Low".';

create index if not exists vitals_critical_idx
  on public.vitals (encounter_id, "timestamp" desc)
  where is_critical;

-- ---------------------------------------------------------------------------
-- 2. Acknowledgement.
--
--    Distinct from read_at, and the distinction is the point. read_at says the
--    notification appeared on someone's screen. acknowledged_at says a named
--    clinician confirmed they are dealing with it - which is the question
--    asked after an adverse event, and the one a badge count cannot answer.
--    recipient_id already identifies who, so no separate acknowledged_by is
--    needed.
-- ---------------------------------------------------------------------------
alter table public.notifications
  add column if not exists acknowledged_at timestamptz;

comment on column public.notifications.acknowledged_at is
  'When the recipient confirmed they are acting on this. Required for severity = critical.';

create index if not exists notifications_unacknowledged_idx
  on public.notifications (recipient_id)
  where severity = 'critical' and acknowledged_at is null;

-- Widen the column grant from phase 1. Still only the two receipt columns:
-- title, body and severity remain unwritable by their recipient.
grant update (read_at, acknowledged_at) on public.notifications to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Addressing: who is actually here right now.
--
--    Phase 1 addressed by permission alone, which is correct for a lab queue -
--    the work waits for whoever next opens the portal. It is wrong for a
--    deteriorating patient, where the alert needs to reach someone present.
-- ---------------------------------------------------------------------------
create or replace function public.on_duty_staff()
returns uuid[]
language sql
stable
security definer
set search_path = public
as $$
  -- Joined through shift_departments rather than shift_assignments.shift_id:
  -- that column is nullable (it is a denormalised convenience), while
  -- shift_department_id is not null, so this path cannot miss an assignment.
  select coalesce(array_agg(distinct sa.staff_id), '{}'::uuid[])
    from public.shift_assignments sa
    join public.shift_departments sd on sd.id = sa.shift_department_id
    join public.shifts s on s.id = sd.shift_id
   where sa.staff_id is not null
     and s.status in ('published', 'active')
     and now() between s.starts_at and s.ends_at;
$$;

comment on function public.on_duty_staff() is
  'Staff assigned to a published or active shift covering this moment.';

-- On-duty holders of a permission, falling back to every holder.
--
-- The fallback is the whole reason this is a function rather than an
-- intersection written inline at each call site. A hospital running without a
-- published roster - the first week of a deployment, a shift nobody got round
-- to publishing, a roster that lapsed overnight - must still raise critical
-- alerts. Telling too many people is recoverable; telling nobody is not.
create or replace function public.responders_with_permission(p_perm text)
returns uuid[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_holders uuid[];
  v_on_duty uuid[];
  v_present uuid[];
begin
  v_holders := public.users_with_permission(p_perm);
  v_on_duty := public.on_duty_staff();

  select coalesce(array_agg(h), '{}'::uuid[])
    into v_present
    from unnest(v_holders) as h
   where h = any (v_on_duty);

  if array_length(v_present, 1) is null then
    return v_holders;
  end if;
  return v_present;
end;
$$;

comment on function public.responders_with_permission(text) is
  'On-duty staff holding a permission; every holder when nobody able is rostered.';

-- ---------------------------------------------------------------------------
-- 4. Critical observations.
--
--    `enter_progress_note` is the permission that separates staff who can
--    respond to a deteriorating patient (doctor, surgeon, anesthetist, nurse)
--    from staff who cannot (pharmacist, lab and radiology technicians). It is
--    a better proxy for "can act on this" than any role list, and it keeps
--    working when roles are edited at runtime, which this deployment allows.
-- ---------------------------------------------------------------------------
create or replace function public.notify_on_critical_vital()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient text;
begin
  if not new.is_critical then
    return new;
  end if;

  -- Already announced when it was first recorded. Correcting an unrelated
  -- field on a reading that was critical all along is not a new event.
  if tg_op = 'UPDATE' and coalesce(old.is_critical, false) then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;

  perform public.notify_users(
    p_recipients    => public.responders_with_permission('enter_progress_note'),
    p_category      => 'critical_vital',
    p_severity      => 'critical',
    p_title         => 'Critical observation: ' || coalesce(v_patient, 'a patient'),
    p_body          => coalesce(
                         new.critical_summary,
                         'A recorded observation is outside critical limits.'
                       ),
    -- The reading itself. A patient who breaches again an hour later is a new
    -- row and therefore a new alert, which is the intent - a second critical
    -- reading is a second event, not a repeat of the first.
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'vitals',
    p_source_id     => new.id,
    p_action_route  => '/encounter-details?encounterId=' || new.encounter_id::text
  );

  return new;
end;
$$;

drop trigger if exists vitals_notify_critical on public.vitals;
create trigger vitals_notify_critical
  after insert or update of is_critical, critical_summary on public.vitals
  for each row
  execute function public.notify_on_critical_vital();

-- ---------------------------------------------------------------------------
-- 5. Surgery reaching the theatre list.
--
--    Separate from notify_on_action_lifecycle() rather than folded into it:
--    the lab function early-returns on anything that is not a specimen or an
--    image, and widening it to a third category would turn a readable function
--    into a dispatch table. Two triggers on one table is the cheaper shape.
-- ---------------------------------------------------------------------------
create or replace function public.notify_on_surgery_scheduled()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient text;
  v_status  text;
  v_stage   text;
begin
  if new.category <> 'surgery' then
    return new;
  end if;

  v_status := lower(coalesce(new.status, ''));

  if tg_op = 'INSERT' then
    v_stage := 'requested';
  elsif v_status = 'scheduled' and lower(coalesce(old.status, '')) <> 'scheduled' then
    v_stage := 'scheduled';
  else
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;

  perform public.notify_users(
    p_recipients    => public.responders_with_permission('access_ot_portal'),
    p_category      => 'surgery_' || v_stage,
    p_severity      => case
                         when new.priority in ('stat', 'emergency') then 'critical'
                         when new.priority = 'urgent' then 'warning'
                         else 'info'
                       end,
    p_title         => case v_stage
                         when 'requested' then 'Surgery requested: '
                         else 'Surgery scheduled: '
                       end || new.title,
    p_body          => coalesce(v_patient, 'A patient') || ' - '
                       || new.priority::text || ' priority.',
    p_dedupe_suffix => v_stage || ':' || new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'actions',
    p_source_id     => new.id,
    p_action_route  => '/ot-portal'
  );

  return new;
end;
$$;

drop trigger if exists actions_notify_surgery on public.actions;
create trigger actions_notify_surgery
  after insert or update of status on public.actions
  for each row
  execute function public.notify_on_surgery_scheduled();

-- ---------------------------------------------------------------------------
-- 6. Immediate triage.
--
--    Deliberately 'warning' and not 'critical', even though the triage
--    category is the most urgent one. Critical severity raises a blocking
--    acknowledgement in the app, and that is the right weight for a measured
--    value already outside safe limits on a patient in our care. A patient
--    triaged immediate is one the ER team is standing in front of; making
--    every arrival interrupt every clinician's screen would train people to
--    dismiss the interruption, which is how a blocking alert stops working.
-- ---------------------------------------------------------------------------
create or replace function public.notify_on_immediate_triage()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient text;
begin
  if new.triage_level is distinct from 'immediate'::public.er_triage_level then
    return new;
  end if;

  if tg_op = 'UPDATE'
     and old.triage_level is not distinct from 'immediate'::public.er_triage_level then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;

  perform public.notify_users(
    p_recipients    => public.responders_with_permission('access_er_portal'),
    p_category      => 'triage_immediate',
    p_severity      => 'warning',
    p_title         => 'Immediate triage: ' || coalesce(v_patient, 'a patient'),
    p_body          => 'Triaged immediate in the emergency department.',
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.id,
    p_source_table  => 'encounters',
    p_source_id     => new.id,
    p_action_route  => '/er-portal?encounterId=' || new.id::text
  );

  return new;
end;
$$;

drop trigger if exists encounters_notify_triage on public.encounters;
create trigger encounters_notify_triage
  after insert or update of triage_level on public.encounters
  for each row
  execute function public.notify_on_immediate_triage();

-- As in phase 1: none of these functions raises. A notification must never be
-- the reason an observation, a surgery request or a triage decision fails to
-- save.
