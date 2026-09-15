-- Migration: 20260915700000_maternity_labour.sql
-- Description: Maternity clinical records, part 1 — the pregnancy and the
-- labour partograph (WHO modified partograph).
--
--   - service_lines.uses_maternity_records: a line (e.g. Maternity) whose
--     encounters show the maternity records. Configuration, not a name.
--   - pregnancies: one row per pregnancy of a female patient; it outlives
--     any single encounter (ER in labour, then the delivery admission).
--     At most one is active per patient. EDD is stored when known from
--     ultrasound or clinically; otherwise the app derives it from the LMP.
--   - labour_records: a labour managed on an encounter, for a pregnancy.
--     One open per pregnancy. patient_id is copied from the pregnancy so
--     realtime streams can filter on it. active_phase_at is kept by a
--     trigger: the time of the first observation at 4 cm or more, where the
--     partograph's alert line starts.
--   - partograph_observations: timed rows of what the partograph plots —
--     fetal heart rate, liquor, moulding, cervix, descent, contractions,
--     maternal pulse/BP/temperature, urine, oxytocin and drugs. Only an open
--     labour takes new observations.
--   - Delivery, newborn and antenatal records follow in later migrations.
--   - Writes follow the clinical documentation permissions: observations need
--     record_vitals; the pregnancy and labour records take record_vitals or
--     enter_progress_note; deletes need delete_records.

-- ---------------------------------------------------------------------------
-- 1. Service lines that use maternity records
-- ---------------------------------------------------------------------------
alter table public.service_lines
  add column if not exists uses_maternity_records boolean not null default false;

-- ---------------------------------------------------------------------------
-- 2. pregnancies
-- ---------------------------------------------------------------------------
create table if not exists public.pregnancies (
  id               uuid primary key default gen_random_uuid(),
  patient_id       uuid not null references public.patients (id),
  status           text not null default 'active'
                   check (status in ('active', 'delivered', 'ended')),
  lmp              date,
  edd              date,
  edd_source       text check (edd_source in ('lmp', 'ultrasound', 'clinical')),
  gravida          int check (gravida is null or gravida >= 1),
  para             int check (para is null or para >= 0),
  abortions        int check (abortions is null or abortions >= 0),
  living_children  int check (living_children is null or living_children >= 0),
  blood_group      text,
  rhesus           text check (rhesus in ('positive', 'negative')),
  risk_factors     text[] not null default '{}',
  notes            text,
  ended_at         timestamptz,
  created_by       uuid default auth.uid(),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz,

  constraint pregnancies_lmp_before_edd check (lmp is null or edd is null or lmp < edd)
);

create index if not exists pregnancies_patient_idx on public.pregnancies (patient_id);
create unique index if not exists pregnancies_one_active
  on public.pregnancies (patient_id) where status = 'active';

create or replace function public.pregnancies_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'INSERT' or new.patient_id is distinct from old.patient_id then
    if (select gender from public.patients where id = new.patient_id) is distinct from 'female' then
      raise exception 'A pregnancy can only be recorded for a female patient.'
        using errcode = 'P0001';
    end if;
  end if;
  if tg_op = 'UPDATE' then
    new.updated_at := now();
    if new.status <> 'active' and old.status = 'active' and new.ended_at is null then
      new.ended_at := now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists pregnancies_guard on public.pregnancies;
create trigger pregnancies_guard
  before insert or update on public.pregnancies
  for each row execute function public.pregnancies_guard();

-- ---------------------------------------------------------------------------
-- 3. labour_records
-- ---------------------------------------------------------------------------
create table if not exists public.labour_records (
  id                     uuid primary key default gen_random_uuid(),
  pregnancy_id           uuid not null references public.pregnancies (id) on delete cascade,
  encounter_id           uuid not null references public.encounters (id),
  patient_id             uuid not null references public.patients (id),
  status                 text not null default 'active'
                         check (status in ('active', 'delivered', 'transferred', 'ended')),
  active_phase_at        timestamptz,
  membranes_ruptured_at  timestamptz,
  notes                  text,
  created_by             uuid default auth.uid(),
  created_at             timestamptz not null default now(),
  updated_at             timestamptz
);

create index if not exists labour_records_patient_idx on public.labour_records (patient_id);
create index if not exists labour_records_encounter_idx on public.labour_records (encounter_id);
create unique index if not exists labour_records_one_open
  on public.labour_records (pregnancy_id) where status = 'active';

create or replace function public.labour_records_guard()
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
      raise exception 'Labour can only be recorded for an active pregnancy.'
        using errcode = 'P0001';
    end if;
  else
    new.updated_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists labour_records_guard on public.labour_records;
