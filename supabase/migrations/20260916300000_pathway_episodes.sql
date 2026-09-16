-- Migration: 20260916300000_pathway_episodes.sql
-- Description: Longitudinal pathways - a stoma and a residual limb get the
-- patient-scoped record a pregnancy already has.
--
-- A stoma closure is not a visit. The stoma is brought out at a laparotomy,
-- studied in an outpatient contrast study some weeks later, taken down at a
-- planned admission months after that, and followed to healing after. So is a
-- stump: the amputation, the dressing clinics, a revision, the prosthetic
-- fitting. None of that fits inside one encounter, and storing it on one
-- would lose the patient between visits - which is exactly the patient a
-- takedown list is meant to find.
--
-- pregnancies already works this way, so these copy it rather than invent
-- anything: patient-scoped, outliving every encounter, with timed observation
-- rows hanging off them the way partograph_observations hang off a labour.
--
--   - stoma_pathways / stump_pathways: the lifecycle, the anatomy, and the
--     encounters that opened and closed them.
--   - stoma_observations / stump_observations: what the flowsheets plot -
--     return of bowel function, and the stump shrinkage curve. patient_id is
--     copied down from the pathway so realtime streams can filter on it
--     without a join, as labour_records does.
--   - Deliberately NO "one open per patient" index of the kind pregnancies
--     has. A bilateral amputee has two stumps, and a patient can carry a
--     second stoma. That is not an edge case in a war-surgery hospital, and a
--     unique index would make the app unusable for exactly those patients.
--   - Lifecycle transitions are enforced here as well as in Dart. Dart greys
--     out the button; Postgres stops two clinicians on two devices racing
--     each other past a step.
--   - Stump revision is a cycle, not a ladder: a socket that exposes a bone
--     spur sends a patient from fitting back to revision, and a stump can
--     need revising years after rehabilitation. The transition table says so.

-- ---------------------------------------------------------------------------
-- 1. stoma_pathways
-- ---------------------------------------------------------------------------
create table if not exists public.stoma_pathways (
  id                     uuid primary key default gen_random_uuid(),
  patient_id             uuid not null references public.patients (id),
  status                 text not null default 'diverted'
                         check (status in ('diverted', 'awaitingContrastStudy',
                                           'readyForTakedown', 'reversed', 'closed')),
  stoma_type             text not null default 'colostomy'
                         check (stoma_type in ('colostomy', 'ileostomy', 'jejunostomy')),
  configuration          text not null default 'loop'
                         check (configuration in ('loop', 'endWithMucousFistula', 'end')),
  creation_date          date not null,
  creation_encounter_id  uuid references public.encounters (id),
  distal_loopogram_date  date,
  clearance_status       text not null default 'notDone'
                         check (clearance_status in ('notDone', 'pending', 'clear',
                                                     'strictured', 'leaking')),
  takedown_encounter_id  uuid references public.encounters (id),
  notes                  text,
  created_by             uuid default auth.uid(),
  created_at             timestamptz not null default now(),
  updated_at             timestamptz,
  ended_at               timestamptz,
  history                jsonb not null default '[]'::jsonb,

  constraint stoma_pathways_study_after_creation check (
    distal_loopogram_date is null or distal_loopogram_date >= creation_date
  )
);

create index if not exists stoma_pathways_patient_idx
  on public.stoma_pathways (patient_id);
-- The takedown list: every stoma still waiting to be closed.
create index if not exists stoma_pathways_open_idx
  on public.stoma_pathways (patient_id) where status <> 'closed';

comment on table public.stoma_pathways is
  'A diverting stoma and the road back from it. Patient-scoped: it outlives '
  'the laparotomy that formed it and the admission that takes it down. A '
  'patient may have more than one.';

