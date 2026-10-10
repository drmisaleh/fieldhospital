-- Migration: 20261231500000_a_primary_survey_is_recorded.sql
-- Description: A trauma patient's <C>ABCDE primary survey is a record, with
-- a time and an author, and can be repeated.
--
-- 1. The survey was never saved.
--
--    Three screens asked for it - the ER trauma card, the admission's Trauma
--    tab and the casualty's resuscitation tab - each with its own dropdowns
--    and its own words for the same finding, and none of them wrote it
--    anywhere. A tourniquet, a tension pneumothorax or a GCS of 6 lasted as
--    long as the screen stayed open.
--
-- 2. A survey is a moment, so it is a row, never edited.
--
--    A primary survey is repeated whenever the patient changes, and the
--    sequence is the record: when the tourniquet went on, when the chest was
--    decompressed, how the GCS moved. So each survey is its own row, written
--    once. A wrong one is marked entered in error with a reason and stays
--    visible as such; the clinician records the survey again.
--
-- 3. Coded, in one vocabulary.
--
--    Each letter is a short list of coded values (checks below) that the app
--    labels; the free text is a note beside them. is_critical is the
--    server's judgement from the coded values (primary_survey_is_critical),
--    never the client's, so a board can trust it.
--
--    The vital signs stay in vitals, where the bedside card records them.
--    TXA, tetanus and blood are orders, not survey findings.
--
-- 4. Written only through two functions.
--
--    record_primary_survey and primary_survey_entered_in_error. The table
--    grants select only, under the chart permission as every clinical table
--    since 20261025100000; the functions check record_vitals or
--    enter_progress_note, as fractures do, and refuse a closed visit with
--    its own words (the shared closed-encounter guard would call a survey
--    an order). The app makes the id, so a save sent twice over a poor
--    connection is one survey.
--
-- DATABASE IMPACT
--   table     primary_surveys   new; chart data; select only, writes by RPC
--   func      primary_survey_is_critical   new; immutable
--   func      primary_surveys_guard   new; trigger; is_critical, and a row
--             changes only to be marked in error (or moved by an MCI merge)
--   func      record_primary_survey, primary_survey_entered_in_error   new;
--             security definer, anon revoked
--   realtime  primary_surveys joins supabase_realtime
--   breaking  none

