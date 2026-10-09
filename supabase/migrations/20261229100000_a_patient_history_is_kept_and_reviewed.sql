-- A patient's history is kept on their record and reviewed at each visit.
--
-- The profile showed what this hospital did, and nothing the patient told
-- us: an operation elsewhere, a transfusion reaction last year, the tablets
-- taken at home, a mother with diabetes. Those lived as free text in one
-- note and were retyped, or not, at the next visit. Nothing said when they
-- were last asked about.
--
-- Nine sections, each showing what the system recorded here beside what was
-- reported:
--
--   allergies         patient_allergies (unchanged; reviewed on patients)
--   pastMedical       the problem list: diagnoses, scope chronicProblem.
--                     A reported condition goes there too, marked by
--                     diagnoses.reported_source, so prescribing checks and
--                     care gaps see one list.
--   immunisations     immunisations (source 'reported' already exists)
--   pastSurgical,     patient_history_entries, new: one row per reported
--   transfusions,     item, its own fields in details. Never deleted: a
--   hospitalisations, wrong row is struck out as entered in error.
--   family, social,
--   medications
--
-- patient_history_reviews, new, append-only: who asked about a section,
-- when, in which visit, and whether the answer was "nothing to report"
-- (no operations, never transfused). The latest row per section is its
-- review. Rows, not one row per patient and section, so a merge can move
-- them without a unique key colliding, and an undo can move them back.
--
-- hospital_settings.history_review_days: how long a review lasts, per
-- section. Past it the app asks for the section to be reviewed again.
-- A soft reminder; nothing is held.
--
-- Writes go through the functions below, under update_patient_history
-- (whoever takes a history: the record_allergy roles). Reading is the
-- chart's: view_patient_chart.
--
-- DATABASE IMPACT
--   table  patient_history_entries                 new; RLS select only; realtime
--   table  patient_history_reviews                 new; RLS select only; realtime
--   column diagnoses.reported_source               new, null = diagnosed here
--   column hospital_settings.history_review_days   new jsonb, defaults below
--   func   save_patient_history_entry              new; update_patient_history
--   func   strike_patient_history_entry            new; update_patient_history
--   func   add_reported_condition                  new; update_patient_history
--   func   review_patient_history                  new; update_patient_history
--                                                  (+ record_allergy for allergies)
--   func   set_history_review_days                 new; configure_facility
--   perm   update_patient_history                  new, granted below
--   merge  both tables carry patient_id with a one-column key: the merge
--          sweep moves them and its undo puts them back.

-- ---------------------------------------------------------------------------
-- 1. Reported entries
-- ---------------------------------------------------------------------------
create table if not exists public.patient_history_entries (
  id                 uuid primary key default gen_random_uuid(),
  patient_id         uuid not null references public.patients (id),
  -- The visit it was taken in, if any.
  encounter_id       uuid references public.encounters (id) on delete set null,
  section            text not null check (section in (
                       'pastSurgical', 'transfusions', 'hospitalisations',
                       'family', 'social', 'medications')),
  -- The headline: the operation, the product, the reason for admission,
  -- the condition in the family, the social topic, the medicine.
  summary            text not null check (btrim(summary) <> ''),
  -- When, as well as it is known: a day, a month, a year, or only words
  -- ("as a child").
  occurred_on        date,
  occurred_precision text check (occurred_precision in ('day', 'month', 'year')),
  occurred_note      text,
  -- Who said so.
  source             text not null default 'patient' check (source in (
                       'patient', 'relative', 'referral', 'oldRecords', 'healthCard', 'other')),
  -- active: current (still taking, still smokes) or simply on the record.
  -- inactive: stopped, given up. enteredInError: struck out.
  status             text not null default 'active' check (status in ('active', 'inactive', 'enteredInError')),
  status_reason      text,
  -- The section's own fields (see lib/data/models/patient_history.dart).
  details            jsonb not null default '{}'::jsonb check (jsonb_typeof(details) = 'object'),
  notes              text,
  recorded_by_id     uuid default auth.uid(),
  recorded_by_name   text,
  recorded_at        timestamptz not null default now(),
  updated_by_id      uuid,
  updated_by_name    text,
  updated_at         timestamptz not null default now(),
  -- Each change: {at, byId, byName, action, before}.
  history            jsonb not null default '[]'::jsonb,
  constraint patient_history_entries_precision_needs_date
    check (occurred_precision is null or occurred_on is not null),
  constraint patient_history_entries_not_future
    check (occurred_on is null or occurred_on <= (now() + interval '1 day')::date)
);

