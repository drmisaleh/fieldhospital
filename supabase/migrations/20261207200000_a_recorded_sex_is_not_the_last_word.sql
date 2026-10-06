-- Migration: 20261207200000_a_recorded_sex_is_not_the_last_word.sql
-- Description: A patient's recorded sex no longer decides on its own which
-- records their chart may hold.
--
-- Sex was the only gate on the female-only modules and on pregnancy: a
-- pregnancy could be recorded only for a patient recorded as female, and a
-- module limited to women could not be put on anyone else's chart at all.
-- 'other' is where the recorded sex does not settle the anatomy - an intersex
-- patient, a trans man - and a pregnant patient recorded as 'other' could
-- have no antenatal record. Every check that assumes "only a woman may be
-- pregnant" was also a safety check that went the lenient way for them.
--
--   - 'other' is never kept out by a module's sex: it may hold a pregnancy,
--     and Maternity comes with one exactly as for a woman.
--   - Every "may this patient be pregnant" check takes the stricter branch
--     for 'other': patient_childbearing_potential (RhD-negative blood for
--     the young, 20260916500000) now counts them.
--   - A module limited by sex may still be put on a chart it does not
--     usually belong to, with the clinician's reason (app). The reason is
--     kept with the chart in encounters.module_reasons and written into the
--     audit entry. Maternity is the exception: its records need a pregnancy,
--     which still cannot be recorded for a patient recorded as male - the
--     recorded sex is corrected first.
--
-- Redefines encounters_take_modules, encounters_audit_modules and
-- pregnancies_add_maternity from 20261205200000 (one change each, marked
-- by the column or the 'male' test), and pregnancies_guard and
-- patient_childbearing_potential from their live definitions. A later
-- redefinition of any of them starts from this file.
--
-- DATABASE IMPACT
--   encounters      + module_reasons jsonb not null default '{}'
--   functions       5 redefined, signatures unchanged; grants kept
--   triggers        encounters_take_modules also fires on module_reasons
--   RLS             no change (module_reasons inherits the encounters policies)

-- ---------------------------------------------------------------------------
-- 1. The reason a module is on a chart it does not usually belong to
-- ---------------------------------------------------------------------------
alter table public.encounters
  add column if not exists module_reasons jsonb not null default '{}'::jsonb;

comment on column public.encounters.module_reasons is
  'A clinician''s reason for a module on this chart, as {module key: text}. '
  'Required by the app where the module is not usually for this patient (a '
  'module limited by sex). Dropped when the module is taken off.';

-- ---------------------------------------------------------------------------
-- 2. Resolving and keeping a chart's modules: a pregnancy brings Maternity
--    to anyone not recorded as male, and reasons follow their module
-- ---------------------------------------------------------------------------
create or replace function public.encounters_take_modules()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_sources  jsonb := coalesce(new.module_sources, '{}'::jsonb);
  v_line     text[];
  v_key      text;
  v_pregnant boolean;
begin
  if new.modules is null then
    -- Opened, or reset by an older build: the line's modules and what the
    -- woman's record brings.
    select capabilities into v_line
      from public.service_lines where id = new.service_line_id;
    new.modules := coalesce(v_line, '{}');
    foreach v_key in array new.modules loop
      if coalesce(v_sources->>v_key, 'removed') = 'removed' then
        v_sources := v_sources || jsonb_build_object(v_key, 'line');
      end if;
    end loop;

    select exists (
      select 1
        from public.patients p
        join public.pregnancies pg on pg.patient_id = p.id
       where p.id = new.patient_id
         and p.gender <> 'male'
         and (pg.status = 'active'
              or (pg.status = 'delivered'
                  and (pg.ended_at is null
                       or pg.ended_at > now() - interval '42 days')))
    ) into v_pregnant;
    if v_pregnant
       and not ('maternity' = any (new.modules))
       and coalesce(v_sources->>'maternity', '') <> 'removed' then
      new.modules := new.modules || 'maternity'::text;
      v_sources := v_sources || '{"maternity": "record"}'::jsonb;
    end if;

  elsif tg_op = 'UPDATE'
        and old.service_line_id is null
        and new.service_line_id is not null then
    -- The line is known only now: its modules join, bar any taken off.
    select capabilities into v_line
      from public.service_lines where id = new.service_line_id;
    foreach v_key in array coalesce(v_line, '{}') loop
      if not (v_key = any (new.modules))
         and coalesce(v_sources->>v_key, '') <> 'removed' then
        new.modules := new.modules || v_key;
        v_sources := v_sources || jsonb_build_object(v_key, 'line');
      end if;
    end loop;
  end if;

  -- Every module on the chart has a reason; any other key is a removal.
  foreach v_key in array new.modules loop
    if coalesce(v_sources->>v_key, 'removed') = 'removed' then
      v_sources := v_sources || jsonb_build_object(v_key, 'manual');
    end if;
  end loop;
  for v_key in select jsonb_object_keys(v_sources) loop
    if not (v_key = any (new.modules)) then
      v_sources := v_sources || jsonb_build_object(v_key, 'removed');
    end if;
  end loop;

  new.module_sources := v_sources;

  -- A reason belongs to a module on the chart; one taken off loses it, so
  -- putting it back asks again.
  new.module_reasons := coalesce((
    select jsonb_object_agg(r.key, r.value)
      from jsonb_each(coalesce(new.module_reasons, '{}'::jsonb)) r
     where r.key = any (new.modules)
  ), '{}'::jsonb);
  return new;
