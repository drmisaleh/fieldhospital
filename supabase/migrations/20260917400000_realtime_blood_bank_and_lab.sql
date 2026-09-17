-- Migration: 20260917400000_realtime_blood_bank_and_lab.sql
-- Description: Enable Supabase Realtime (postgres_changes) and full replica identity
-- for blood bank tables and lab actions/encounters/patients.

-- 1. Full replica identity so CDC emits complete row data for updates and deletes
-- (critical for filtered streams like actions.eq('category', 'laboratory') on deletes/updates).
alter table public.blood_units replica identity full;
alter table public.blood_donors replica identity full;
alter table public.blood_donations replica identity full;
alter table public.blood_crossmatches replica identity full;
alter table public.patient_blood_groups replica identity full;
alter table public.blood_unit_events replica identity full;
alter table public.blood_mtp_activations replica identity full;

alter table public.actions replica identity full;
alter table public.encounters replica identity full;
alter table public.patients replica identity full;

-- 2. Add blood bank tables to supabase_realtime publication idempotently
do $$
declare
  t text;
begin
  for t in select unnest(array[
    'blood_units',
    'blood_donors',
    'blood_donations',
    'blood_crossmatches',
    'patient_blood_groups',
    'blood_unit_events',
    'blood_mtp_activations'
  ])
  loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
exception when undefined_object then
  raise notice 'No supabase_realtime publication found; skipping realtime publication addition.';
end $$;
