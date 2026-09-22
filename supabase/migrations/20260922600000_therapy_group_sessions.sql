-- Migration: 20260922600000_therapy_group_sessions.sql
-- Description: Group work, for both therapy disciplines.
--
-- An amputee gait class and a bereavement group are the same shape, so they
-- share a table discriminated by discipline rather than getting four
-- near-identical ones.
--
-- THE HEADCOUNT IS MANDATORY; THE NAMES ARE NOT
--
-- Most group work in a field hospital has no patient list. A counsellor runs
-- a psychoeducation session for forty displaced people sitting under a tarpaulin
-- after a mass casualty; a physiotherapist runs a weekly class for whoever
-- turns up. None of them are registered, several are not patients of this
-- hospital at all, and demanding a roster would mean either inventing patient
-- records or not recording the work.
--
-- So attendee_count is not null and names are optional. Attaching a named
-- patient is the exception, and it is what lets that person's own chart show
-- "attended the bereavement group on the 14th".
--
-- A GROUP IS NEVER AN ENCOUNTER
--
-- There is no encounter_id on therapy_group_sessions and there will not be.
-- The session did not happen to one patient, so there is no visit it could
-- belong to. Naming a patient writes an ordinary physio_sessions or
-- mhpss_sessions row carrying group_session_id, which is what keeps every
-- chart's contact log a single table and leaves the seal's machinery
-- untouched.
--
-- WHO MAY SEE A ROSTER
--
-- A patient's own contact and their own roster entry are different facts. The
-- first says "this person was supported on Tuesday", which their treating
-- team is meant to know. The second says "these eleven people were in the
-- bereavement group together", which is a disclosure about eleven people to
-- anyone who opens any one of their charts.
--
-- So physiotherapy attendance is ordinary clinical information, and MHPSS
-- attendance is visible only to MHPSS and to a named safety contact. The
-- patient's own chart is unaffected either way: the contact row is what it
-- renders, and that stays where it was.
--
-- There is no per-patient narrative on a group row. A counsellor who needs to
-- record something about one person writes it on that person's contact,
-- behind the seal, where it was always going to belong. `notes` here is about
-- how the session ran.
--
-- DATABASE IMPACT
--   table therapy_group_sessions     new; 3 indexes
--   table therapy_group_attendance   new; 2 indexes; unique per patient/group
--   physio_sessions.group_session_id new nullable column + index
--   mhpss_sessions.group_session_id  new nullable column + index
--   RLS                              new; MHPSS rosters gated strictly
--   realtime                         both new tables, replica identity full
--   data migration                   none
--   breaking                         no

-- ---------------------------------------------------------------------------
-- 1. The session
-- ---------------------------------------------------------------------------
create table if not exists public.therapy_group_sessions (
  id               uuid primary key default gen_random_uuid(),

  discipline       text not null
                   check (discipline in ('physio', 'mhpss')),

  title            text not null,
  group_type       text not null default 'other'
                   check (group_type in ('gaitClass', 'exerciseClass',
                                         'carerTraining', 'bereavement',
                                         'psychoeducation', 'childrenActivity',
                                         'carerSupport', 'communityMeeting',
                                         'other')),

  held_at          timestamptz not null default now(),
  location         text,

  facilitator_id   uuid references public.profiles (id),
  facilitator_name text,

  -- Always recorded, even when nobody present has a patient record. This is
  -- the number the programme is reported on, and the only number most group
  -- work generates.
  attendee_count   int not null default 0 check (attendee_count >= 0),

  topics           text[] not null default '{}',

  -- How the session ran: what worked, what the room was like, whether the
  -- interpreter turned up. Never about one person -- that belongs on that
  -- person's own contact, behind the seal.
  notes            text,

  created_by       uuid default auth.uid(),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz,
  history          jsonb not null default '[]'::jsonb
);

create index if not exists therapy_group_sessions_discipline_idx
  on public.therapy_group_sessions (discipline, held_at desc);
create index if not exists therapy_group_sessions_facilitator_idx
  on public.therapy_group_sessions (facilitator_id, held_at desc);
create index if not exists therapy_group_sessions_type_idx
  on public.therapy_group_sessions (group_type, held_at desc);

