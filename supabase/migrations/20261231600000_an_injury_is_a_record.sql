-- Migration: 20261231600000_an_injury_is_a_record.sql
-- Description: Each injury is a row with an author and a time; the list on
-- the encounter is kept from the rows.
--
-- 1. Injuries were one list, rewritten whole.
--
--    encounters.anatomical_injuries (20260920400000) held the visit's
--    injuries as a jsonb list that every save replaced. Nothing said who
--    found an injury or when, an injury taken off the list left no trace,
--    and any whole-row update of the encounter written from a stale copy
--    put back the list as it was when that copy was read.
--
-- 2. A row per injury, removed and never deleted.
--
--    injuries holds what the list held (region code, label, side, finding,
--    point, shaded area) plus who recorded it and when, who last changed
--    it, and who removed it, when and why. The app makes each injury's id,
--    so the list it sends names the rows it means: set_encounter_injuries
--    adds the new ids, changes the ones whose content changed, and marks
--    removed the ones left out.
--
--    A reason for a removal is asked only when the injury was recorded by
--    somebody else, or once the visit's assessment is signed: fixing one's
--    own slip in the resuscitation bay should cost nothing, and a list sent
--    from a stale screen (without an injury a colleague has since added) is
--    stopped and asked about rather than quietly taking that injury off.
--    An id the list names that is already removed stays removed.
--
-- 3. The column stays, as a cache of the rows.
--
--    Burn %TBSA, the medication form, the body maps, the module suggestion
--    and every reader of the encounter row read anatomical_injuries, so it
--    is kept - rebuilt from the active rows, in their order, each with its
--    id - and a write to it from anywhere else is ignored
--    (encounters_keep_injury_cache). Its readers move to the table later
--    (docs/trauma-assessment-design.md, phase 6).
--
--    An encounter inserted with injuries (mci_rapid_intake, the visit form)
--    has them turned into rows as it is inserted (encounters_injuries_from_insert),
--    so neither has to change.
--
-- DATABASE IMPACT
--   table     injuries   new; chart data; select only, writes by RPC
--   data      injuries backfilled from encounters.anatomical_injuries
--             (source 'backfill', recorded_at the visit's time, recorded_by
--             null); the column rebuilt from them, each entry with its id
--   column    encounters.anatomical_injuries   now a cache; direct writes
--             ignored (trigger)
--   func      set_encounter_injuries   new; definer, anon revoked
--   func      encounter_assessment_signed, refresh_encounter_injury_cache,
--             encounters_keep_injury_cache, encounters_injuries_from_insert,
--             injuries_guard   new
--   realtime  injuries joins supabase_realtime
--   breaking  a build older than this writing the column directly is
--             ignored: its change does not reach the chart

-- ---------------------------------------------------------------------------
-- 1. The table
-- ---------------------------------------------------------------------------
create table if not exists public.injuries (
  id               uuid primary key default gen_random_uuid(),
  patient_id       uuid not null references public.patients (id),
  encounter_id     uuid not null references public.encounters (id),
  region_code      text,
  body_region      text not null default '',
  is_posterior     boolean not null default false,
  finding          text not null default '',
  point            jsonb check (point is null or jsonb_typeof(point) = 'object'),
  area             jsonb check (area is null or jsonb_typeof(area) = 'object'),
  source           text not null check (source in (
                     'mci_intake', 'er', 'ward', 'theatre', 'backfill')),
  position         int not null default 0,
  recorded_at      timestamptz not null default now(),
  recorded_by      uuid,
  updated_at       timestamptz,
  updated_by       uuid,
  removed_at       timestamptz,
  removed_by       uuid,
  removed_reason   text,
  created_at       timestamptz not null default now()
);

create index if not exists injuries_encounter_idx
  on public.injuries (encounter_id, position) where removed_at is null;
create index if not exists injuries_encounter_all_idx
  on public.injuries (encounter_id);
create index if not exists injuries_patient_idx
  on public.injuries (patient_id);

comment on table public.injuries is
  'One injury found on a visit. Written by set_encounter_injuries (or from '
  'an encounter inserted with injuries); removed, never deleted. '
  'encounters.anatomical_injuries is the active rows, kept by '
  'refresh_encounter_injury_cache.';
comment on column public.injuries.region_code is
  'A BodyRegions code (lib/data/models/body_region.dart). Codes are '
  'persisted: changing one is a data migration.';
comment on column public.injuries.position is
  'Where it stands in the visit''s list, as the app last sent it.';

