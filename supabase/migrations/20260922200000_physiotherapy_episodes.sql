-- Migration: 20260922200000_physiotherapy_episodes.sql
-- Description: A course of physiotherapy gets the patient-scoped record a
-- stoma and a residual limb already have.
--
-- This copies 20260916300000_pathway_episodes.sql rather than inventing
-- anything, and carries over its four decisions: patient_id denormalised onto
-- child rows so realtime filters without a join; no "one open per patient"
-- index; transitions guarded in PL/pgSQL as well as in Dart, because Dart only
-- greys out a button and cannot stop two tablets racing; history jsonb on the
-- episode.
--
-- One thing here is deliberately NOT copied, and it is the important one.
--
--   physio_sessions.encounter_id is NULLABLE.
--
-- Every other clinical order in this system hangs off an encounter --
-- actions.encounter_id is `not null`. A physiotherapist does not work that
-- way. A ward round covers six inpatients who do have encounters, and then
-- four camp outpatients who were told to come back Tuesday and have no booked
-- visit at all. If a session could not be recorded without an encounter, the
-- physiotherapist would open sham encounters to record one -- and sham
-- encounters corrupt the census that the inpatient portal and every metric
-- read. A nullable column is much the cheaper problem.
--
-- The stump link is the other addition. StumpStatus already ends in
-- 'prostheticFitting' and 'rehabilitated', which are this discipline's work,
-- and until now nothing connected the two records. physio_episodes.
-- stump_pathway_id is a real foreign key, unlike referral_action_id, because
-- stump_pathways is a real table and the link means something in both
-- directions: the physiotherapist gets the amputation level and the bone
-- prominence without retyping what the surgeon recorded, and the prosthetic
-- list finally shows the mobility level that actually decides readiness.
--
-- DATABASE IMPACT
--   table physio_episodes   new; guard trigger; 4 indexes; FK -> stump_pathways
--   table physio_sessions   new; 3 indexes; encounter_id NULLABLE by design
--   table physio_goals      new; 2 indexes
--   RLS                     new; writes gated on record_physio_session
--   realtime                3 tables added, replica identity full
--   data migration          none
--   breaking                no

-- ---------------------------------------------------------------------------
-- 1. physio_episodes -- the longitudinal course
-- ---------------------------------------------------------------------------
create table if not exists public.physio_episodes (
  id                    uuid primary key default gen_random_uuid(),
  patient_id            uuid not null references public.patients (id),

  status                text not null default 'referred'
                        check (status in ('referred', 'assessed', 'active', 'onHold',
                                          'goalsMet', 'discontinued', 'lostToFollowUp')),

  -- Why this patient is in rehabilitation. A column, because the caseload is
  -- read by reason: "who are the amputees" is the commonest question asked of
  -- this list.
  primary_need          text not null default 'other'
                        check (primary_need in ('amputation', 'fracture', 'burnContracture',
                                                'spinalCordInjury', 'headInjury',
                                                'peripheralNerve', 'postOperativeChest',
                                                'deconditioning', 'other')),

  -- The consultation action that asked for physiotherapy. A soft reference
  -- with no foreign key, for the reason stump_pathways.
  -- prosthetic_center_referral_id already gives: referrals live across several
  -- action tables. Nullable throughout -- a physiotherapist walking the ward
  -- opens an episode with no referral at all, and that is the common case.
  referral_action_id    uuid,

  -- The residual limb this course is for, when it is for one. See the header.
  stump_pathway_id      uuid references public.stump_pathways (id),

  opened_encounter_id   uuid references public.encounters (id),

  -- What the physiotherapist must not do. text[] rather than jsonb because
  -- the session form renders these as chips on every screen, so they are read
  -- on every single query this table serves.
  precautions           text[] not null default '{}',

  baseline_function     text check (baseline_function in
                          ('independent', 'assistedIndoors', 'assistedAlways', 'dependent')),

  -- Where this person actually lives, and what they have to manage to get
  -- home. jsonb because the shape is genuinely local and varies by context --
  -- {"steps_to_home": 4, "latrine_distance_m": 40, "shelter_type": "tent",
  --  "carer_available": true} -- and because no worklist filters on the
  -- distance to a latrine. This field is what makes the record needs-led
  -- rather than an imported rehabilitation index.
  access_context        jsonb not null default '{}'::jsonb,

  -- The worklist column: every caseload query sorts on it.
  next_contact_due      date,
  assigned_to           uuid references public.profiles (id),

  outcome               text,
  notes                 text,
  created_by            uuid default auth.uid(),
  created_at            timestamptz not null default now(),
  updated_at            timestamptz,
  ended_at              timestamptz,
  history               jsonb not null default '[]'::jsonb
);

create index if not exists physio_episodes_patient_idx
  on public.physio_episodes (patient_id);
-- "My caseload" -- the portal's centre column.
create index if not exists physio_episodes_caseload_idx
  on public.physio_episodes (assigned_to, next_contact_due) where ended_at is null;