create trigger labour_records_guard
  before insert or update on public.labour_records
  for each row execute function public.labour_records_guard();

-- ---------------------------------------------------------------------------
-- 4. partograph_observations
-- ---------------------------------------------------------------------------
create table if not exists public.partograph_observations (
  id                     uuid primary key default gen_random_uuid(),
  labour_id              uuid not null references public.labour_records (id) on delete cascade,
  observed_at            timestamptz not null default now(),
  fetal_heart_rate       int check (fetal_heart_rate between 40 and 250),
  liquor                 text check (liquor in ('intact', 'clear', 'meconium', 'blood', 'absent')),
  moulding               int check (moulding between 0 and 3),
  cervix_cm              numeric(3, 1) check (cervix_cm between 0 and 10),
  descent_fifths         int check (descent_fifths between 0 and 5),
  contraction_count      int check (contraction_count between 0 and 10),
  contraction_seconds    int check (contraction_seconds between 1 and 300),
  maternal_pulse         int check (maternal_pulse between 20 and 250),
  systolic               int check (systolic between 40 and 300),
  diastolic              int check (diastolic between 20 and 200),
  temperature            numeric(4, 1) check (temperature between 30 and 45),
  urine_protein          text,
  urine_acetone          text,
  urine_volume_ml        int check (urine_volume_ml >= 0),
  oxytocin_units_per_l   numeric(5, 1) check (oxytocin_units_per_l >= 0),
  oxytocin_drops_per_min int check (oxytocin_drops_per_min >= 0),
  drugs_given            text,
  notes                  text,
  recorded_by            uuid default auth.uid(),
  recorded_by_name       text,
  created_at             timestamptz not null default now()
);

create index if not exists partograph_observations_labour_idx
  on public.partograph_observations (labour_id, observed_at);

-- Only an open labour takes new observations, and the first at 4 cm or more
-- marks the start of the active phase (where the alert line starts).
create or replace function public.partograph_observations_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'INSERT' and (select status from public.labour_records where id = new.labour_id)
                          is distinct from 'active' then
    raise exception 'This labour record is closed; no more observations can be added.'
      using errcode = 'P0001';
  end if;
  if new.cervix_cm is not null and new.cervix_cm >= 4 then
    update public.labour_records
       set active_phase_at = new.observed_at
     where id = new.labour_id
       and (active_phase_at is null or active_phase_at > new.observed_at);
  end if;
  return new;
end;
$$;

drop trigger if exists partograph_observations_guard on public.partograph_observations;
create trigger partograph_observations_guard
  before insert or update of cervix_cm, observed_at on public.partograph_observations
  for each row execute function public.partograph_observations_guard();

-- ---------------------------------------------------------------------------
-- 5. RLS
-- ---------------------------------------------------------------------------
alter table public.pregnancies enable row level security;
alter table public.labour_records enable row level security;
alter table public.partograph_observations enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['pregnancies', 'labour_records', 'partograph_observations'] loop
    execute format('drop policy if exists %I_select on public.%I', t, t);
    execute format('create policy %I_select on public.%I for select using (public.is_active_user())', t, t);
    execute format('drop policy if exists %I_delete on public.%I', t, t);
    execute format(
      'create policy %I_delete on public.%I for delete using (public.has_permission(''delete_records''))', t, t);
  end loop;

  foreach t in array array['pregnancies', 'labour_records'] loop
    execute format('drop policy if exists %I_insert on public.%I', t, t);
    execute format(
      'create policy %I_insert on public.%I for insert with check (
         public.has_permission(''record_vitals'') or public.has_permission(''enter_progress_note''))', t, t);
    execute format('drop policy if exists %I_update on public.%I', t, t);
    execute format(
      'create policy %I_update on public.%I for update using (
         public.has_permission(''record_vitals'') or public.has_permission(''enter_progress_note''))', t, t);
  end loop;
end $$;

drop policy if exists partograph_observations_insert on public.partograph_observations;
create policy partograph_observations_insert on public.partograph_observations
  for insert with check (public.has_permission('record_vitals'));
drop policy if exists partograph_observations_update on public.partograph_observations;
create policy partograph_observations_update on public.partograph_observations
  for update using (public.has_permission('record_vitals'));

-- ---------------------------------------------------------------------------
-- 6. Realtime: the partograph is watched live at the bedside.
-- ---------------------------------------------------------------------------
do $$
begin
  alter publication supabase_realtime add table
    public.pregnancies, public.labour_records, public.partograph_observations;
exception when duplicate_object then
  null;
end $$;