-- ---------------------------------------------------------------------------
-- 2. stoma_observations
-- ---------------------------------------------------------------------------
create table if not exists public.stoma_observations (
  id                   uuid primary key default gen_random_uuid(),
  pathway_id           uuid not null references public.stoma_pathways (id) on delete cascade,
  patient_id           uuid not null references public.patients (id),
  encounter_id         uuid references public.encounters (id),
  observed_at          timestamptz not null default now(),
  flatus_passed        boolean,
  stool_passed         boolean,
  output_ml            int check (output_ml is null or output_ml >= 0),
  effluent_consistency text check (effluent_consistency in ('none', 'liquid', 'porridge', 'formed')),
  appliance_leak       boolean,
  peristomal_skin      text check (peristomal_skin in ('intact', 'erythema', 'excoriated', 'ulcerated')),
  notes                text,
  recorded_by          uuid default auth.uid(),
  recorded_by_name     text,
  created_at           timestamptz not null default now()
);

create index if not exists stoma_observations_pathway_idx
  on public.stoma_observations (pathway_id, observed_at);
create index if not exists stoma_observations_encounter_idx
  on public.stoma_observations (encounter_id);

comment on column public.stoma_observations.patient_id is
  'Copied down from the pathway so realtime streams can filter on it without '
  'a join, the same way labour_records does.';

-- ---------------------------------------------------------------------------
-- 3. stump_pathways
-- ---------------------------------------------------------------------------
create table if not exists public.stump_pathways (
  id                            uuid primary key default gen_random_uuid(),
  patient_id                    uuid not null references public.patients (id),
  status                        text not null default 'acuteHealing'
                                check (status in ('acuteHealing', 'scarMaturation',
                                                  'revisionRequired', 'postRevisionHealing',
                                                  'prostheticFitting', 'rehabilitated')),
  amputation_level              text not null default 'transtibial'
                                check (amputation_level in (
                                  'partialFoot', 'transtibial', 'kneeDisarticulation',
                                  'transfemoral', 'hipDisarticulation', 'partialHand',
                                  'transradial', 'elbowDisarticulation', 'transhumeral',
                                  'shoulderDisarticulation')),
  laterality                    text not null default 'na'
                                check (laterality in ('na', 'left', 'right', 'bilateral')),
  amputation_date               date not null,
  amputation_encounter_id       uuid references public.encounters (id),
  bone_prominence_present       boolean not null default false,
  phantom_pain_severity         int check (phantom_pain_severity is null
                                           or phantom_pain_severity between 0 and 10),
  -- A soft reference: referrals live across several action tables, so there
  -- is nothing single to point a foreign key at.
  prosthetic_center_referral_id text,
  notes                         text,
  created_by                    uuid default auth.uid(),
  created_at                    timestamptz not null default now(),
  updated_at                    timestamptz,
  ended_at                      timestamptz,
  history                       jsonb not null default '[]'::jsonb
);

create index if not exists stump_pathways_patient_idx
  on public.stump_pathways (patient_id);
-- The prosthetic list: every limb still being worked on.
create index if not exists stump_pathways_open_idx
  on public.stump_pathways (patient_id) where ended_at is null;

comment on table public.stump_pathways is
  'A residual limb and its road to a prosthesis. Patient-scoped. A bilateral '
  'amputee has two of these open at once, told apart by amputation_level and '
  'laterality - which is why there is no one-open-per-patient index here.';

-- ---------------------------------------------------------------------------
-- 4. stump_observations
-- ---------------------------------------------------------------------------
create table if not exists public.stump_observations (
  id                       uuid primary key default gen_random_uuid(),
  pathway_id               uuid not null references public.stump_pathways (id) on delete cascade,
  patient_id               uuid not null references public.patients (id),
  encounter_id             uuid references public.encounters (id),
  observed_at              timestamptz not null default now(),
  circumference_cm         numeric check (circumference_cm is null or circumference_cm > 0),
  measured_at_cm_from_scar numeric check (measured_at_cm_from_scar is null
                                          or measured_at_cm_from_scar >= 0),
  phantom_pain_score       int check (phantom_pain_score is null
                                      or phantom_pain_score between 0 and 10),
  wound_condition          text check (wound_condition in ('healed', 'healing', 'dehisced',
                                                           'infected', 'necrotic')),
  wrapping_applied         boolean,
  notes                    text,
  recorded_by              uuid default auth.uid(),
  recorded_by_name         text,
  created_at               timestamptz not null default now()
);

create index if not exists stump_observations_pathway_idx
  on public.stump_observations (pathway_id, observed_at);
