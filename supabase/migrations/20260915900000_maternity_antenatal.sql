-- Migration: 20260915900000_maternity_antenatal.sql
-- Description: Maternity clinical records, part 3 — antenatal visits.
--
--   - antenatal_visits: one row per antenatal contact of a pregnancy, on the
--     encounter it happened in: maternal weight, blood pressure and oedema;
--     fundal height, fetal heart, presentation and movements; urine,
--     haemoglobin and HIV/syphilis/malaria results; prevention given
--     (tetanus toxoid, IPTp, iron/folate, deworming); danger signs, advice
--     and the next visit date.
--   - The patient is always the pregnancy's, and only an active pregnancy
--     takes new visits.
--   - Writes follow the pregnancy/labour permissions.

create table if not exists public.antenatal_visits (
  id                uuid primary key default gen_random_uuid(),
  pregnancy_id      uuid not null references public.pregnancies (id) on delete cascade,
  encounter_id      uuid not null references public.encounters (id),
  patient_id        uuid not null references public.patients (id),
  visited_at        timestamptz not null default now(),
  weight_kg         numeric(5, 1) check (weight_kg between 20 and 250),
  systolic          int check (systolic between 40 and 300),
  diastolic         int check (diastolic between 20 and 200),
  fundal_height_cm  numeric(4, 1) check (fundal_height_cm between 5 and 50),
  fetal_heart_rate  int check (fetal_heart_rate between 40 and 250),
  presentation      text check (presentation in ('cephalic', 'breech', 'transverse', 'oblique', 'unknown')),
  fetal_movements   text check (fetal_movements in ('present', 'reduced', 'absent')),
  oedema            text check (oedema in ('none', 'mild', 'severe')),
  urine_protein     text,
  urine_glucose     text,
  haemoglobin       numeric(4, 1) check (haemoglobin between 2 and 25),
  hiv_result        text check (hiv_result in ('negative', 'positive', 'not_done')),
  syphilis_result   text check (syphilis_result in ('negative', 'positive', 'not_done')),
  malaria_result    text check (malaria_result in ('negative', 'positive', 'not_done')),
  tt_dose           int check (tt_dose between 0 and 5),
  ipt_dose          int check (ipt_dose between 0 and 6),
  iron_folate       boolean,
  deworming         boolean,
  danger_signs      text[] not null default '{}',
  advice            text,
  next_visit_on     date,
  notes             text,
  recorded_by       uuid default auth.uid(),
  recorded_by_name  text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz,

  constraint antenatal_visits_bp_pair check ((systolic is null) = (diastolic is null))
);

create index if not exists antenatal_visits_patient_idx on public.antenatal_visits (patient_id);
create index if not exists antenatal_visits_pregnancy_idx on public.antenatal_visits (pregnancy_id, visited_at);

create or replace function public.antenatal_visits_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_patient uuid;
  v_status  text;
begin
  select patient_id, status into v_patient, v_status
    from public.pregnancies where id = new.pregnancy_id;
  -- The patient is always the pregnancy's; whatever the client sent is ignored.
  new.patient_id := v_patient;
  if tg_op = 'INSERT' then
    if v_status is distinct from 'active' then
      raise exception 'Antenatal visits can only be recorded for an active pregnancy.'
        using errcode = 'P0001';
    end if;
  else
    new.updated_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists antenatal_visits_guard on public.antenatal_visits;
create trigger antenatal_visits_guard
  before insert or update on public.antenatal_visits
  for each row execute function public.antenatal_visits_guard();

alter table public.antenatal_visits enable row level security;

drop policy if exists antenatal_visits_select on public.antenatal_visits;
create policy antenatal_visits_select on public.antenatal_visits
  for select using (public.is_active_user());
drop policy if exists antenatal_visits_insert on public.antenatal_visits;
create policy antenatal_visits_insert on public.antenatal_visits
  for insert with check (public.has_permission('record_vitals') or public.has_permission('enter_progress_note'));
drop policy if exists antenatal_visits_update on public.antenatal_visits;
create policy antenatal_visits_update on public.antenatal_visits
  for update using (public.has_permission('record_vitals') or public.has_permission('enter_progress_note'));
drop policy if exists antenatal_visits_delete on public.antenatal_visits;
create policy antenatal_visits_delete on public.antenatal_visits
  for delete using (public.has_permission('delete_records'));

do $$
begin
  alter publication supabase_realtime add table public.antenatal_visits;
exception when duplicate_object then
  null;
end $$;
