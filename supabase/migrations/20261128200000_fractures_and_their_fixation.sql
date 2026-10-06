-- Migration: 20261128200000_fractures_and_their_fixation.sql
-- Description: Orthopaedics - a fracture, what holds it, and the checks it
-- needs - as a built-in clinical module.
--
-- 1. A fracture had nowhere to live but a note.
--
--    In a war-surgery hospital the orthopaedic ward is mostly limbs held in
--    external fixators, traction and backslabs, and the work that keeps them
--    is repetitive and time-bound: pin sites cleaned every day, a fresh cast
--    or a limb in traction checked for circulation every hour or two, weight
--    bearing advanced as it heals. None of that could be listed, charted or
--    seen overdue while it lived in free text.
--
-- 2. Three tables, patient-scoped like the stump pathway.
--
--    fractures             one bone, its side and segment, open or closed
--                          (with its Gustilo grade), how it happened, where
--                          it stands, how much weight the patient may put
--                          through it, and how often its neurovascular
--                          checks fall due. A patient with a blast injury
--                          has several open at once.
--    fracture_fixations    what holds it: a backslab, a cast, traction, an
--                          external fixator, a plate or a nail. Removed, not
--                          deleted, so the history reads in order. A pinned
--                          device says how often its pin sites are cared for.
--    fracture_observations what was found: a neurovascular check, pin-site
--                          care, or a cast check. One table, a column per
--                          finding, a kind that says which apply.
--
--    patient_id on every row, so merge_mci_patient's sweep of patient_id
--    columns (20260924120000) moves them without being told.
--
-- 3. The page is code: the module is seeded built-in.
--
--    'orthopaedics' joins clinical_modules as a built-in row, its tab at
--    /encounters/:id/ortho, so 'ortho' joins the keys a composed module may
--    not take.
--
-- DATABASE IMPACT
--   table  fractures, fracture_fixations, fracture_observations   new;
--          chart data: read with view_patient_chart, written with
--          record_vitals or enter_progress_note, deleted with delete_records
--   func   fractures_guard   new; trigger; updated_at, gustilo only when
--          open, a united or amputated fracture is closed
--   func   fracture_fixations_guard   new; trigger; updated_at, removal
--          after application, traction weight only on traction
--   data   clinical_modules: 'orthopaedics' seeded built-in
--   check  clinical_modules_key_not_a_route gains 'ortho'
--   realtime  the three tables join supabase_realtime
--   breaking  none

-- ---------------------------------------------------------------------------
-- 1. fractures
-- ---------------------------------------------------------------------------
create table if not exists public.fractures (
  id                        uuid primary key default gen_random_uuid(),
  patient_id                uuid not null references public.patients (id),
  encounter_id              uuid references public.encounters (id),
  bone                      text not null
                            check (bone in (
                              'clavicle', 'scapula', 'humerus', 'radius', 'ulna',
                              'wrist', 'hand', 'pelvis', 'acetabulum', 'femur',
                              'patella', 'tibia', 'fibula', 'ankle', 'foot',
                              'spine', 'ribs', 'other')),
  segment                   text
                            check (segment is null or segment in (
                              'proximal', 'shaft', 'distal', 'intraArticular')),
  side                      text not null default 'na'
                            check (side in ('na', 'left', 'right')),
  is_open                   boolean not null default false,
  gustilo_grade             text
                            check (gustilo_grade is null or gustilo_grade in (
                              'I', 'II', 'IIIA', 'IIIB', 'IIIC')),
  mechanism                 text
                            check (mechanism is null or mechanism in (
                              'gunshot', 'blast', 'fall', 'roadTraffic',
                              'crush', 'other')),
  injured_on                date,
  status                    text not null default 'acute'
                            check (status in (
                              'acute', 'stabilised', 'healing', 'united',
                              'delayedUnion', 'nonUnion', 'malunion', 'amputated')),
  weight_bearing            text not null default 'nonWeightBearing'
                            check (weight_bearing in (
                              'nonWeightBearing', 'touchToe', 'partial',
                              'asTolerated', 'full')),
  -- How often the limb's circulation, sensation and movement are checked;
  -- null when nobody has asked for checks.
  neurovascular_every_hours int
                            check (neurovascular_every_hours is null
                                   or neurovascular_every_hours between 1 and 168),
  notes                     text,
  created_by                uuid default auth.uid(),
  created_at                timestamptz not null default now(),
  updated_at                timestamptz,
  ended_at                  timestamptz,
  history                   jsonb not null default '[]'::jsonb
);