create index if not exists stump_observations_encounter_idx
  on public.stump_observations (encounter_id);

comment on column public.stump_observations.measured_at_cm_from_scar is
  'Where on the limb the tape went. A circumference means nothing without it, '
  'so a shrinkage trend can only be drawn from readings taken at one distance.';

-- ---------------------------------------------------------------------------
-- 5. Lifecycle guards
--
-- Stamp updated_at, close the pathway when it reaches its end, and refuse a
-- transition the clinical course cannot take. The Dart models hold the same
-- table so the button is greyed out before anyone presses it; this is here so
-- two people on two devices cannot race each other past a step.
-- ---------------------------------------------------------------------------
create or replace function public.stoma_pathways_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    new.updated_at := now();

    if new.status is distinct from old.status
       and not (new.status = any (case old.status
         when 'diverted'             then array['awaitingContrastStudy', 'closed']
         when 'awaitingContrastStudy' then array['readyForTakedown', 'closed']
         when 'readyForTakedown'     then array['reversed', 'awaitingContrastStudy', 'closed']
         when 'reversed'             then array['closed']
         else array[]::text[]
       end)) then
      raise exception 'A stoma cannot go straight from % to %.', old.status, new.status
        using errcode = 'P0001';
    end if;

    if new.status = 'closed' and old.status <> 'closed' and new.ended_at is null then
      new.ended_at := now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists stoma_pathways_guard on public.stoma_pathways;
create trigger stoma_pathways_guard
  before insert or update on public.stoma_pathways
  for each row execute function public.stoma_pathways_guard();

grant execute on function public.stoma_pathways_guard() to authenticated;

create or replace function public.stump_pathways_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    new.updated_at := now();

    -- A cycle, not a ladder. Fitting can send a limb back to revision, and a
    -- rehabilitated patient can need one years later.
    if new.status is distinct from old.status
       and not (new.status = any (case old.status
         when 'acuteHealing'        then array['scarMaturation', 'revisionRequired']
         when 'scarMaturation'      then array['prostheticFitting', 'revisionRequired']
         when 'revisionRequired'    then array['postRevisionHealing']
         when 'postRevisionHealing' then array['scarMaturation', 'prostheticFitting', 'revisionRequired']
         when 'prostheticFitting'   then array['rehabilitated', 'revisionRequired']
         when 'rehabilitated'       then array['revisionRequired']
         else array[]::text[]
       end)) then
      raise exception 'A residual limb cannot go straight from % to %.', old.status, new.status
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists stump_pathways_guard on public.stump_pathways;
create trigger stump_pathways_guard
  before insert or update on public.stump_pathways
  for each row execute function public.stump_pathways_guard();

grant execute on function public.stump_pathways_guard() to authenticated;

-- ---------------------------------------------------------------------------
-- 6. RLS, as the maternity records do it: read by anyone signed in and
--    active, written by whoever may document care, deleted by admins.
-- ---------------------------------------------------------------------------
alter table public.stoma_pathways enable row level security;
alter table public.stoma_observations enable row level security;
alter table public.stump_pathways enable row level security;
alter table public.stump_observations enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['stoma_pathways', 'stoma_observations',
                           'stump_pathways', 'stump_observations'] loop
    execute format('drop policy if exists %I_select on public.%I', t, t);
    execute format(
      'create policy %I_select on public.%I for select using (public.is_active_user())', t, t);
    execute format('drop policy if exists %I_delete on public.%I', t, t);
    execute format(
      'create policy %I_delete on public.%I for delete using (public.has_permission(''delete_records''))', t, t);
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

-- ---------------------------------------------------------------------------
-- 7. Realtime: a takedown list and a chart's timeline both want these live.
-- ---------------------------------------------------------------------------
do $$
begin
  alter publication supabase_realtime add table
    public.stoma_pathways, public.stoma_observations,
    public.stump_pathways, public.stump_observations;
exception when duplicate_object then
  null;
end $$;

-- The takedown list - every stoma still open, and whether its study is back:
--   select p.name, s.status, s.clearance_status, s.creation_date
--     from public.stoma_pathways s
--     join public.patients p on p.id = s.patient_id
--    where s.status <> 'closed'
--    order by s.creation_date;