-- "Who is overdue" -- the portal's red band.
create index if not exists physio_episodes_overdue_idx
  on public.physio_episodes (next_contact_due)
  where ended_at is null and status = 'active';
-- The reverse lookup: the stump tab asking whether physiotherapy is engaged.
create index if not exists physio_episodes_stump_idx
  on public.physio_episodes (stump_pathway_id) where stump_pathway_id is not null;

comment on table public.physio_episodes is
  'A course of physiotherapy. Patient-scoped: it outlives the admission that '
  'started it and continues in clinic, and between visits when there is no '
  'encounter at all. A patient may have more than one -- a transtibial '
  'amputation and a contralateral burn contracture are two courses.';

comment on column public.physio_episodes.stump_pathway_id is
  'The residual limb this course is for, when it is for one. A bilateral '
  'amputee has two open stump pathways, so this names which.';

-- ---------------------------------------------------------------------------
-- 2. physio_sessions -- the contact
-- ---------------------------------------------------------------------------
create table if not exists public.physio_sessions (
  id                 uuid primary key default gen_random_uuid(),
  episode_id         uuid not null references public.physio_episodes (id) on delete cascade,
  -- Denormalised from the episode so realtime streams filter without a join,
  -- as stoma_observations does.
  patient_id         uuid not null references public.patients (id),

  -- NULLABLE, unlike actions.encounter_id. See the header: forcing an
  -- encounter here would produce sham ones.
  encounter_id       uuid references public.encounters (id),

  session_at         timestamptz not null default now(),
  session_type       text not null default 'treatment'
                     check (session_type in ('assessment', 'treatment', 'review',
                                             'group', 'education', 'homeVisit')),
  attendance         text not null default 'attended'
                     check (attendance in ('attended', 'refused', 'absent', 'unableUnwell')),

  pain_at_rest       int check (pain_at_rest is null or pain_at_rest between 0 and 10),
  pain_on_movement   int check (pain_on_movement is null or pain_on_movement between 0 and 10),

  -- The ordinal that is plotted, and the one the caseload's "who is not
  -- progressing" question reads. A column for both reasons. The vocabulary is
  -- deliberately local: "walks on uneven ground" is the goal that matters
  -- when home is a tent on gravel, and no imported index says that.
  mobility_level     text check (mobility_level in
                       ('bedBound', 'sitsUnsupported', 'standsWithSupport',
                        'transfersIndependently', 'walksTwoAids', 'walksOneAid',
                        'walksIndependentlyIndoors', 'walksUnevenGround')),
  gait_aid           text,
  distance_walked_m  numeric check (distance_walked_m is null or distance_walked_m >= 0),

  -- jsonb because which joints were measured varies per patient and the tab
  -- reads them back whole: {"knee": {"side": "left", "active": 85,
  -- "passive": 95}}. Nothing lists patients by left-knee flexion. If a
  -- flowsheet ever needs one joint, promote it to a generated column, as the
  -- actions migration instructs for details.
  range_of_motion    jsonb not null default '{}'::jsonb,
  -- {"quadriceps": {"side": "left", "mrc": 3}} -- MRC 0-5.
  muscle_power       jsonb not null default '{}'::jsonb,

  exercises_given    text[] not null default '{}',
  education_given    text[] not null default '{}',
  tolerance          text check (tolerance in ('good', 'fair', 'poor', 'ceased')),

  notes              text,
  next_contact_due   date,
  recorded_by        uuid default auth.uid(),
  recorded_by_name   text,
  created_at         timestamptz not null default now(),
  edit_history       jsonb not null default '[]'::jsonb
);

create index if not exists physio_sessions_episode_idx
  on public.physio_sessions (episode_id, session_at desc);
create index if not exists physio_sessions_encounter_idx
  on public.physio_sessions (encounter_id);
-- "What I did today" -- the handover list.
create index if not exists physio_sessions_today_idx
  on public.physio_sessions (recorded_by, session_at desc);

comment on column public.physio_sessions.encounter_id is
  'Nullable by design. A camp outpatient told to come back Tuesday has no '
  'booked visit, and a session that demanded an encounter would be recorded '
  'against a sham one. See the migration header.';

-- ---------------------------------------------------------------------------
-- 3. physio_goals
--
-- Its own table rather than jsonb on the episode: goals are listed, filtered
-- by status, reviewed individually and dated -- every one of the reasons this
-- codebase gives for a column, applied at row level.
-- ---------------------------------------------------------------------------
create table if not exists public.physio_goals (
  id           uuid primary key default gen_random_uuid(),
  episode_id   uuid not null references public.physio_episodes (id) on delete cascade,
  patient_id   uuid not null references public.patients (id),
  goal         text not null,
  category     text not null default 'mobility'
               check (category in ('mobility', 'selfCare', 'pain',
                                   'returnToWorkOrSchool', 'prostheticReadiness',
                                   'carerTraining', 'other')),
  baseline     text,
  target       text,
  target_date  date,
  status       text not null default 'set'
               check (status in ('set', 'progressing', 'met', 'notMet',
                                 'revised', 'deferred')),
  set_at       timestamptz not null default now(),
  reviewed_at  timestamptz,
  set_by       uuid default auth.uid(),
  history      jsonb not null default '[]'::jsonb
);

