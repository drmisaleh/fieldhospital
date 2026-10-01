-- Migration: 20261024100000_opening_a_chart_is_a_permission.sql
-- Description: Opening the Patient Directory, and opening a patient's chart,
-- are permissions.
--
-- Until now any signed-in user could browse the register of every patient
-- the hospital has seen and open any of their charts. A laboratory technician
-- working a request queue could step from a tube's label into the patient's
-- whole record, notes and all, and nothing on the roles screen could say no.
--
--   - access_patient_directory gates the Patient Directory: the register,
--     its search, and the same search in the command palette.
--   - view_patient_chart gates every location that opens a patient's record:
--     the patient chart, the timeline, and every encounter view. The client
--     asks it once, at the workspace shell, of any location that names a
--     patient or an encounter.
--
-- WHO HOLDS THEM
--
-- Granted by what a role already does rather than by name, so a facility's
-- own roles are carried along with the seeded ones: admin, and every role
-- holding a permission that only makes sense with a patient in front of you
-- -- intake, nursing, prescribing, dispensing, notes, the clinical portals,
-- the therapies. On the seed that is everybody except labTech and xrayTech,
-- who work from the request in front of them and lose the chart here. That
-- is the change this migration exists to make; a facility that wants its
-- technicians in the chart can grant it back on the roles screen.
--
-- WHAT IS NOT TOUCHED
--
-- No policy is edited. Patient and encounter rows stay readable to any
-- active user, as they were: the lab, radiology and pharmacy queues show the
-- patient a request belongs to, and refusing those rows would blank the
-- queues rather than close the chart. Like the access_*_portal permissions,
-- these two decide which screens open, not which rows exist.
--
-- DATABASE IMPACT
--   roles           admin and patient-facing roles gain both codes
--   schema / RLS    no change
--   data migration  idempotent grant, re-runnable

-- ---------------------------------------------------------------------------
-- 1. Grant
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(
    permissions || array['access_patient_directory', 'view_patient_chart']
  ) as code
),
updated_at = now()
where id = 'admin'
   or permissions && array[
        'create_encounter',
        'edit_encounter',
        'close_encounter',
        'triage_patient',
        'record_vitals',
        'nursing_care_plans',
        'enter_progress_note',
        'add_diagnosis',
        'create_clinical_plan',
        'prescribe_medication',
        'administer_medication',
        'dispense_medication',
        'verify_medication_order',
        'access_er_portal',
        'access_opd_portal',
        'access_inpatient_portal',
        'access_ot_portal',
        'access_physio_portal',
        'access_mhpss_portal',
        'record_physio_session',
        'record_mhpss_session'
      ]::text[];

-- ---------------------------------------------------------------------------
-- 2. Assertion
--
-- Fail rather than deploy a hospital where nobody can open a chart.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from public.roles
     where id = 'admin'
       and permissions @> array['access_patient_directory', 'view_patient_chart']
  ) then
    raise exception 'admin does not hold the chart permissions; nobody could grant them back.';
  end if;
end $$;
