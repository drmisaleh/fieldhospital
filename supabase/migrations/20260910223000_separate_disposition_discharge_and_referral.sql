-- Migration: separate_disposition_discharge_and_referral
-- Cleanly separates clinical disposition decisions from discharge execution and external referrals.

-- 1. Create the new encounter_disposition enum
create type public.encounter_disposition as enum (
  'dischargeHome',
  'inpatientAdmission',
  'internalTransfer',
  'referToHospital',
  'scheduleOpd',
  'leftAgainstMedicalAdvice',
  'deceased'
);

-- 2. Add disposition and discharged_by_id columns to encounters
alter table public.encounters
  add column disposition public.encounter_disposition,
  add column discharged_by_id text;

-- 3. Migrate existing data from discharge_type to disposition
update public.encounters
set disposition = case
  when discharge_type = 'proceededToAdmission' then 'inpatientAdmission'::public.encounter_disposition
  when discharge_type = 'scheduledAdmission' then 'inpatientAdmission'::public.encounter_disposition
  when discharge_type = 'dischargeHome' then 'dischargeHome'::public.encounter_disposition
  when discharge_type = 'referToHospital' then 'referToHospital'::public.encounter_disposition
  when discharge_type = 'scheduleOpd' then 'scheduleOpd'::public.encounter_disposition
  else null
end
where discharge_type is not null;

-- 4. Drop the legacy discharge_type column and enum
alter table public.encounters drop column discharge_type;
drop type public.discharge_type;

-- 5. Create an index on the new disposition column for portal and report querying
create index encounters_disposition_idx on public.encounters (disposition);
