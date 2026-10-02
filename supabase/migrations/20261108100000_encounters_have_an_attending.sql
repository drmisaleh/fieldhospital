-- Migration: 20261108100000_encounters_have_an_attending.sql
-- Description: Every encounter has an attending - the clinician answerable
-- for it - who is whoever opened it until it is handed over.
--
-- Nothing in the schema said who an encounter belonged to. created_by is the
-- nearest thing, but it is a legacy text column (a uuid or, in old rows, a
-- name), it never changes on a handover, and the ER doctor who opened a visit
-- is not the one answerable for the ward stay it became. The first consumer
-- is the follow-up reminder (20261109100000): a follow-up nobody has closed a
-- day after it fell due goes to the attending of the encounter that ordered
-- it.
--
--   - encounters.attending_id, backfilled from created_by where that names a
--     staff profile;
--   - on insert it defaults to the creator (created_by, else the caller);
--   - it changes only through set_encounter_attending, which a guard trigger
--     enforces: the app's whole-row encounter update must not be able to
--     write back a stale attending and undo a handover;
--   - attending_set_at / attending_set_by say who handed it over, and when.

-- ---------------------------------------------------------------------------
-- 1. Columns and backfill.
-- ---------------------------------------------------------------------------
alter table public.encounters
  add column if not exists attending_id uuid references public.profiles (id),
  add column if not exists attending_set_at timestamptz,
  add column if not exists attending_set_by uuid references public.profiles (id);

comment on column public.encounters.attending_id is
  'The clinician answerable for this encounter. Defaults to its creator; '
  'changed only by set_encounter_attending.';

create index if not exists encounters_attending_id_idx
  on public.encounters (attending_id);

-- Backfill before the guard exists. No session user here, so
-- guard_encounter_transitions lets the update through untouched.
update public.encounters e
   set attending_id = p.id
  from public.profiles p
 where e.attending_id is null
   and p.id = public.try_uuid(e.created_by);

-- ---------------------------------------------------------------------------
-- 2. Guard: default on insert, refuse a direct change.
-- ---------------------------------------------------------------------------
create or replace function public.guard_encounter_attending()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_creator uuid;
begin
  if tg_op = 'INSERT' then
    if new.attending_id is null then
      v_creator := coalesce(public.try_uuid(new.created_by), auth.uid());
      if exists (select 1 from public.profiles where id = v_creator) then
        new.attending_id := v_creator;
      end if;
    end if;
    return new;
  end if;

  if new.attending_id is distinct from old.attending_id
     and auth.uid() is not null
     and coalesce(current_setting('app.attending_encounter', true), '') <> new.id::text then
    raise exception
      'The attending is changed with set_encounter_attending, not by editing the encounter.';
  end if;

  return new;
end;
$$;

revoke execute on function public.guard_encounter_attending() from public, anon;

drop trigger if exists encounters_guard_attending on public.encounters;
create trigger encounters_guard_attending
  before insert or update of attending_id on public.encounters
  for each row execute function public.guard_encounter_attending();

-- ---------------------------------------------------------------------------
-- 3. set_encounter_attending: the one way to hand an encounter over.
-- ---------------------------------------------------------------------------
create or replace function public.set_encounter_attending(
  p_encounter_id uuid,
  p_attending_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Changing the attending requires a signed-in user.'
      using errcode = '42501';
  end if;

  if not public.has_permission('create_clinical_plan') then
    raise exception 'You do not have permission to change the attending.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id;
  end if;

  if p_attending_id is null then
    raise exception 'An encounter always has an attending; choose who takes it over.';
  end if;

  -- The attending is someone who writes plans: an active clinician with
  -- create_clinical_plan, named directly rather than through has_permission(),
  -- which only ever asks about the caller.
  if not (p_attending_id = any (public.users_with_permission('create_clinical_plan'))) then
    raise exception 'The attending must be an active clinician who writes plans.';
  end if;

  if v_enc.attending_id is not distinct from p_attending_id then
    return;
  end if;

  perform set_config('app.attending_encounter', p_encounter_id::text, true);

  update public.encounters
     set attending_id     = p_attending_id,
         attending_set_at = now(),
         attending_set_by = auth.uid()
   where id = p_encounter_id;

  perform set_config('app.attending_encounter', '', true);

  -- The new attending hears about it; a handover nobody was told of is not
  -- one. notify_users skips the caller, so taking it over yourself is quiet.
  perform public.notify_users(
    p_recipients    => array[p_attending_id],
    p_category      => 'attending_handover',
    p_severity      => 'info',
    p_title         => 'You are now the attending',
    p_body          => 'An encounter was handed over to you.',
    p_dedupe_suffix => p_encounter_id::text || ':' || extract(epoch from now())::bigint::text,
    p_patient_id    => v_enc.patient_id,
    p_encounter_id  => p_encounter_id,
    p_source_table  => 'encounters',
    p_source_id     => p_encounter_id,
    p_action_route  => '/encounters/' || p_encounter_id::text
  );
end;
$$;

comment on function public.set_encounter_attending(uuid, uuid) is
  'Hands an encounter over to another clinician (create_clinical_plan), and '
  'tells them.';

revoke execute on function public.set_encounter_attending(uuid, uuid) from public, anon;
grant execute on function public.set_encounter_attending(uuid, uuid) to authenticated;