create index if not exists fractures_patient_idx
  on public.fractures (patient_id);
create index if not exists fractures_open_idx
  on public.fractures (patient_id) where ended_at is null;

comment on table public.fractures is
  'One fractured bone and its course. Patient-scoped; several may be open '
  'at once. Closed (ended_at) when it unites or the limb is amputated.';

-- ---------------------------------------------------------------------------
-- 2. fracture_fixations
-- ---------------------------------------------------------------------------
create table if not exists public.fracture_fixations (
  id                      uuid primary key default gen_random_uuid(),
  fracture_id             uuid not null references public.fractures (id) on delete cascade,
  patient_id              uuid not null references public.patients (id),
  encounter_id            uuid references public.encounters (id),
  method                  text not null
                          check (method in (
                            'backslab', 'cast', 'splint', 'skinTraction',
                            'skeletalTraction', 'externalFixator', 'plate',
                            'intramedullaryNail', 'kWires', 'other')),
  applied_at              timestamptz not null default now(),
  removed_at              timestamptz,
  traction_kg             numeric
                          check (traction_kg is null or (traction_kg > 0 and traction_kg <= 30)),
  pin_count               int check (pin_count is null or pin_count between 1 and 30),
  pin_care_every_hours    int check (pin_care_every_hours is null
                                     or pin_care_every_hours between 1 and 168),
  notes                   text,
  applied_by              uuid default auth.uid(),
  applied_by_name         text,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz
);

create index if not exists fracture_fixations_fracture_idx
  on public.fracture_fixations (fracture_id, applied_at);
create index if not exists fracture_fixations_patient_idx
  on public.fracture_fixations (patient_id);

comment on column public.fracture_fixations.pin_care_every_hours is
  'For a device with pins through the skin (external fixator, skeletal '
  'traction, K-wires): how often the pin sites are cleaned and graded.';

-- ---------------------------------------------------------------------------
-- 3. fracture_observations
-- ---------------------------------------------------------------------------
create table if not exists public.fracture_observations (
  id                       uuid primary key default gen_random_uuid(),
  fracture_id              uuid not null references public.fractures (id) on delete cascade,
  fixation_id              uuid references public.fracture_fixations (id) on delete set null,
  patient_id               uuid not null references public.patients (id),
  encounter_id             uuid references public.encounters (id),
  kind                     text not null
                           check (kind in ('neurovascular', 'pinSite', 'castCheck')),
  observed_at              timestamptz not null default now(),

  -- neurovascular
  colour                   text check (colour is null or colour in ('pink', 'pale', 'dusky', 'cyanosed')),
  warmth                   text check (warmth is null or warmth in ('warm', 'cool', 'cold')),
  capillary_refill_seconds numeric check (capillary_refill_seconds is null
                                          or capillary_refill_seconds between 0 and 20),
  pulse                    text check (pulse is null or pulse in ('present', 'weak', 'doppler', 'absent')),
  sensation                text check (sensation is null or sensation in ('normal', 'reduced', 'absent')),
  movement                 text check (movement is null or movement in ('normal', 'reduced', 'absent')),
  pain_score               int check (pain_score is null or pain_score between 0 and 10),
  swelling                 text check (swelling is null or swelling in ('none', 'mild', 'moderate', 'severe')),
  pain_on_passive_stretch  boolean,

  -- pin-site care (Checketts-Otterburn grade 0-6)
  pin_site_grade           int check (pin_site_grade is null or pin_site_grade between 0 and 6),
  discharge                text check (discharge is null or discharge in ('none', 'serous', 'purulent')),

  -- cast check
  cast_condition           text check (cast_condition is null or cast_condition in (
                             'intact', 'tight', 'loose', 'soiled', 'cracked')),

  notes                    text,
  recorded_by              uuid default auth.uid(),
  recorded_by_name         text,
  created_at               timestamptz not null default now(),

  -- A pin-site record names its device; the others may.
  constraint fracture_observations_pin_site_device
    check (kind <> 'pinSite' or fixation_id is not null)
);