comment on table public.patient_history_entries is
  'History a patient reported (operations, transfusions, stays, family, social, home medicines). Never deleted.';

create index if not exists patient_history_entries_patient_idx
  on public.patient_history_entries (patient_id, section);
create index if not exists patient_history_entries_encounter_idx
  on public.patient_history_entries (encounter_id);

alter table public.patient_history_entries enable row level security;

drop policy if exists patient_history_entries_select on public.patient_history_entries;
create policy patient_history_entries_select on public.patient_history_entries
  for select using ((select public.is_active_user()) and (select public.has_permission('view_patient_chart')));

revoke all on public.patient_history_entries from anon;
grant select on public.patient_history_entries to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Reviews
-- ---------------------------------------------------------------------------
create table if not exists public.patient_history_reviews (
  id                 uuid primary key default gen_random_uuid(),
  patient_id         uuid not null references public.patients (id),
  encounter_id       uuid references public.encounters (id) on delete set null,
  section            text not null check (section in (
                       'pastMedical', 'pastSurgical', 'transfusions', 'hospitalisations',
                       'family', 'social', 'medications', 'immunisations')),
  -- Asked, and there was nothing: no operations, never transfused.
  nothing_to_report  boolean not null default false,
  reviewed_by_id     uuid default auth.uid(),
  reviewed_by_name   text,
  reviewed_at        timestamptz not null default now()
);

comment on table public.patient_history_reviews is
  'Each time a section of a patient''s history was reviewed with them. The latest per section is its review.';

create index if not exists patient_history_reviews_patient_idx
  on public.patient_history_reviews (patient_id, section, reviewed_at desc);
create index if not exists patient_history_reviews_encounter_idx
  on public.patient_history_reviews (encounter_id);

alter table public.patient_history_reviews enable row level security;

drop policy if exists patient_history_reviews_select on public.patient_history_reviews;
create policy patient_history_reviews_select on public.patient_history_reviews
  for select using ((select public.is_active_user()) and (select public.has_permission('view_patient_chart')));

revoke all on public.patient_history_reviews from anon;
grant select on public.patient_history_reviews to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.patient_history_entries;
exception when duplicate_object then
  null;
end $$;
do $$
begin
  alter publication supabase_realtime add table public.patient_history_reviews;
exception when duplicate_object then
  null;
end $$;

-- ---------------------------------------------------------------------------
-- 3. A reported condition is on the problem list, marked as reported
-- ---------------------------------------------------------------------------
alter table public.diagnoses
  add column if not exists reported_source text
  check (reported_source in ('patient', 'relative', 'referral', 'oldRecords', 'healthCard', 'other'));

comment on column public.diagnoses.reported_source is
  'Set when the condition was reported (by the patient, a letter, old records) rather than diagnosed here.';

-- ---------------------------------------------------------------------------
-- 4. How long a review lasts
-- ---------------------------------------------------------------------------
alter table public.hospital_settings
  add column if not exists history_review_days jsonb not null default
    '{"allergies": 90, "medications": 90, "pastMedical": 365, "pastSurgical": 365,
      "transfusions": 365, "hospitalisations": 365, "family": 365, "social": 365,
      "immunisations": 365}'::jsonb;

comment on column public.hospital_settings.history_review_days is
  'Days a review of each history section lasts before the app asks for it again.';

