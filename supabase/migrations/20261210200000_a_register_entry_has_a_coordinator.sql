-- Migration: 20261210200000_a_register_entry_has_a_coordinator.sql
-- Description: Each entry on a module's register names the member of staff
-- who coordinates it, and each register may name the one who usually does.
--
-- A register (20261208200000) said where a patient stood and when they were
-- next due, but not who was following them up. An overdue review that is
-- everybody's is nobody's: the NCD nurse, the wound-care nurse, the doctor
-- running the clinic is who a missed review goes to.
--
--   - module_episodes.coordinator_id: the coordinator of this entry.
--   - clinical_modules.register_coordinator_id: the register's usual one;
--     an entry enrolled without a coordinator takes it.
--   - A coordinator named or changed must be an active member of staff. One
--     who has since left stays named on the entries they held, so whoever
--     reads the list sees whose they were.
--   - A change of coordinator is written to audit_events with the others.
--
-- Redefines module_episodes_guard and module_episodes_audit from
-- 20261208200000; a later redefinition starts from this file.
--
-- DATABASE IMPACT
--   module_episodes   + coordinator_id uuid references profiles, on delete
--                     set null; index for "my patients"
--   clinical_modules  + register_coordinator_id uuid references profiles,
--                     on delete set null
--   functions  module_episodes_guard, module_episodes_audit redefined,
--              signatures unchanged; execute stays revoked from anon
--   trigger    module_episodes_audit also fires on coordinator_id
--   RLS        no change: the new columns inherit their tables' policies

-- ---------------------------------------------------------------------------
-- 1. Columns
-- ---------------------------------------------------------------------------
alter table public.module_episodes
  add column if not exists coordinator_id uuid
    references public.profiles (id) on delete set null;
create index if not exists module_episodes_coordinator_idx
  on public.module_episodes (coordinator_id) where ended_at is null;
comment on column public.module_episodes.coordinator_id is
  'The member of staff coordinating this entry: who an overdue review is '
  'for. Defaults to the register''s (clinical_modules.register_coordinator_id).';

alter table public.clinical_modules
  add column if not exists register_coordinator_id uuid
    references public.profiles (id) on delete set null;
comment on column public.clinical_modules.register_coordinator_id is
  'Who usually coordinates this module''s register; an entry enrolled '
  'without a coordinator takes them.';

-- ---------------------------------------------------------------------------
-- 2. Guard: the default, and only active staff
-- ---------------------------------------------------------------------------
create or replace function public.module_episodes_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_keeps    boolean;
  v_phases   text[];
  v_default  uuid;
begin
  select keeps_register, register_phases, register_coordinator_id
    into v_keeps, v_phases, v_default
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

  -- Enrolled without a coordinator: the register's own, if it has one.
  if tg_op = 'INSERT' and new.coordinator_id is null then
    new.coordinator_id := v_default;
  end if;
  -- A coordinator named now must be someone still working here; one who
  -- has since left stays named on the entries they held.
  if new.coordinator_id is not null
     and (tg_op = 'INSERT' or new.coordinator_id is distinct from old.coordinator_id)
     and not exists (select 1 from public.profiles p
                      where p.id = new.coordinator_id and p.is_active) then
    raise exception 'The coordinator must be an active member of staff.'
      using errcode = '23514';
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

-- ---------------------------------------------------------------------------
-- 3. Audit: a change of coordinator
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
    if new.coordinator_id is not null then
      v_changes := v_changes || jsonb_build_object('coordinator', jsonb_build_object(
        'to', (select name from public.profiles where id = new.coordinator_id)));
    end if;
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
    if new.coordinator_id is distinct from old.coordinator_id then
      v_changes := v_changes || jsonb_build_object('coordinator',
        jsonb_build_object(
          'from', (select name from public.profiles where id = old.coordinator_id),
          'to', (select name from public.profiles where id = new.coordinator_id)));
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
  after insert or update of status, phase, next_due, coordinator_id
  on public.module_episodes
  for each row execute function public.module_episodes_audit();