-- ---------------------------------------------------------------------------
-- 1. The table
-- ---------------------------------------------------------------------------
create table if not exists public.primary_surveys (
  id                        uuid primary key default gen_random_uuid(),
  patient_id                uuid not null references public.patients (id),
  encounter_id              uuid not null references public.encounters (id),
  surveyed_at               timestamptz not null default now(),
  surveyed_by               uuid default auth.uid(),
  surveyed_by_name          text,

  -- <C> catastrophic haemorrhage
  catastrophic_haemorrhage  text check (catastrophic_haemorrhage is null or catastrophic_haemorrhage in (
                              'none', 'controlled_pressure', 'tourniquet', 'packing', 'uncontrolled')),
  tourniquet_at             timestamptz,

  -- A airway, with the cervical spine
  airway                    text check (airway is null or airway in (
                              'patent', 'at_risk', 'obstructed', 'adjunct', 'sga', 'ett', 'surgical')),
  c_spine                   text check (c_spine is null or c_spine in (
                              'immobilised', 'cleared', 'not_indicated')),

  -- B breathing
  breathing                 text[] not null default '{}' check (breathing <@ array[
                              'normal', 'tension_ptx', 'open_ptx', 'flail', 'haemothorax',
                              'reduced_air_entry']::text[]),
  breathing_interventions   text[] not null default '{}' check (breathing_interventions <@ array[
                              'needle_decompression', 'finger_thoracostomy', 'chest_drain',
                              'occlusive_dressing', 'bvm']::text[]),

  -- C circulation
  circulation               text check (circulation is null or circulation in (
                              'normal', 'compensated_shock', 'decompensated_shock', 'no_central_pulse')),
  access                    text[] not null default '{}' check (access <@ array[
                              'iv', 'io', 'central']::text[]),
  pelvic_binder             boolean,

  -- D disability
  gcs_eye                   smallint check (gcs_eye is null or gcs_eye between 1 and 4),
  gcs_verbal                smallint check (gcs_verbal is null or gcs_verbal between 1 and 5),
  gcs_verbal_untestable     boolean not null default false,
  gcs_motor                 smallint check (gcs_motor is null or gcs_motor between 1 and 6),
  avpu                      text check (avpu is null or avpu in ('alert', 'voice', 'pain', 'unresponsive')),
  pupils                    jsonb check (pupils is null or jsonb_typeof(pupils) = 'object'),

  -- E exposure
  exposure                  text[] not null default '{}' check (exposure <@ array[
                              'fully_exposed', 'log_rolled', 'hypothermic', 'active_warming']::text[]),

  -- Adjunct: extended FAST
  efast                     text check (efast is null or efast in ('not_done', 'negative', 'positive', 'equivocal')),
  efast_sites               text[] not null default '{}' check (efast_sites <@ array[
                              'ruq', 'luq', 'pelvis', 'pericardium', 'left_chest', 'right_chest']::text[]),

  notes                     text,
  is_critical               boolean not null default false,

  entered_in_error_at       timestamptz,
  entered_in_error_by       uuid,
  entered_in_error_reason   text,
  created_at                timestamptz not null default now(),

  constraint primary_surveys_tourniquet_time
    check (catastrophic_haemorrhage is distinct from 'tourniquet' or tourniquet_at is not null),
  constraint primary_surveys_tourniquet_before_survey
    check (tourniquet_at is null or tourniquet_at <= surveyed_at),
  constraint primary_surveys_verbal_untestable
    check (not gcs_verbal_untestable or gcs_verbal is null),
  constraint primary_surveys_efast_sites
    check (efast in ('positive', 'equivocal') or efast_sites = '{}'),
  constraint primary_surveys_error_reason
    check (entered_in_error_at is null
           or length(trim(coalesce(entered_in_error_reason, ''))) > 0)
);

create index if not exists primary_surveys_encounter_idx
  on public.primary_surveys (encounter_id, surveyed_at);
create index if not exists primary_surveys_patient_idx
  on public.primary_surveys (patient_id);

comment on table public.primary_surveys is
  'One <C>ABCDE primary survey of a trauma patient, at a moment. Written once '
  'by record_primary_survey; a wrong one is marked entered in error, never '
  'edited or deleted.';
comment on column public.primary_surveys.tourniquet_at is
  'When the first tourniquet still on went on, which may be before arrival. '
  'The limb''s ischaemia time runs from here.';
comment on column public.primary_surveys.pupils is
  '{"left": {"mm": 3, "reactive": true}, "right": {...}}; either side may be '
  'absent when it could not be assessed.';
comment on column public.primary_surveys.is_critical is
  'Set by primary_surveys_guard from the coded values '
  '(primary_survey_is_critical); whatever a client sends is ignored.';

-- ---------------------------------------------------------------------------
-- 2. What makes a survey critical
-- ---------------------------------------------------------------------------
-- Mirrored by PrimarySurvey.criticalFindings in the app
-- (lib/data/models/primary_survey.dart); change both together.
create or replace function public.primary_survey_is_critical(s public.primary_surveys)
returns boolean
language sql
immutable
set search_path = public
as $$
  select
       coalesce(s.catastrophic_haemorrhage in ('tourniquet', 'uncontrolled'), false)
    or coalesce(s.airway in ('at_risk', 'obstructed'), false)
    or s.breathing && array['tension_ptx', 'open_ptx', 'flail', 'haemothorax']::text[]
    or coalesce(s.circulation in ('decompensated_shock', 'no_central_pulse'), false)
    or coalesce(s.gcs_eye + s.gcs_verbal + s.gcs_motor <= 8, false)
    -- Intubated: the verbal score is untestable, so the motor score speaks.
    or coalesce(s.gcs_verbal_untestable and s.gcs_motor <= 4, false)
    or coalesce(s.avpu in ('pain', 'unresponsive'), false)
    or coalesce((s.pupils -> 'left' ->> 'reactive')::boolean = false, false)
    or coalesce((s.pupils -> 'right' ->> 'reactive')::boolean = false, false)
    or coalesce(abs((s.pupils -> 'left' ->> 'mm')::numeric
                    - (s.pupils -> 'right' ->> 'mm')::numeric) > 1, false)
    or 'hypothermic' = any (s.exposure)
    or coalesce(s.efast = 'positive', false);
