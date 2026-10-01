-- Migration: 20261030100000_the_blood_bank_sees_current_encounters.sql
-- Description: The blood bank reads the encounters patients are in now, so
-- it can identify whom it is issuing to.
--
-- 20261029100000 let the blood bank read every patient - it issues to anyone,
-- a casualty with nothing ordered included - but no encounter it had no lab
-- order on. That left its patient picker with names and dates of birth and
-- nothing else. Positive identification before a transfusion is name, date
-- of birth and hospital number together, and the hospital number here is the
-- ICRC ID, which lives on the encounter; so does the ward and bed the unit is
-- going to.
--
-- So access_blood_bank now also reads open encounters: those not yet
-- discharged. A discharged visit, and its triage and injury record, is not
-- needed to hand blood to someone in a bed today, and stays with the chart.
--
-- DATABASE IMPACT
--   RLS            encounters_select gains a blood bank branch
--   schema / data  no change

alter policy encounters_select on public.encounters
  using (
    public.is_active_user()
    and (
      (select public.has_permission('view_patient_chart'))
      or ((select public.has_permission('access_blood_bank'))
          and discharge_date_time is null)
      or exists (select 1 from public.actions a where a.encounter_id = encounters.id)
      or exists (select 1 from public.medication_orders m where m.encounter_id = encounters.id)
      or exists (select 1 from public.physio_episodes e where e.patient_id = encounters.patient_id)
      or exists (select 1 from public.mhpss_episodes e where e.patient_id = encounters.patient_id)
    )
  );

comment on policy encounters_select on public.encounters is
  'With the chart; the blood bank, for encounters still open; or a '
  'department with its own order on the encounter or episode for its patient.';

do $$
begin
  if not exists (
    select 1 from pg_policies
     where schemaname = 'public' and tablename = 'encounters'
       and policyname = 'encounters_select'
       and qual like '%view_patient_chart%'
       and qual like '%access_blood_bank%'
       and qual like '%discharge_date_time IS NULL%'
  ) then
    raise exception 'encounters_select is not the policy this migration meant to write.';
  end if;
end $$;
