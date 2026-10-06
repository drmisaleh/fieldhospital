-- A child's vaccinations are recorded, so the doses still due can be seen.
--
-- Epic's Health Maintenance lists what a patient is due for at every visit.
-- Here nothing recorded a vaccination: a child seen in the clinic at ten
-- weeks was not known to have missed the six-week doses. immunisations
-- keeps each dose given here, or reported from the child's card, by vaccine
-- and dose number (0 is a birth dose: OPV 0, hepatitis B at birth). The
-- schedule the app checks them against is the WHO EPI baseline, carried in
-- the app (lib/data/models/immunisation.dart), not here.
--
-- Chart data like the antenatal record: read with view_patient_chart,
-- recorded by whoever records vitals or writes notes, deleted only with
-- delete_records. One row per patient, vaccine and dose.

create table if not exists public.immunisations (
  id               uuid primary key default gen_random_uuid(),
  patient_id       uuid not null references public.patients (id) on delete cascade,
  encounter_id     uuid references public.encounters (id) on delete set null,
  vaccine          text not null check (btrim(vaccine) <> ''),
  dose             integer not null default 1 check (dose >= 0),
  given_on         date not null,
  source           text not null default 'given' check (source in ('given', 'reported')),
  batch            text,
  notes            text,
  recorded_by_id   uuid default auth.uid(),
  recorded_by_name text,
  created_at       timestamptz not null default now(),
  constraint immunisations_given_on_not_future check (given_on <= (now() + interval '1 day')::date)
);

comment on table public.immunisations is
  'Vaccine doses a patient has had: given here, or reported from their card. Dose 0 is a birth dose.';

create unique index if not exists immunisations_patient_vaccine_dose_key
  on public.immunisations (patient_id, vaccine, dose);
create index if not exists immunisations_patient_idx on public.immunisations (patient_id);

alter table public.immunisations enable row level security;

drop policy if exists immunisations_select on public.immunisations;
create policy immunisations_select on public.immunisations
  for select using (public.is_active_user() and public.has_permission('view_patient_chart'));
drop policy if exists immunisations_insert on public.immunisations;
create policy immunisations_insert on public.immunisations
  for insert with check (public.has_permission('record_vitals') or public.has_permission('enter_progress_note'));
drop policy if exists immunisations_update on public.immunisations;
create policy immunisations_update on public.immunisations
  for update using (public.has_permission('record_vitals') or public.has_permission('enter_progress_note'));
drop policy if exists immunisations_delete on public.immunisations;
create policy immunisations_delete on public.immunisations
  for delete using (public.has_permission('delete_records'));

grant select, insert, update, delete on public.immunisations to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.immunisations;
exception when duplicate_object then
  null;
end $$;