$$;

-- ---------------------------------------------------------------------------
-- 3. Guard: computed fields, and a row that does not change
-- ---------------------------------------------------------------------------
create or replace function public.primary_surveys_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    -- Only the error marking may change, once; and an MCI merge moves the
    -- row to the surviving patient (merge_mci_patient sweeps patient_id).
    if (to_jsonb(new) - array['patient_id', 'entered_in_error_at',
                              'entered_in_error_by', 'entered_in_error_reason'])
       is distinct from
       (to_jsonb(old) - array['patient_id', 'entered_in_error_at',
                              'entered_in_error_by', 'entered_in_error_reason']) then
      raise exception 'A primary survey is not changed once recorded: mark it entered in error and record it again.'
        using errcode = 'check_violation';
    end if;
    if old.entered_in_error_at is not null
       and (new.entered_in_error_at is distinct from old.entered_in_error_at
            or new.entered_in_error_reason is distinct from old.entered_in_error_reason) then
      raise exception 'This survey is already marked entered in error.'
        using errcode = 'check_violation';
    end if;
    return new;
  end if;

  new.is_critical := public.primary_survey_is_critical(new);
  return new;
end;
$$;

drop trigger if exists primary_surveys_guard on public.primary_surveys;
create trigger primary_surveys_guard
  before insert or update on public.primary_surveys
  for each row execute function public.primary_surveys_guard();

-- ---------------------------------------------------------------------------
-- 4. RLS: read with the chart; no direct writes
-- ---------------------------------------------------------------------------
alter table public.primary_surveys enable row level security;

drop policy if exists primary_surveys_select on public.primary_surveys;
create policy primary_surveys_select on public.primary_surveys
  for select using (
    (select public.is_active_user())
    and (select public.has_permission('view_patient_chart'))
  );