comment on table public.therapy_group_sessions is
  'A group run by physiotherapy or MHPSS. The headcount is mandatory and the '
  'roster optional: most group work in a field hospital has no patient list.';

-- ---------------------------------------------------------------------------
-- 2. Who was named
-- ---------------------------------------------------------------------------
create table if not exists public.therapy_group_attendance (
  id               uuid primary key default gen_random_uuid(),
  group_session_id uuid not null
                   references public.therapy_group_sessions (id) on delete cascade,
  patient_id       uuid not null references public.patients (id),

  -- The course this attendance counts towards, when there is one. Nullable:
  -- somebody can come to a class without a case file being open.
  episode_id       uuid,

  attended         boolean not null default true,
  created_by       uuid default auth.uid(),
  created_at       timestamptz not null default now(),

  -- One row per patient per group. Naming somebody twice is a slip, not a
  -- second attendance.
  constraint therapy_group_attendance_once unique (group_session_id, patient_id)
);

create index if not exists therapy_group_attendance_group_idx
  on public.therapy_group_attendance (group_session_id);
create index if not exists therapy_group_attendance_patient_idx
  on public.therapy_group_attendance (patient_id, created_at desc);

-- ---------------------------------------------------------------------------
-- 3. The link from a contact back to its group
--
-- Deferred from 20260922200000 and 20260922300000, which could not reference
-- a table that did not exist yet.
-- ---------------------------------------------------------------------------
alter table public.physio_sessions
  add column if not exists group_session_id uuid
  references public.therapy_group_sessions (id) on delete set null;

alter table public.mhpss_sessions
  add column if not exists group_session_id uuid
  references public.therapy_group_sessions (id) on delete set null;

create index if not exists physio_sessions_group_idx
  on public.physio_sessions (group_session_id) where group_session_id is not null;
create index if not exists mhpss_sessions_group_idx
  on public.mhpss_sessions (group_session_id) where group_session_id is not null;

comment on column public.mhpss_sessions.group_session_id is
  'The group this contact happened in, when it happened in one. The contact '
  'stays visible to the treating team as any other; the roster does not.';

-- on delete set null, not cascade: deleting a group record must not delete
-- the contacts that happened in it. The patient was still seen.

-- ---------------------------------------------------------------------------
-- 4. RLS
-- ---------------------------------------------------------------------------
alter table public.therapy_group_sessions enable row level security;
alter table public.therapy_group_attendance enable row level security;

-- The activity itself is service data: how many groups ran, of what kind, by
-- whom. Nothing in a row identifies a patient.
drop policy if exists therapy_group_sessions_select on public.therapy_group_sessions;
create policy therapy_group_sessions_select on public.therapy_group_sessions
  for select using (public.is_active_user());

drop policy if exists therapy_group_sessions_insert on public.therapy_group_sessions;
create policy therapy_group_sessions_insert on public.therapy_group_sessions
  for insert with check (
    public.has_permission('record_physio_session')
    or public.has_permission('record_mhpss_session')
  );

drop policy if exists therapy_group_sessions_update on public.therapy_group_sessions;
create policy therapy_group_sessions_update on public.therapy_group_sessions
  for update using (
    public.has_permission('record_physio_session')
    or public.has_permission('record_mhpss_session')
  );

drop policy if exists therapy_group_sessions_delete on public.therapy_group_sessions;
create policy therapy_group_sessions_delete on public.therapy_group_sessions
  for delete using (public.has_permission('delete_records'));

-- The roster is the sensitive half. "These eleven people were in the
-- bereavement group together" is a disclosure about eleven people to anybody
-- who opens any one of their charts, so an MHPSS roster stays inside MHPSS.
-- A physiotherapy class list is ordinary clinical information.
drop policy if exists therapy_group_attendance_select on public.therapy_group_attendance;
create policy therapy_group_attendance_select on public.therapy_group_attendance
  for select using (
    public.is_active_user()
    and (
      exists (
        select 1 from public.therapy_group_sessions g
         where g.id = therapy_group_attendance.group_session_id
           and g.discipline = 'physio'
      )
      or public.has_permission_strict('read_mhpss_note')
      or exists (
        select 1 from public.mhpss_episodes e
         where e.id = therapy_group_attendance.episode_id
           and e.safety_contact_id = auth.uid()
      )
    )
  );