create index if not exists physio_goals_episode_idx
  on public.physio_goals (episode_id, status);
-- "Goals due this week" -- the portal's review list.
create index if not exists physio_goals_due_idx
  on public.physio_goals (target_date) where status in ('set', 'progressing');

-- ---------------------------------------------------------------------------
-- 4. Lifecycle guard
--
-- Goals met is where a patient rests, not a door that locks behind them: a
-- new contracture, or a socket that starts rubbing, reopens the course. So is
-- lost-to-follow-up, which in a displacement setting means the camp moved,
-- not that the patient is finished.
--
-- Reaching a resting state stamps ended_at so the caseload stops carrying the
-- patient; going back to active clears it again, or the episode would be
-- reopened and still invisible to every open-episode query.
-- ---------------------------------------------------------------------------
create or replace function public.physio_episodes_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    new.updated_at := now();

    if new.status is distinct from old.status
       and not (new.status = any (case old.status
         when 'referred'       then array['assessed', 'discontinued', 'lostToFollowUp']
         when 'assessed'       then array['active', 'discontinued', 'lostToFollowUp']
         when 'active'         then array['onHold', 'goalsMet', 'discontinued', 'lostToFollowUp']
         when 'onHold'         then array['active', 'discontinued', 'lostToFollowUp']
         when 'goalsMet'       then array['active']
         when 'lostToFollowUp' then array['active', 'discontinued']
         when 'discontinued'   then array['active']
         else array[]::text[]
       end)) then
      raise exception 'A physiotherapy episode cannot go straight from % to %.',
        old.status, new.status using errcode = 'P0001';
    end if;

    if new.status in ('goalsMet', 'discontinued', 'lostToFollowUp')
       and old.status not in ('goalsMet', 'discontinued', 'lostToFollowUp')
       and new.ended_at is null then
      new.ended_at := now();
    end if;

    if new.status = 'active'
       and old.status in ('goalsMet', 'discontinued', 'lostToFollowUp') then
      new.ended_at := null;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists physio_episodes_guard on public.physio_episodes;
create trigger physio_episodes_guard
  before insert or update on public.physio_episodes
  for each row execute function public.physio_episodes_guard();

grant execute on function public.physio_episodes_guard() to authenticated;

-- ---------------------------------------------------------------------------
-- 5. RLS
--
-- Read by anyone signed in and active, as the pathway tables do -- a surgeon
-- planning a discharge must be able to see whether this patient can manage
-- the steps to their shelter. Written only by whoever holds
-- record_physio_session: the rehabilitation record is the physiotherapist's,
-- and a nurse who mobilises a patient writes a nursing progress note.
-- ---------------------------------------------------------------------------
alter table public.physio_episodes enable row level security;
alter table public.physio_sessions enable row level security;
alter table public.physio_goals enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['physio_episodes', 'physio_sessions', 'physio_goals'] loop
    execute format('drop policy if exists %I_select on public.%I', t, t);
    execute format(
      'create policy %I_select on public.%I for select using (public.is_active_user())', t, t);
    execute format('drop policy if exists %I_insert on public.%I', t, t);
    execute format(
      'create policy %I_insert on public.%I for insert with check (
         public.has_permission(''record_physio_session''))', t, t);
    execute format('drop policy if exists %I_update on public.%I', t, t);
    execute format(
      'create policy %I_update on public.%I for update using (
         public.has_permission(''record_physio_session''))', t, t);
    execute format('drop policy if exists %I_delete on public.%I', t, t);
    execute format(
      'create policy %I_delete on public.%I for delete using (
         public.has_permission(''delete_records''))', t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 6. Realtime
--
-- Full replica identity so CDC emits complete rows on update and delete,
-- following 20260917400000_realtime_blood_bank_and_lab.sql. A table with RLS
-- is not in the publication automatically, and a stream against one that is
-- missing errors on connect rather than returning nothing -- which is the bug
-- that migration's header records.
-- ---------------------------------------------------------------------------
alter table public.physio_episodes replica identity full;
alter table public.physio_sessions replica identity full;
alter table public.physio_goals    replica identity full;

do $$
begin
  alter publication supabase_realtime add table
    public.physio_episodes, public.physio_sessions, public.physio_goals;
exception when duplicate_object then
  null;
end $$;

-- The caseload -- every course still being carried, soonest review first:
--   select p.name, e.primary_need, e.status, e.next_contact_due
--     from public.physio_episodes e
--     join public.patients p on p.id = e.patient_id
--    where e.ended_at is null
--    order by e.next_contact_due nulls last;
