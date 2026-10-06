-- Migration: 20261205200000_a_charts_modules_are_kept_with_it.sql
-- Description: A chart keeps the clinical modules it was given. They are
-- resolved when the chart is opened, stored on it with the reason each is
-- there, and every change after that is in the audit trail.
--
-- Until now encounters.modules was NULL on almost every chart, meaning
-- "whatever the service line carries" - read live, every time the chart was
-- drawn (20260916200000). So a change to a line in Settings reached back into
-- every chart ever opened on it: take Physiotherapy off Orthopaedics and a
-- discharged patient's physiotherapy tab disappeared with it. The records
-- were never lost, but a signed chart no longer showed what its authors saw.
--
--   - encounters.modules is resolved when the chart is created: the line's
--     modules, plus Maternity when the woman has a pregnancy on file (what
--     the app used to add live). NULL is no longer stored; a NULL written by
--     an older build ("follow the line again") is resolved the same way.
--   - A chart opened before its line was known takes the line's modules when
--     the line is first set. A transfer from one line to another changes
--     nothing by itself: the app offers the new line's modules instead.
--   - encounters.module_sources says why each module is there:
--       line       the service line's default when the chart was opened
--       record     the patient's own record (a pregnancy on file)
--       suggested  a suggestion the clinician accepted
--       manual     added by hand
--       removed    taken off by a clinician: not offered again, and not put
--                  back by the line or the record
--     Kept consistent here, so an older build that writes modules alone
--     cannot leave a module without a reason or a removal unrecorded.
--   - A pregnancy recorded during a visit adds Maternity to the woman's open
--     charts, as the live rule did; a closed chart is never touched.
--   - Every change to a chart's modules, and the set it was opened with, is
--     written to audit_events (entity 'encounters', action 'modules').
--   - Existing charts are frozen as they show today: a NULL one takes its
--     line's modules and, for a woman with a current pregnancy, Maternity.
--     A chart that already had its own set keeps it, each module marked
--     'manual'.
--
-- DATABASE IMPACT
--   encounters      + module_sources jsonb not null default '{}';
--                   modules backfilled, then not null
--   triggers        encounters_take_modules (before insert/update),
--                   encounters_audit_modules (after insert/update),
--                   pregnancies_add_maternity (after insert/update of status)
--   functions       encounters_take_modules, encounters_audit_modules,
--                   pregnancies_add_maternity - trigger functions, the last
--                   two security definer (they write audit_events and the
--                   woman's open charts); execute revoked from public/anon
--   RLS             no change: module_sources inherits the encounters
--                   policies; audit_events stays readable with
--                   view_audit_logs only
--   realtime        encounters is already published; the new column flows

-- ---------------------------------------------------------------------------
-- 1. Why each module is on the chart
-- ---------------------------------------------------------------------------
alter table public.encounters
  add column if not exists module_sources jsonb not null default '{}'::jsonb;

comment on column public.encounters.module_sources is
  'Why each clinical module is on this chart, as {module key: source}: line, '
  'record, suggested or manual; removed for one a clinician took off. Kept '
  'consistent with modules by encounters_take_modules.';

-- ---------------------------------------------------------------------------
-- 2. Resolving and keeping a chart's modules
--
-- Named to fire after encounters_sync_unit (triggers of one timing fire in
-- name order), which fills service_line_id from the parent visit on insert.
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
         and p.gender = 'female'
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
  return new;
end;
$$;

drop trigger if exists encounters_take_modules on public.encounters;
create trigger encounters_take_modules
  before insert or update of modules, module_sources, service_line_id
  on public.encounters
  for each row execute function public.encounters_take_modules();

revoke execute on function public.encounters_take_modules() from public, anon;

-- ---------------------------------------------------------------------------
-- 3. The audit trail
--
-- Fires on the same columns as encounters_take_modules, not on modules
-- alone: setting a chart's line for the first time adds modules without the
-- statement naming that column.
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
               end || ')', ', ' order by k)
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

drop trigger if exists encounters_audit_modules on public.encounters;
create trigger encounters_audit_modules
  after insert or update of modules, module_sources, service_line_id
  on public.encounters
  for each row execute function public.encounters_audit_modules();

revoke execute on function public.encounters_audit_modules() from public, anon;

-- ---------------------------------------------------------------------------
-- 4. A pregnancy recorded during a visit brings Maternity to her open charts
--
-- Security definer: whoever records the pregnancy may not hold
-- edit_encounter, and the live rule this replaces needed no permission.
-- Only open charts (active_until in the future), only where nobody took
-- Maternity off.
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
                  where p.id = new.patient_id and p.gender = 'female');
  return null;
end;
$$;

drop trigger if exists pregnancies_add_maternity on public.pregnancies;
create trigger pregnancies_add_maternity
  after insert or update of status
  on public.pregnancies
  for each row execute function public.pregnancies_add_maternity();

revoke execute on function public.pregnancies_add_maternity() from public, anon;

-- ---------------------------------------------------------------------------
-- 5. Existing charts, frozen as they show today
-- ---------------------------------------------------------------------------
-- Naming the column fires encounters_take_modules, which resolves the NULL;
-- encounters_audit_modules records the set each chart was given.
update public.encounters set modules = null where modules is null;

-- A chart with a set of its own: each module was a clinician's decision.
update public.encounters
   set module_sources = module_sources
 where module_sources = '{}'::jsonb and cardinality(modules) > 0;

alter table public.encounters alter column modules set not null;

comment on column public.encounters.modules is
  'The clinical modules on this chart, as clinical_modules keys. Resolved '
  'when the chart is opened (the line''s modules, and Maternity for a '
  'pregnancy on file) and kept: a later change to the line does not reach '
  'it. A NULL written is resolved again, never stored. Why each is there: '
  'module_sources.';

-- ---------------------------------------------------------------------------
-- 6. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from public.encounters where modules is null) then
    raise exception 'Every chart should now hold its modules.';
  end if;
  if exists (
    select 1 from public.encounters e, unnest(e.modules) k
     where coalesce(e.module_sources->>k, 'removed') = 'removed'
  ) then
    raise exception 'Every module on a chart should say why it is there.';
  end if;
end $$;