end;
$$;

drop trigger if exists encounters_take_modules on public.encounters;
create trigger encounters_take_modules
  before insert or update of modules, module_sources, module_reasons, service_line_id
  on public.encounters
  for each row execute function public.encounters_take_modules();

-- ---------------------------------------------------------------------------
-- 3. The audit entry names the reason
-- ---------------------------------------------------------------------------
create or replace function public.encounters_audit_modules()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_before  text[] := case when tg_op = 'UPDATE' then coalesce(old.modules, '{}') else '{}' end;
  v_added   text[];
  v_removed text[];
  v_parts   text[] := '{}';
  v_uid     uuid := auth.uid();
  v_name    text;
begin
  select coalesce(array_agg(k order by k), '{}') into v_added
    from unnest(new.modules) k where not (k = any (v_before));
  select coalesce(array_agg(k order by k), '{}') into v_removed
    from unnest(v_before) k where not (k = any (new.modules));

  if cardinality(v_added) = 0 and cardinality(v_removed) = 0 then
    return null;
  end if;

  if cardinality(v_added) > 0 then
    v_parts := v_parts || ('Added ' || (
      select string_agg(
               coalesce(m.name, k) || ' (' ||
               case new.module_sources->>k
                 when 'line' then 'service line'
                 when 'record' then 'patient record'
                 when 'suggested' then 'suggestion'
                 else 'by hand'
               end ||
               coalesce(': ' || nullif(trim(new.module_reasons->>k), ''), '') ||
               ')', ', ' order by k)
        from unnest(v_added) k
        left join public.clinical_modules m on m.key = k));
  end if;
  if cardinality(v_removed) > 0 then
    v_parts := v_parts || ('Took off ' || (
      select string_agg(coalesce(m.name, k), ', ' order by k)
        from unnest(v_removed) k
        left join public.clinical_modules m on m.key = k));
  end if;

  if v_uid is not null then
    select name into v_name from public.profiles where id = v_uid;
  end if;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name,
     action, reason, changes)
  values
    ('encounters', new.id::text, 'modules_' || gen_random_uuid()::text, now(),
     coalesce(v_uid::text, 'system'), coalesce(v_name, 'System'),
     'modules', array_to_string(v_parts, '; '),
     jsonb_build_object('modules', jsonb_build_object(
       'from', array_to_string(v_before, ', '),
       'to', array_to_string(new.modules, ', '))));
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. A pregnancy recorded during a visit
-- ---------------------------------------------------------------------------
create or replace function public.pregnancies_add_maternity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status <> 'active'
     or (tg_op = 'UPDATE' and old.status = 'active') then
    return null;
  end if;

  update public.encounters e
     set modules = e.modules || 'maternity'::text,
         module_sources = e.module_sources || '{"maternity": "record"}'::jsonb
   where e.patient_id = new.patient_id
     and e.active_until > now()
     and not ('maternity' = any (e.modules))
     and coalesce(e.module_sources->>'maternity', '') <> 'removed'
     and exists (select 1 from public.patients p
                  where p.id = new.patient_id and p.gender <> 'male');
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Who may have a pregnancy recorded
-- ---------------------------------------------------------------------------
create or replace function public.pregnancies_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'INSERT' or new.patient_id is distinct from old.patient_id then
    if (select gender from public.patients where id = new.patient_id)
         is distinct from 'female'
       and (select gender from public.patients where id = new.patient_id)
         is distinct from 'other' then
      raise exception 'A pregnancy cannot be recorded for a patient recorded as male. If the recorded sex is wrong, correct it first.'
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

-- ---------------------------------------------------------------------------
-- 6. Childbearing potential, for the blood bank: the stricter branch
-- ---------------------------------------------------------------------------
create or replace function public.patient_childbearing_potential(p_patient_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select p.gender in ('female', 'other')
       and p.date_of_birth > (current_date - interval '50 years')
      from public.patients p
     where p.id = p_patient_id
  ), false);
$$;

comment on function public.patient_childbearing_potential(uuid) is
  'True for a patient recorded as female or other and under 50: an '
  'RhD-positive cellular unit is refused outright, not warned about. Other '
  'counts because the recorded sex does not settle it, and the stricter '
  'branch is the safe one.';