create or replace function public.set_history_review_days(p_days jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_key text;
  v_val jsonb;
begin
  if not public.has_permission('configure_facility') then
    raise exception 'Setting how often history is reviewed is for whoever configures the facility.'
      using errcode = '42501';
  end if;
  if p_days is null or jsonb_typeof(p_days) <> 'object' then
    raise exception 'Give the days for each section.' using errcode = '22023';
  end if;
  for v_key, v_val in select key, value from jsonb_each(p_days) loop
    if v_key not in ('allergies', 'medications', 'pastMedical', 'pastSurgical', 'transfusions',
                     'hospitalisations', 'family', 'social', 'immunisations') then
      raise exception 'There is no history section called %.', v_key using errcode = '22023';
    end if;
    if jsonb_typeof(v_val) <> 'number' or (v_val #>> '{}')::numeric <> trunc((v_val #>> '{}')::numeric)
       or (v_val #>> '{}')::numeric not between 1 and 3650 then
      raise exception 'Days for % must be a whole number from 1 to 3650.', v_key using errcode = '22023';
    end if;
  end loop;
  update public.hospital_settings
     set history_review_days = history_review_days || p_days,
         updated_at = now(),
         updated_by = auth.uid();
end;
$$;

revoke execute on function public.set_history_review_days(jsonb) from public, anon;
grant execute on function public.set_history_review_days(jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Recording an entry
-- ---------------------------------------------------------------------------
create or replace function public._history_actor_name()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select name from public.profiles where id = auth.uid()), 'Staff');
$$;

revoke all on function public._history_actor_name() from public, anon, authenticated;

create or replace function public._history_encounter_check(p_patient_id uuid, p_encounter_id uuid)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if p_encounter_id is not null and not exists (
    select 1 from public.encounters where id = p_encounter_id and patient_id = p_patient_id
  ) then
    raise exception 'That visit is not this patient''s.' using errcode = '22023';
  end if;
end;
$$;

revoke all on function public._history_encounter_check(uuid, uuid) from public, anon, authenticated;

-- New when p_id is null; otherwise changes the entry, keeping what it was.
create or replace function public.save_patient_history_entry(
  p_id                 uuid,
  p_patient_id         uuid,
  p_section            text,
  p_summary            text,
  p_details            jsonb default '{}'::jsonb,
  p_occurred_on        date default null,
  p_occurred_precision text default null,
  p_occurred_note      text default null,
  p_source             text default 'patient',
  p_status             text default 'active',
  p_status_reason      text default null,
  p_notes              text default null,
  p_encounter_id       uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old  public.patient_history_entries;
  v_id   uuid;
  v_name text := public._history_actor_name();
begin
  if not public.has_permission('update_patient_history') then
    raise exception 'Recording history needs the update_patient_history permission.' using errcode = '42501';
  end if;
  if p_status = 'enteredInError' then
    raise exception 'Strike an entry out with strike_patient_history_entry.' using errcode = '22023';
  end if;
  perform public._history_encounter_check(p_patient_id, p_encounter_id);

  if p_id is null then
    if not exists (select 1 from public.patients where id = p_patient_id and not is_merged) then
      raise exception 'No patient %.', p_patient_id using errcode = 'P0002';
    end if;
    insert into public.patient_history_entries
      (patient_id, encounter_id, section, summary, occurred_on, occurred_precision, occurred_note,
       source, status, status_reason, details, notes, recorded_by_id, recorded_by_name,
       updated_by_id, updated_by_name, history)
    values
      (p_patient_id, p_encounter_id, p_section, btrim(p_summary), p_occurred_on, p_occurred_precision,
       nullif(btrim(coalesce(p_occurred_note, '')), ''), coalesce(p_source, 'patient'),
       coalesce(p_status, 'active'), nullif(btrim(coalesce(p_status_reason, '')), ''),
       coalesce(p_details, '{}'::jsonb), nullif(btrim(coalesce(p_notes, '')), ''),
       auth.uid(), v_name, auth.uid(), v_name,
       jsonb_build_array(jsonb_build_object('at', now(), 'byId', auth.uid(), 'byName', v_name,
                                            'action', 'recorded')))
    returning id into v_id;
    return v_id;
  end if;

  select * into v_old from public.patient_history_entries where id = p_id for update;
  if not found or v_old.patient_id <> p_patient_id then
    raise exception 'No history entry % for this patient.', p_id using errcode = 'P0002';
  end if;
  if v_old.status = 'enteredInError' then
    raise exception 'This entry was struck out; record it again instead.' using errcode = '22023';
  end if;
  if v_old.section <> p_section then
    raise exception 'An entry stays in its section.' using errcode = '22023';
  end if;

  update public.patient_history_entries
     set summary            = btrim(p_summary),
         occurred_on        = p_occurred_on,
         occurred_precision = p_occurred_precision,
         occurred_note      = nullif(btrim(coalesce(p_occurred_note, '')), ''),
         source             = coalesce(p_source, 'patient'),
         status             = coalesce(p_status, 'active'),
         status_reason      = nullif(btrim(coalesce(p_status_reason, '')), ''),
         details            = coalesce(p_details, '{}'::jsonb),
         notes              = nullif(btrim(coalesce(p_notes, '')), ''),
         encounter_id       = coalesce(encounter_id, p_encounter_id),
         updated_by_id      = auth.uid(),
         updated_by_name    = v_name,
         updated_at         = now(),
         history            = history || jsonb_build_array(jsonb_build_object(
                                'at', now(), 'byId', auth.uid(), 'byName', v_name, 'action', 'changed',
                                'before', to_jsonb(v_old) - 'history'))
   where id = p_id;
  return p_id;
end;
$$;

revoke execute on function public.save_patient_history_entry(uuid, uuid, text, text, jsonb, date, text, text, text, text, text, text, uuid) from public, anon;
grant execute on function public.save_patient_history_entry(uuid, uuid, text, text, jsonb, date, text, text, text, text, text, text, uuid) to authenticated;

create or replace function public.strike_patient_history_entry(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old  public.patient_history_entries;
  v_name text := public._history_actor_name();
begin
  if not public.has_permission('update_patient_history') then
    raise exception 'Recording history needs the update_patient_history permission.' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then
    raise exception 'Say why the entry is struck out.' using errcode = '22023';
  end if;
  select * into v_old from public.patient_history_entries where id = p_id for update;
  if not found then
    raise exception 'No history entry %.', p_id using errcode = 'P0002';
  end if;
  if v_old.status = 'enteredInError' then
    return;
  end if;
  update public.patient_history_entries
     set status          = 'enteredInError',
         status_reason   = btrim(p_reason),
         updated_by_id   = auth.uid(),
         updated_by_name = v_name,
         updated_at      = now(),
         history         = history || jsonb_build_array(jsonb_build_object(
                             'at', now(), 'byId', auth.uid(), 'byName', v_name,
                             'action', 'enteredInError', 'reason', btrim(p_reason),
                             'before', to_jsonb(v_old) - 'history'))
   where id = p_id;
end;
$$;

revoke execute on function public.strike_patient_history_entry(uuid, text) from public, anon;
grant execute on function public.strike_patient_history_entry(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. A reported condition, onto the problem list
--
-- Whoever takes a history can write down that the patient has (or had)
-- diabetes without holding add_diagnosis: it goes on as reported, not as a
-- diagnosis made here. Not tied to a visit, so a closed visit does not
-- refuse it.
-- ---------------------------------------------------------------------------
create or replace function public.add_reported_condition(
  p_patient_id   uuid,
  p_name         text,
  p_icd10_code   text default null,
  p_icd10_title  text default null,
  p_onset_date   date default null,
  p_resolved     boolean default false,
  p_source       text default 'patient',
  p_notes        text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id   uuid;
  v_uid  uuid := auth.uid();
  v_name text := public._history_actor_name();
  v_role text := (select role from public.profiles where id = auth.uid());
begin
  if not public.has_permission('update_patient_history') then
    raise exception 'Recording history needs the update_patient_history permission.' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then
    raise exception 'Name the condition.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.patients where id = p_patient_id and not is_merged) then
    raise exception 'No patient %.', p_patient_id using errcode = 'P0002';
  end if;
  if p_onset_date is not null and p_onset_date > (now() + interval '1 day')::date then
    raise exception 'The onset cannot be in the future.' using errcode = '22023';
  end if;

  insert into public.diagnoses
    (patient_id, encounter_id, scope, diagnosis_name, icd10_code, icd10_title, severity, certainty,
     stage, status, priority, onset_date, resolution_date, notes, diagnosed_by_id, diagnosed_by_name,
     diagnosed_by_role, resolved_by_id, resolved_by_name, resolved_at, reported_source, history)
  values
    (p_patient_id, null, 'chronicProblem', btrim(p_name), nullif(btrim(coalesce(p_icd10_code, '')), ''),
     nullif(btrim(coalesce(p_icd10_title, '')), ''), 'moderate', 'confirmed', 'chronicCondition',
     case when p_resolved then 'resolved' else 'active' end::public.diagnosis_clinical_status,
     'secondary', p_onset_date, case when p_resolved then now() end,
     nullif(btrim(coalesce(p_notes, '')), ''), v_uid::text, v_name, v_role,
     case when p_resolved then v_uid::text end, case when p_resolved then v_name end,
     case when p_resolved then now() end,
     coalesce(p_source, 'patient'),
     jsonb_build_array(jsonb_build_object(
       'eventId', gen_random_uuid(), 'timestamp', now(), 'userId', v_uid, 'userName', v_name,
       'userRole', v_role, 'action', 'reported', 'note', 'Reported history (' || coalesce(p_source, 'patient') || ')')))
  returning id into v_id;
  return v_id;
end;
$$;

revoke execute on function public.add_reported_condition(uuid, text, text, text, date, boolean, text, text) from public, anon;
grant execute on function public.add_reported_condition(uuid, text, text, text, date, boolean, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Reviewing
--
-- One call for one section or all of them, in one transaction. Allergies
-- keep their own stamp on patients (review_patient_allergies) and need
-- record_allergy; "no known allergies" is set_patient_allergy_status.
-- "Nothing to report" is refused where something is on the record.
-- ---------------------------------------------------------------------------
create or replace function public.review_patient_history(
  p_patient_id        uuid,
  p_sections          text[],
  p_encounter_id      uuid default null,
  p_nothing_to_report text[] default '{}'
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_section text;
  v_name    text := public._history_actor_name();
  v_none    text[] := coalesce(p_nothing_to_report, '{}');
begin
  if not public.has_permission('update_patient_history') then
    raise exception 'Reviewing history needs the update_patient_history permission.' using errcode = '42501';
  end if;
  if p_sections is null or cardinality(p_sections) = 0 then
    raise exception 'Name the sections reviewed.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.patients where id = p_patient_id and not is_merged) then
    raise exception 'No patient %.', p_patient_id using errcode = 'P0002';
  end if;
  if not (v_none <@ p_sections) then
    raise exception 'A section with nothing to report has to be one reviewed.' using errcode = '22023';
  end if;
  if 'allergies' = any (v_none) then
    raise exception 'Record no known allergies on the allergy record.' using errcode = '22023';
  end if;
  perform public._history_encounter_check(p_patient_id, p_encounter_id);

  foreach v_section in array p_sections loop
    if v_section = 'allergies' then
      if not public.has_permission('record_allergy') then
        raise exception 'Reviewing allergies needs the record_allergy permission.' using errcode = '42501';
      end if;
      perform set_config('app.allergy_summary', 'on', true);
      update public.patients
         set allergy_reviewed_at = now(),
             allergy_reviewed_by_id = auth.uid(),
             allergy_reviewed_by_name = v_name
       where id = p_patient_id;
      perform set_config('app.allergy_summary', 'off', true);
      continue;
    end if;

    if v_section not in ('pastMedical', 'pastSurgical', 'transfusions', 'hospitalisations',
                         'family', 'social', 'medications', 'immunisations') then
      raise exception 'There is no history section called %.', v_section using errcode = '22023';
    end if;

    if v_section = any (v_none) then
      if v_section = 'pastMedical' and exists (
           select 1 from public.diagnoses
            where patient_id = p_patient_id and scope = 'chronicProblem'
              and status not in ('cancelled', 'ruledOut')) then
        raise exception 'There are conditions on the problem list.' using errcode = '22023';
      end if;
      if v_section = 'immunisations' and exists (
           select 1 from public.immunisations where patient_id = p_patient_id) then
        raise exception 'There are vaccinations on the record.' using errcode = '22023';
      end if;
      if exists (
           select 1 from public.patient_history_entries
            where patient_id = p_patient_id and section = v_section and status <> 'enteredInError') then
        raise exception 'There are entries in this section; strike them out first if they are wrong.'
          using errcode = '22023';
      end if;
    end if;

    insert into public.patient_history_reviews
      (patient_id, encounter_id, section, nothing_to_report, reviewed_by_id, reviewed_by_name)
    values
      (p_patient_id, p_encounter_id, v_section, v_section = any (v_none), auth.uid(), v_name);
  end loop;
end;
$$;

revoke execute on function public.review_patient_history(uuid, text[], uuid, text[]) from public, anon;
grant execute on function public.review_patient_history(uuid, text[], uuid, text[]) to authenticated;

-- ---------------------------------------------------------------------------
-- 8. Permission: whoever takes a history
-- ---------------------------------------------------------------------------
update public.roles
   set permissions = (
         select array_agg(distinct code order by code)
           from unnest(permissions || array['update_patient_history']) as code),
       updated_at = now()
 where id in ('admin', 'doctor', 'surgeon', 'anesthetist', 'nurse', 'pharmacist');