-- Only the removal, a content change through set_encounter_injuries, or an
-- MCI merge's move to the surviving patient change a row; a removal is for
-- good.
create or replace function public.injuries_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.removed_at is not null
     and (new.removed_at is distinct from old.removed_at
          or new.removed_reason is distinct from old.removed_reason) then
    raise exception 'A removed injury stays removed: record it again if it is there.'
      using errcode = 'check_violation';
  end if;
  if new.encounter_id is distinct from old.encounter_id
     or new.recorded_at is distinct from old.recorded_at
     or new.recorded_by is distinct from old.recorded_by
     or new.source is distinct from old.source then
    raise exception 'An injury keeps the visit, the time and the person it was recorded by.'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

drop trigger if exists injuries_guard on public.injuries;
create trigger injuries_guard
  before update on public.injuries
  for each row execute function public.injuries_guard();

-- ---------------------------------------------------------------------------
-- 2. RLS: read with the chart; no direct writes
-- ---------------------------------------------------------------------------
alter table public.injuries enable row level security;

drop policy if exists injuries_select on public.injuries;
create policy injuries_select on public.injuries
  for select using (
    (select public.is_active_user())
    and (select public.has_permission('view_patient_chart'))
  );

revoke all on public.injuries from anon;
revoke insert, update, delete on public.injuries from authenticated;
grant select on public.injuries to authenticated;

-- ---------------------------------------------------------------------------
-- 3. The cache
-- ---------------------------------------------------------------------------
-- The active rows, in the shape AnatomicalInjury.toMap writes, with the id.
create or replace function public.refresh_encounter_injury_cache(p_encounter_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform set_config('app.injury_cache', '1', true);
  update public.encounters e
     set anatomical_injuries = coalesce((
           select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                    'id', i.id,
                    'bodyRegion', i.body_region,
                    'regionCode', i.region_code,
                    'isPosterior', i.is_posterior,
                    'finding', i.finding,
                    'point', i.point,
                    'area', i.area))
                  order by i.position, i.recorded_at, i.id)
             from public.injuries i
            where i.encounter_id = p_encounter_id
              and i.removed_at is null), '[]'::jsonb)
   where e.id = p_encounter_id;
  perform set_config('app.injury_cache', '0', true);
end;
$$;

revoke all on function public.refresh_encounter_injury_cache(uuid) from public, anon, authenticated;

-- A write to the column from anywhere but the cache is ignored: the rows
-- are the record, and a stale copy of the encounter must not undo them.
create or replace function public.encounters_keep_injury_cache()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.anatomical_injuries is distinct from old.anatomical_injuries
     and coalesce(current_setting('app.injury_cache', true), '') <> '1' then
    new.anatomical_injuries := old.anatomical_injuries;
  end if;
  return new;
end;
$$;

revoke all on function public.encounters_keep_injury_cache() from public, anon;

drop trigger if exists encounters_keep_injury_cache on public.encounters;
create trigger encounters_keep_injury_cache
  before update of anatomical_injuries on public.encounters
  for each row execute function public.encounters_keep_injury_cache();

-- One element of the list, as a row's fields. A malformed id is replaced.
create or replace function public._injury_id(p_element jsonb)
returns uuid
language plpgsql
immutable
set search_path = public
as $$
begin
  return nullif(p_element ->> 'id', '')::uuid;
exception when invalid_text_representation then
  return null;
end;
$$;

revoke all on function public._injury_id(jsonb) from public, anon;

-- ---------------------------------------------------------------------------
-- 4. An encounter inserted with injuries (MCI intake, the visit form)
-- ---------------------------------------------------------------------------
create or replace function public.encounters_injuries_from_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.anatomical_injuries is null
     or jsonb_typeof(new.anatomical_injuries) <> 'array'
     or jsonb_array_length(new.anatomical_injuries) = 0 then
    return null;
  end if;

  insert into public.injuries (
    id, patient_id, encounter_id, region_code, body_region, is_posterior,
    finding, point, area, source, position, recorded_at, recorded_by
  )
  select coalesce(public._injury_id(e.value), gen_random_uuid()),
         new.patient_id, new.id,
         nullif(coalesce(e.value ->> 'regionCode', e.value ->> 'region_code'), ''),
         coalesce(e.value ->> 'bodyRegion', e.value ->> 'body_region', ''),
         coalesce((coalesce(e.value ->> 'isPosterior', e.value ->> 'is_posterior'))::boolean, false),
         coalesce(e.value ->> 'finding', ''),
         case when jsonb_typeof(e.value -> 'point') = 'object' then e.value -> 'point' end,
         case when jsonb_typeof(e.value -> 'area') = 'object' then e.value -> 'area' end,
         case when new.mci_incident_id is not null then 'mci_intake'
              when new.type = 'er' then 'er'
              else 'ward' end,
         (e.ordinality - 1)::int,
         now(),
         auth.uid()
    from jsonb_array_elements(new.anatomical_injuries) with ordinality e
   where jsonb_typeof(e.value) = 'object'
  on conflict (id) do nothing;

  perform public.refresh_encounter_injury_cache(new.id);
  return null;