revoke all on public.primary_surveys from anon;
revoke insert, update, delete on public.primary_surveys from authenticated;
grant select on public.primary_surveys to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Recording a survey
-- ---------------------------------------------------------------------------
-- p_survey carries the coded fields under their column names, plus id (the
-- app's, for a resend) and encounter_id. The patient is the encounter's.
create or replace function public.record_primary_survey(p_survey jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid := coalesce(nullif(p_survey ->> 'id', '')::uuid, gen_random_uuid());
  v_encounter public.encounters%rowtype;
  v_existing public.primary_surveys%rowtype;
  v_at timestamptz := coalesce(nullif(p_survey ->> 'surveyed_at', '')::timestamptz, now());
  v_row public.primary_surveys;
begin
  if v_uid is null then
    raise exception 'Sign in to record a primary survey.' using errcode = '42501';
  end if;
  if not public.is_active_user()
     or not (public.has_permission('record_vitals') or public.has_permission('enter_progress_note')) then
    raise exception 'Recording a primary survey needs the record_vitals or enter_progress_note permission.'
      using errcode = '42501';
  end if;

  select * into v_existing from public.primary_surveys where id = v_id;
  if found then
    -- The same save, sent again.
    if v_existing.surveyed_by is distinct from v_uid
       or v_existing.encounter_id::text is distinct from p_survey ->> 'encounter_id' then
      raise exception 'That survey id belongs to another survey.' using errcode = '22023';
    end if;
    return v_id;
  end if;

  select * into v_encounter
    from public.encounters
   where id = nullif(p_survey ->> 'encounter_id', '')::uuid;
  if not found then
    raise exception 'Choose the visit the survey belongs to.' using errcode = '22023';
  end if;
  if public.encounter_is_closed(v_encounter.id) then
    raise exception 'This visit is closed, so it takes no new surveys. Revert the discharge to reopen it, or record it on the patient''s current visit.'
      using errcode = 'check_violation';
  end if;
  if v_at > now() + interval '5 minutes' then
    raise exception 'A survey cannot be recorded in the future.' using errcode = '22023';
  end if;
  if v_at < v_encounter."timestamp" - interval '5 minutes' then
    raise exception 'A survey cannot be timed before the visit began.' using errcode = '22023';
  end if;

  v_row := jsonb_populate_record(null::public.primary_surveys, p_survey);

  insert into public.primary_surveys (
    id, patient_id, encounter_id, surveyed_at, surveyed_by, surveyed_by_name,
    catastrophic_haemorrhage, tourniquet_at, airway, c_spine,
    breathing, breathing_interventions, circulation, access, pelvic_binder,
    gcs_eye, gcs_verbal, gcs_verbal_untestable, gcs_motor, avpu, pupils,
    exposure, efast, efast_sites, notes
  ) values (
    v_id, v_encounter.patient_id, v_encounter.id, v_at, v_uid,
    nullif(trim(coalesce(v_row.surveyed_by_name, '')), ''),
    v_row.catastrophic_haemorrhage, v_row.tourniquet_at, v_row.airway, v_row.c_spine,
    -- jsonb_populate_record gives null, not the default, for an absent key.
    coalesce(v_row.breathing, '{}'), coalesce(v_row.breathing_interventions, '{}'),
    v_row.circulation, coalesce(v_row.access, '{}'), v_row.pelvic_binder,
    v_row.gcs_eye, v_row.gcs_verbal, coalesce(v_row.gcs_verbal_untestable, false),
    v_row.gcs_motor, v_row.avpu, v_row.pupils,
    coalesce(v_row.exposure, '{}'), v_row.efast, coalesce(v_row.efast_sites, '{}'),
    nullif(trim(coalesce(v_row.notes, '')), '')
  );

  return v_id;
end;
$$;

revoke all on function public.record_primary_survey(jsonb) from public, anon;
grant execute on function public.record_primary_survey(jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Marking one entered in error
-- ---------------------------------------------------------------------------
create or replace function public.primary_survey_entered_in_error(
  p_survey_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.primary_surveys%rowtype;
begin
  if v_uid is null then
    raise exception 'Sign in to correct a primary survey.' using errcode = '42501';
  end if;
  if not public.is_active_user()
     or not (public.has_permission('record_vitals') or public.has_permission('enter_progress_note')) then
    raise exception 'Correcting a primary survey needs the record_vitals or enter_progress_note permission.'
      using errcode = '42501';
  end if;
  if length(trim(coalesce(p_reason, ''))) = 0 then
    raise exception 'Say why the survey was entered in error.' using errcode = '22023';
  end if;

  select * into v_row from public.primary_surveys where id = p_survey_id for update;
  if not found then
    raise exception 'That survey does not exist.' using errcode = 'P0002';
  end if;
  if v_row.entered_in_error_at is not null then
    raise exception 'This survey is already marked entered in error.' using errcode = 'check_violation';
  end if;
  if public.encounter_is_closed(v_row.encounter_id) then
    raise exception 'This visit is closed, so its surveys are no longer changed. Revert the discharge to reopen it.'
      using errcode = 'check_violation';
  end if;

  update public.primary_surveys
     set entered_in_error_at = now(),
         entered_in_error_by = v_uid,
         entered_in_error_reason = trim(p_reason)
   where id = p_survey_id;
end;
$$;

revoke all on function public.primary_survey_entered_in_error(uuid, text) from public, anon;
grant execute on function public.primary_survey_entered_in_error(uuid, text) to authenticated;

revoke all on function public.primary_survey_is_critical(public.primary_surveys) from public, anon;
grant execute on function public.primary_survey_is_critical(public.primary_surveys) to authenticated;
revoke all on function public.primary_surveys_guard() from public, anon;

-- ---------------------------------------------------------------------------
-- 7. Realtime
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public'
          and tablename = 'primary_surveys'
     ) then
    alter publication supabase_realtime add table public.primary_surveys;
  end if;
end $$;