drop policy if exists therapy_group_attendance_insert on public.therapy_group_attendance;
create policy therapy_group_attendance_insert on public.therapy_group_attendance
  for insert with check (
    public.has_permission('record_physio_session')
    or public.has_permission('record_mhpss_session')
  );

drop policy if exists therapy_group_attendance_update on public.therapy_group_attendance;
create policy therapy_group_attendance_update on public.therapy_group_attendance
  for update using (
    public.has_permission('record_physio_session')
    or public.has_permission('record_mhpss_session')
  );

drop policy if exists therapy_group_attendance_delete on public.therapy_group_attendance;
create policy therapy_group_attendance_delete on public.therapy_group_attendance
  for delete using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 5. Naming a patient
--
-- One call: the roster entry and the patient's own contact land together, or
-- neither does. Two separate writes could leave somebody on a roster with no
-- contact on their chart, or a contact citing a group they were never in.
--
-- The contact is an ordinary row in the discipline's own table, which is what
-- keeps the chart's log a single query and leaves the seal untouched: an
-- MHPSS group contact can carry a sealed note exactly like any other.
-- ---------------------------------------------------------------------------
create or replace function public.add_group_attendee(
  p_group_session_id uuid,
  p_patient_id       uuid,
  p_episode_id       uuid default null,
  p_risk_level       text default null
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_group      record;
  v_contact    uuid;
  v_attendance uuid;
begin
  select * into v_group
    from public.therapy_group_sessions
   where id = p_group_session_id;

  if not found then
    raise exception 'No group session % exists.', p_group_session_id
      using errcode = 'P0001';
  end if;

  insert into public.therapy_group_attendance
    (group_session_id, patient_id, episode_id)
  values (p_group_session_id, p_patient_id, p_episode_id)
  on conflict (group_session_id, patient_id) do nothing
  returning id into v_attendance;

  -- Already on the roster. Idempotent on purpose: a facilitator ticking the
  -- same name twice while working down a list must not double that person's
  -- contact log, which is what an unconditional insert below would do. Hand
  -- back the contact that already exists, if there is one.
  if v_attendance is null then
    if v_group.discipline = 'physio' then
      select id into v_contact from public.physio_sessions
       where group_session_id = p_group_session_id
         and patient_id = p_patient_id
       limit 1;
    else
      select id into v_contact from public.mhpss_sessions
       where group_session_id = p_group_session_id
         and patient_id = p_patient_id
       limit 1;
    end if;
    return v_contact;
  end if;

  -- No episode, no contact to write: somebody can come to a class without a
  -- case file, and inventing one to hold a single attendance would put them
  -- on a caseload nobody is carrying.
  if p_episode_id is null then
    return null;
  end if;

  if v_group.discipline = 'physio' then
    insert into public.physio_sessions
      (episode_id, patient_id, group_session_id, session_at, session_type)
    values (p_episode_id, p_patient_id, p_group_session_id,
            v_group.held_at, 'group')
    returning id into v_contact;
  else
    insert into public.mhpss_sessions
      (episode_id, patient_id, group_session_id, contact_at, contact_type,
       risk_level)
    values (p_episode_id, p_patient_id, p_group_session_id,
            v_group.held_at, 'group',
            coalesce(p_risk_level, 'notAssessed'))
    returning id into v_contact;
  end if;

  return v_contact;
end;
$$;

grant execute on function public.add_group_attendee(uuid, uuid, uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Realtime
-- ---------------------------------------------------------------------------
alter table public.therapy_group_sessions   replica identity full;
alter table public.therapy_group_attendance replica identity full;

do $$
begin
  alter publication supabase_realtime add table
    public.therapy_group_sessions, public.therapy_group_attendance;
exception when duplicate_object then
  null;
end $$;

-- Group work this month, by discipline:
--   select discipline, group_type, count(*) as sessions,
--          sum(attendee_count) as attendances
--     from public.therapy_group_sessions
--    where held_at >= date_trunc('month', now())
--    group by 1, 2 order by 1, 3 desc;
