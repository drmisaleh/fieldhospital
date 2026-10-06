-- Migration: 20261208200000_a_module_may_keep_a_register.sql
-- Description: A module an administrator adds may keep a register of the
-- patients it follows between visits, without new code.
--
-- The six pathways (pregnancy, stoma, stump, physiotherapy, MHPSS,
-- fracture) are each a table and a page of their own. A module added in
-- Settings - Wound care, Chronic disease - could document a visit but could
-- not say "this patient is on our list, in this phase, next seen on this
-- date", so a diabetic followed for years or a chronic wound dressed for
-- months existed only as a string of unconnected visits.
--
--   - clinical_modules.keeps_register says a composed module keeps one, and
--     register_phases names its phases in order ("Newly diagnosed",
--     "Controlled", "Not controlled"). A built-in module has its own
--     pathway and never keeps one of these.
--   - module_episodes is one patient's entry on one module's register:
--     its status (active, paused, closed, lost to follow-up), its phase,
--     when they are next due, why they were enrolled, and - once it ends -
--     why and with what outcome. A register may never end (a chronic
--     disease); an entry then simply stays active.
--   - One open entry per patient per module: enrolling twice is refused.
--   - An entry ends only with a reason. Every change of status, phase or
--     next due date is written to audit_events (entity 'module_episodes').
--   - Chronic disease and Wound care are seeded to keep one, while their
--     rows still hold the defaults.
--
-- DATABASE IMPACT
--   clinical_modules  + keeps_register boolean not null default false
--                     + register_phases text[] not null default '{}'
--                     check: a built-in module keeps none
--   table  module_episodes   new; chart data like the fracture tables: read
--          with view_patient_chart, written with record_vitals or
--          enter_progress_note, deleted with delete_records; patient_id so
--          merge_mci_patient's sweep moves it
--   func   module_episodes_guard (trigger): updated_at, the module keeps a
--          register, the phase is one of its phases, an end has a reason
--   func   module_episodes_audit (trigger, security definer): audit_events;
--          execute revoked from public/anon
--   index  module_episodes_one_open (unique, patient_id + module, open only)
--   realtime  module_episodes joins supabase_realtime
--   data   clinical_modules: chronic_disease, wound_care keep a register
--   breaking  none

-- ---------------------------------------------------------------------------
-- 1. Which modules keep a register, and its phases
-- ---------------------------------------------------------------------------
alter table public.clinical_modules
  add column if not exists keeps_register boolean not null default false,
  add column if not exists register_phases text[] not null default '{}';

alter table public.clinical_modules
  drop constraint if exists clinical_modules_built_in_keeps_no_register;
alter table public.clinical_modules
  add constraint clinical_modules_built_in_keeps_no_register
  check (not (is_built_in and keeps_register));

comment on column public.clinical_modules.keeps_register is
  'A composed module that follows patients between visits: its patients '
  'are entered on module_episodes. A built-in module has its own pathway.';
comment on column public.clinical_modules.register_phases is
  'The phases of the module''s register, in order. Empty: the register has '
  'no phases.';

-- ---------------------------------------------------------------------------
-- 2. module_episodes
-- ---------------------------------------------------------------------------
create table if not exists public.module_episodes (
  id               uuid primary key default gen_random_uuid(),
  patient_id       uuid not null references public.patients (id),
  module           text not null references public.clinical_modules (key),
  -- The visit it was entered from, if any.
  encounter_id     uuid references public.encounters (id),
  status           text not null default 'active'
                   check (status in ('active', 'paused', 'closed', 'lostToFollowUp')),
  phase            text,
  next_due         date,
  enrolled_for     text,
  closure_reason   text,
  outcome          text,
  notes            text,
  created_by       uuid default auth.uid(),
  created_by_name  text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz,
  ended_at         timestamptz
);

create index if not exists module_episodes_patient_idx
  on public.module_episodes (patient_id);
create unique index if not exists module_episodes_one_open
  on public.module_episodes (patient_id, module) where ended_at is null;

comment on table public.module_episodes is
  'One patient''s entry on a composed module''s register (clinical_modules.'
  'keeps_register). One open entry per patient per module; ended, with a '
  'reason, when closed or lost to follow-up.';

-- ---------------------------------------------------------------------------
-- 3. Guard
-- ---------------------------------------------------------------------------
create or replace function public.module_episodes_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_keeps  boolean;
  v_phases text[];