end;
$$;

revoke all on function public.encounters_injuries_from_insert() from public, anon;

drop trigger if exists encounters_injuries_from_insert on public.encounters;
create trigger encounters_injuries_from_insert
  after insert on public.encounters
  for each row execute function public.encounters_injuries_from_insert();

-- ---------------------------------------------------------------------------
-- 5. Whether the visit's assessment is signed
-- ---------------------------------------------------------------------------
-- The initial assessment today; the trauma assessment joins it
-- (docs/trauma-assessment-design.md, phase 3).
create or replace function public.encounter_assessment_signed(p_encounter_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.clinical_entries c
     where c.encounter_id = p_encounter_id
       and c.type = 'initialAssessment'
       and c.status = 'signed');
$$;

revoke all on function public.encounter_assessment_signed(uuid) from public, anon;
grant execute on function public.encounter_assessment_signed(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Saving the visit's list
-- ---------------------------------------------------------------------------
create or replace function public.set_encounter_injuries(
  p_encounter_id uuid,
  p_injuries jsonb,
  p_removal_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_encounter public.encounters%rowtype;
  v_source text;
  v_reason text := nullif(trim(coalesce(p_removal_reason, '')), '');
  v_ids uuid[];
  v_needs_reason boolean;
begin
  if v_uid is null then
    raise exception 'Sign in to record injuries.' using errcode = '42501';
  end if;
  if not public.is_active_user()
     or not (public.has_permission('record_vitals') or public.has_permission('enter_progress_note')) then
    raise exception 'Recording injuries needs the record_vitals or enter_progress_note permission.'
      using errcode = '42501';
  end if;
  if p_injuries is null or jsonb_typeof(p_injuries) <> 'array' then
    raise exception 'Send the visit''s injuries as a list.' using errcode = '22023';
  end if;

  select * into v_encounter from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'That visit does not exist.' using errcode = 'P0002';
  end if;
  if public.encounter_is_closed(p_encounter_id) then
    raise exception 'This visit is closed, so its injuries are no longer changed. Revert the discharge to reopen it, or record them on the patient''s current visit.'
      using errcode = 'check_violation';
  end if;

  if exists (select 1 from jsonb_array_elements(p_injuries) e
              where jsonb_typeof(e.value) <> 'object'
                 or public._injury_id(e.value) is null) then
    raise exception 'Every injury needs its id.' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_array_elements(p_injuries) e
              where length(trim(coalesce(e.value ->> 'finding', ''))) = 0
                 or length(trim(coalesce(e.value ->> 'bodyRegion', ''))) = 0) then
    raise exception 'Every injury needs where it is and what was found.' using errcode = '22023';
  end if;

  v_ids := array(select public._injury_id(e.value) from jsonb_array_elements(p_injuries) e);
  if exists (select 1 from public.injuries i
              where i.id = any (v_ids) and i.encounter_id <> p_encounter_id) then
    raise exception 'An injury in the list belongs to another visit.' using errcode = '22023';
  end if;

  -- What the list leaves out is removed; with a reason where one is owed.
  select coalesce(bool_or(i.recorded_by is distinct from v_uid), false)
         or (count(*) > 0 and public.encounter_assessment_signed(p_encounter_id))
    into v_needs_reason
    from public.injuries i
   where i.encounter_id = p_encounter_id
     and i.removed_at is null
     and not (i.id = any (v_ids));
  if v_needs_reason and v_reason is null then
    raise exception 'Say why these injuries are taken off the list: one was recorded by someone else, or the assessment is signed.'
      using errcode = 'TR001';
  end if;

  update public.injuries i
     set removed_at = now(),
         removed_by = v_uid,
         removed_reason = v_reason
   where i.encounter_id = p_encounter_id
     and i.removed_at is null
     and not (i.id = any (v_ids));

  v_source := case when v_encounter.type = 'er' then 'er' else 'ward' end;

  -- New ids are recorded; known ones change only if what they say changed,
  -- and keep their place; a removed one stays removed.
  insert into public.injuries as i (
    id, patient_id, encounter_id, region_code, body_region, is_posterior,
    finding, point, area, source, position, recorded_at, recorded_by
  )
  select public._injury_id(e.value),
         v_encounter.patient_id, p_encounter_id,
         nullif(e.value ->> 'regionCode', ''),
         trim(e.value ->> 'bodyRegion'),
         coalesce((e.value ->> 'isPosterior')::boolean, false),
         trim(e.value ->> 'finding'),
         case when jsonb_typeof(e.value -> 'point') = 'object' then e.value -> 'point' end,
         case when jsonb_typeof(e.value -> 'area') = 'object' then e.value -> 'area' end,
         v_source,
         (e.ordinality - 1)::int,
         now(),
         v_uid
    from jsonb_array_elements(p_injuries) with ordinality e
  on conflict (id) do update
     set region_code  = excluded.region_code,
         body_region  = excluded.body_region,
         is_posterior = excluded.is_posterior,
         finding      = excluded.finding,
         point        = excluded.point,
         area         = excluded.area,
         position     = excluded.position,
         updated_at   = case when (i.region_code, i.body_region, i.is_posterior, i.finding, i.point, i.area)
                                  is distinct from
                                  (excluded.region_code, excluded.body_region, excluded.is_posterior,
                                   excluded.finding, excluded.point, excluded.area)
                             then now() else i.updated_at end,
         updated_by   = case when (i.region_code, i.body_region, i.is_posterior, i.finding, i.point, i.area)
                                  is distinct from
                                  (excluded.region_code, excluded.body_region, excluded.is_posterior,
                                   excluded.finding, excluded.point, excluded.area)
                             then v_uid else i.updated_by end
   where i.removed_at is null;

  perform public.refresh_encounter_injury_cache(p_encounter_id);
end;
$$;

revoke all on function public.set_encounter_injuries(uuid, jsonb, text) from public, anon;
grant execute on function public.set_encounter_injuries(uuid, jsonb, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Backfill: the lists already on file become rows, then the cache
-- ---------------------------------------------------------------------------
do $$
declare
  v_encounter uuid;
begin
  insert into public.injuries (
    id, patient_id, encounter_id, region_code, body_region, is_posterior,
    finding, point, area, source, position, recorded_at, recorded_by
  )
  select coalesce(public._injury_id(el.value), gen_random_uuid()),
         en.patient_id, en.id,
         nullif(coalesce(el.value ->> 'regionCode', el.value ->> 'region_code'), ''),
         coalesce(el.value ->> 'bodyRegion', el.value ->> 'body_region', ''),
         coalesce((coalesce(el.value ->> 'isPosterior', el.value ->> 'is_posterior'))::boolean, false),
         coalesce(el.value ->> 'finding', ''),
         case when jsonb_typeof(el.value -> 'point') = 'object' then el.value -> 'point' end,
         case when jsonb_typeof(el.value -> 'area') = 'object' then el.value -> 'area' end,
         'backfill',
         (el.ordinality - 1)::int,
         en."timestamp",
         null
    from public.encounters en
   cross join lateral jsonb_array_elements(en.anatomical_injuries) with ordinality el
   where en.anatomical_injuries is not null
     and jsonb_typeof(en.anatomical_injuries) = 'array'
     and jsonb_typeof(el.value) = 'object'
     and not exists (select 1 from public.injuries i where i.encounter_id = en.id)
  on conflict (id) do nothing;

  for v_encounter in select distinct encounter_id from public.injuries loop
    perform public.refresh_encounter_injury_cache(v_encounter);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 8. Realtime
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public'
          and tablename = 'injuries'
     ) then
    alter publication supabase_realtime add table public.injuries;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 9. Assertion: every list on file is its rows
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (
    select 1
      from public.encounters e
     where e.anatomical_injuries is not null
       and jsonb_typeof(e.anatomical_injuries) = 'array'
       and jsonb_array_length(e.anatomical_injuries)
           <> (select count(*) from public.injuries i
                where i.encounter_id = e.id and i.removed_at is null)
  ) then
    raise exception 'An encounter''s injury list does not match its rows.';
  end if;
end $$;