create index if not exists fracture_observations_fracture_idx
  on public.fracture_observations (fracture_id, observed_at);
create index if not exists fracture_observations_patient_idx
  on public.fracture_observations (patient_id);

comment on column public.fracture_observations.pain_on_passive_stretch is
  'Pain out of proportion on passively stretching the muscles of the '
  'compartment: the earliest reliable sign of compartment syndrome.';

-- ---------------------------------------------------------------------------
-- 4. Guards
-- ---------------------------------------------------------------------------
create or replace function public.fractures_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if not new.is_open then
    new.gustilo_grade := null;
  end if;
  if tg_op = 'UPDATE' then
    new.updated_at := now();
  end if;
  -- United or amputated is the end of this fracture's course; anything else
  -- reopens it (a union that turns out not to be one).
  if new.status in ('united', 'amputated') then
    new.ended_at := coalesce(new.ended_at, now());
  else
    new.ended_at := null;
  end if;
  return new;
end;
$$;

drop trigger if exists fractures_guard on public.fractures;
create trigger fractures_guard
  before insert or update on public.fractures
  for each row execute function public.fractures_guard();

create or replace function public.fracture_fixations_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.removed_at is not null and new.removed_at < new.applied_at then
    raise exception 'A fixation cannot come off before it went on.'
      using errcode = '22023';
  end if;
  if new.method not in ('skinTraction', 'skeletalTraction') then
    new.traction_kg := null;
  end if;
  if tg_op = 'UPDATE' then
    new.updated_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists fracture_fixations_guard on public.fracture_fixations;
create trigger fracture_fixations_guard
  before insert or update on public.fracture_fixations
  for each row execute function public.fracture_fixations_guard();

-- ---------------------------------------------------------------------------
-- 5. RLS: chart data, as the stump pathway is since 20261028100000
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['fractures', 'fracture_fixations', 'fracture_observations'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I_select on public.%I', t, t);
    execute format(
      'create policy %I_select on public.%I for select using '
      '(public.is_active_user() and public.has_permission(''view_patient_chart''))', t, t);
    execute format('drop policy if exists %I_insert on public.%I', t, t);
    execute format(
      'create policy %I_insert on public.%I for insert with check ('
      '  public.has_permission(''record_vitals'') or public.has_permission(''enter_progress_note''))', t, t);
    execute format('drop policy if exists %I_update on public.%I', t, t);
    execute format(
      'create policy %I_update on public.%I for update using ('
      '  public.has_permission(''record_vitals'') or public.has_permission(''enter_progress_note''))', t, t);
    execute format('drop policy if exists %I_delete on public.%I', t, t);
    execute format(
      'create policy %I_delete on public.%I for delete using (public.has_permission(''delete_records''))', t, t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 6. Realtime: the ward wants a due pin site the moment it is due
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    return;
  end if;
  foreach t in array array['fractures', 'fracture_fixations', 'fracture_observations'] loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 7. The module
-- ---------------------------------------------------------------------------
alter table public.clinical_modules
  drop constraint if exists clinical_modules_key_not_a_route;
alter table public.clinical_modules
  add constraint clinical_modules_key_not_a_route check (key <> all (array[
    'overview', 'timeline', 'notes', 'charts', 'medications', 'diagnoses',
    'orders', 'disposition', 'stoma', 'stump', 'physio', 'ortho',
    'vital', 'anthropometric', 'plan', 'order', 'module', 'new'
  ]));

insert into public.clinical_modules
  (key, name, description, icon, color, services, genders, is_built_in, sort_order)
values
  ('orthopaedics', 'Orthopaedics',
   'Fractures, their fixation, pin-site care and neurovascular checks',
   'bone', '#2563EB', array['er', 'opd', 'admission'], '{}', true, 90)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 8. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from public.clinical_modules
                  where key = 'orthopaedics' and is_built_in) then
    raise exception 'The orthopaedics module was not seeded.';
  end if;
end $$;
