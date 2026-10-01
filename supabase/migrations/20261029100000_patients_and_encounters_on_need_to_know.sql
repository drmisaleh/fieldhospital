-- Migration: 20261029100000_patients_and_encounters_on_need_to_know.sql
-- Description: Patients and encounters are read with the chart or the
-- register, or by a department with something of its own on them.
--
-- The last two tables any active user could read in full. They could not
-- simply follow the chart (20261025100000-20261028100000), because the bench
-- works from them: a lab request is useless without the name, age and sex of
-- the patient it belongs to, and the pharmacy's queue is grouped by ward and
-- bed.
--
-- Hiding columns instead was considered and does not work here: Postgres
-- column privileges belong to a database role, and every signed-in user is
-- the same role, so a column hidden from the laboratory is hidden from the
-- doctor too. What the bench is denied is rows - every patient it has no
-- business with - not fields of the patients it does.
--
-- A patient is read with:
--   view_patient_chart, or access_patient_directory (the register itself)
--   access_blood_bank: blood is issued to whoever needs it, including a
--     casualty who arrived a minute ago and has nothing ordered yet
--   or by a department holding something of its own on that patient: an
--     order (actions), a medication order, a physiotherapy or MHPSS episode
--
-- An encounter is read with view_patient_chart, or by a department holding
-- an order or a medication order on that encounter, or a physiotherapy or
-- MHPSS episode for its patient (the caseload shows the current ward and bed,
-- which is not always the encounter the episode was opened in).
--
-- "Something of its own" needs no list of departments here: each subquery
-- runs under the caller's own row-level security on that table
-- (20261026100000-20261028100000), so a laboratory technician's subquery on
-- actions sees laboratory orders and nothing else. Every subquery is served
-- by an index on patient_id or encounter_id.
--
-- What the bench still sees of those rows: the patient record carries a
-- legacy free-text allergies field and the encounter its triage level and
-- injury map. Those are the patients the bench is working on, and the rest
-- of their chart stays closed.
--
-- Nothing else depends on reading these: no other policy reads them, no view
-- does, and of the invoker functions that do, two are clinical write guards
-- and the third, evaluate_lab_flag, reads the age and sex of a patient the
-- laboratory can see by its lab order. The bench portals only open existing
-- requests; new ones are raised from the chart.
--
-- DATABASE IMPACT
--   RLS            patients_select, encounters_select narrowed
--   schema / data  no change
--   breaking       roles without view_patient_chart see only the patients
--                  and encounters their department has a record on

-- ---------------------------------------------------------------------------
-- 1. Patients
-- ---------------------------------------------------------------------------
alter policy patients_select on public.patients
  using (
    public.is_active_user()
    and (
      (select public.has_permission('view_patient_chart'))
      or (select public.has_permission('access_patient_directory'))
      or (select public.has_permission('access_blood_bank'))
      or exists (select 1 from public.actions a where a.patient_id = patients.id)
      or exists (select 1 from public.medication_orders m where m.patient_id = patients.id)
      or exists (select 1 from public.physio_episodes e where e.patient_id = patients.id)
      or exists (select 1 from public.mhpss_episodes e where e.patient_id = patients.id)
    )
  );

comment on policy patients_select on public.patients is
  'With the chart or the register; the blood bank, which issues to anyone; '
  'or a department with its own order or episode on the patient.';

-- ---------------------------------------------------------------------------
-- 2. Encounters
-- ---------------------------------------------------------------------------
alter policy encounters_select on public.encounters
  using (
    public.is_active_user()
    and (
      (select public.has_permission('view_patient_chart'))
      or exists (select 1 from public.actions a where a.encounter_id = encounters.id)
      or exists (select 1 from public.medication_orders m where m.encounter_id = encounters.id)
      or exists (select 1 from public.physio_episodes e where e.patient_id = encounters.patient_id)
      or exists (select 1 from public.mhpss_episodes e where e.patient_id = encounters.patient_id)
    )
  );

comment on policy encounters_select on public.encounters is
  'With the chart, or a department with its own order on the encounter or '
  'episode for its patient.';

-- ---------------------------------------------------------------------------
-- 3. Assertion
-- ---------------------------------------------------------------------------
do $$
declare
  v_open text;
begin
  select string_agg(tablename || '.' || policyname, ', ') into v_open
    from pg_policies
   where schemaname = 'public'
     and tablename in ('patients', 'encounters')
     and cmd in ('SELECT', 'ALL')
     and qual not like '%view_patient_chart%';
  if v_open is not null then
    raise exception 'Still readable by every active user: %', v_open;
  end if;
end $$;