begin
  select keeps_register, register_phases into v_keeps, v_phases
    from public.clinical_modules where key = new.module;
  if tg_op = 'INSERT' and not coalesce(v_keeps, false) then
    raise exception 'The % module keeps no register.', new.module
      using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' then
    if new.patient_id is distinct from old.patient_id
       or new.module is distinct from old.module then
      raise exception 'A register entry stays with its patient and module.'
        using errcode = '23514';
    end if;
    new.updated_at := now();
  end if;

  -- Checked only when the phase is set: an administrator may rename or drop
  -- a phase later, and the entries already in it must still save.
  new.phase := nullif(trim(new.phase), '');
  if new.phase is not null and cardinality(v_phases) > 0
     and (tg_op = 'INSERT' or new.phase is distinct from old.phase)
     and not (new.phase = any (v_phases)) then
    raise exception 'The register has no phase "%".', new.phase
      using errcode = '23514';
  end if;

  if new.status in ('closed', 'lostToFollowUp') then
    if nullif(trim(new.closure_reason), '') is null then
      raise exception 'A register entry ends with a reason.'
        using errcode = '23514';
    end if;
    new.ended_at := coalesce(new.ended_at, now());
  else
    -- Reopened: no longer ended, and the old reason no longer applies.
    new.ended_at := null;
    new.closure_reason := null;
    new.outcome := null;
  end if;
  return new;
end;
$$;

drop trigger if exists module_episodes_guard on public.module_episodes;
create trigger module_episodes_guard
  before insert or update on public.module_episodes
  for each row execute function public.module_episodes_guard();

-- ---------------------------------------------------------------------------
-- 4. Audit
-- ---------------------------------------------------------------------------
create or replace function public.module_episodes_audit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_changes jsonb := '{}'::jsonb;
  v_uid     uuid := auth.uid();
  v_name    text;
  v_action  text;
begin
  if tg_op = 'INSERT' then
    v_action := 'enrol';
    v_changes := jsonb_build_object('status', jsonb_build_object('to', new.status));
  else
    v_action := 'update';
    if new.status is distinct from old.status then
      v_changes := v_changes || jsonb_build_object('status',
        jsonb_build_object('from', old.status, 'to', new.status));
    end if;
    if new.phase is distinct from old.phase then
      v_changes := v_changes || jsonb_build_object('phase',
        jsonb_build_object('from', old.phase, 'to', new.phase));
    end if;
    if new.next_due is distinct from old.next_due then
      v_changes := v_changes || jsonb_build_object('next_due',
        jsonb_build_object('from', old.next_due, 'to', new.next_due));
    end if;
    if v_changes = '{}'::jsonb then
      return null;
    end if;
  end if;

  if v_uid is not null then
    select name into v_name from public.profiles where id = v_uid;
  end if;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name,
     action, reason, changes)
  values
    ('module_episodes', new.id::text, 'episode_' || gen_random_uuid()::text,
     now(), coalesce(v_uid::text, 'system'), coalesce(v_name, 'System'),
     v_action,
     case when tg_op = 'INSERT' then new.enrolled_for else new.closure_reason end,
     v_changes);
  return null;
end;
$$;

drop trigger if exists module_episodes_audit on public.module_episodes;
create trigger module_episodes_audit
  after insert or update of status, phase, next_due
  on public.module_episodes
  for each row execute function public.module_episodes_audit();

revoke execute on function public.module_episodes_audit() from public, anon;

-- ---------------------------------------------------------------------------
-- 5. RLS: chart data, as the fracture tables
-- ---------------------------------------------------------------------------
alter table public.module_episodes enable row level security;

drop policy if exists module_episodes_select on public.module_episodes;
create policy module_episodes_select on public.module_episodes
  for select using (public.is_active_user()
                    and public.has_permission('view_patient_chart'));

drop policy if exists module_episodes_insert on public.module_episodes;
create policy module_episodes_insert on public.module_episodes
  for insert with check (public.has_permission('record_vitals')
                         or public.has_permission('enter_progress_note'));

drop policy if exists module_episodes_update on public.module_episodes;
create policy module_episodes_update on public.module_episodes
  for update using (public.has_permission('record_vitals')
                    or public.has_permission('enter_progress_note'));

drop policy if exists module_episodes_delete on public.module_episodes;
create policy module_episodes_delete on public.module_episodes
  for delete using (public.has_permission('delete_records'));

grant select, insert, update, delete on public.module_episodes to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Realtime: the register and the queue follow an entry as it changes
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    return;
  end if;
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public'
       and tablename = 'module_episodes'
  ) then
    alter publication supabase_realtime add table public.module_episodes;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 7. The hospital's own modules that follow patients
-- ---------------------------------------------------------------------------
update public.clinical_modules m
   set keeps_register = true,
       register_phases = v.phases
  from (values
    ('chronic_disease', array['Newly diagnosed', 'Controlled', 'Not controlled']),
    ('wound_care', array['Acute', 'Granulating', 'Epithelialising'])
  ) as v(key, phases)
 where m.key = v.key
   and not m.is_built_in
   and not m.keeps_register
   and m.register_phases = '{}';
