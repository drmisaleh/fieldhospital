-- Migration: 20260922400000_mhpss_sealed_note.sql
-- Description: The narrative of an MHPSS contact, and the only policy in this
-- system that an administrator cannot read through.
--
-- WHY THIS IS A TABLE AND NOT A COLUMN
--
-- Three facts force the shape, and each was checked rather than assumed.
--
-- Postgres RLS is row-level only; there is no column-level RLS.
--
-- Column-level `grant select (cols)` is the wrong tool and would be worse
-- than nothing: a `select *` issued by a role lacking privilege on one column
-- does not hide the column, it raises `permission denied for column` and
-- fails the whole query. Every non-MHPSS clinician's chart would break.
--
-- And PostgREST's realtime `.stream()` returns whole rows. This codebase uses
-- it in 93 places and uses zero views, so there is nowhere to put a
-- projection even if one were wanted.
--
-- A separate table also answers the leak question in the way that matters: a
-- clinician without the permission who queries this table gets zero rows, not
-- an error. RLS filters; it never raises. The chart renders, and it renders
-- honestly — mhpss_sessions.has_sealed_note tells it a note exists so it can
-- show a lock rather than a blank, because absence of rows and absence of
-- permission look identical from the client and a clinician who cannot tell a
-- complete record from an incomplete one cannot know to ask.
--
-- NOT IN THE REALTIME PUBLICATION, DELIBERATELY
--
-- Every other table added since 20260915500000 joins supabase_realtime with
-- `replica identity full`. This one does not, and the omission is the design.
-- A sealed narrative has exactly one live reader: the person typing it.
-- Keeping it out of the WAL publication removes an entire class of leak for
-- no functional cost, since it is read through an RPC rather than a stream.
--
-- NO DELETE POLICY
--
-- delete_records must not reach a counselling note. An erroneous note is
-- amended, which keeps edit_history; erasing one destroys the record of a
-- disclosure that may matter years later.
--
-- DATABASE IMPACT
--   table mhpss_session_notes     new; force rls; 3 policies; NO delete policy
--   table mhpss_note_access_log   new; every read of a narrative is recorded
--   trigger mhpss_note_requires_risk  refuses a note before the risk question
--   fn    record_mhpss_contact    writes the open contact and the sealed note atomically
--   fn    read_mhpss_note         returns a narrative and logs the read
--   realtime                      DELIBERATELY not added; see above
--   data migration                none
--   breaking                      no

-- ---------------------------------------------------------------------------
-- 1. The sealed note
-- ---------------------------------------------------------------------------
create table if not exists public.mhpss_session_notes (
  id           uuid primary key default gen_random_uuid(),

  -- The ONLY link, and deliberately no patient_id.
  --
  -- Every other child table in this schema denormalises patient_id so
  -- realtime can filter without a join. This one is not streamed, so that
  -- reason does not apply — and fewer copies of the association between a
  -- person and a counselling record is a security property in itself.
  --
  -- It also makes the patient merge safe by construction: merge_mci_patient
  -- repoints patient_id across twenty tables, and cannot half-move a note it
  -- never touches.
  --
  -- on delete restrict, not cascade: deleting an open contact row must not
  -- silently destroy the narrative attached to it.
  session_id   uuid not null unique
               references public.mhpss_sessions (id) on delete restrict,

  narrative    text not null,
  formulation  text,
  plan         text,

  -- When true the UI refuses to prefill summary_for_chart and asks again.
  -- A disclosure of violence is the case where a summary written on
  -- autopilot does the most harm.
  contains_protection_disclosure boolean not null default false,

  author_id    uuid not null default auth.uid(),
  author_name  text not null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz,
  edit_history jsonb not null default '[]'::jsonb
);

comment on table public.mhpss_session_notes is
  'The narrative of an MHPSS contact. Readable only with read_mhpss_note, '
  'checked through has_permission_strict() so that role admin does NOT pass. '
  'Not in the realtime publication. No delete policy.';

-- ---------------------------------------------------------------------------
-- 2. The access log
--
-- Not break-glass — there is none. This is what handles the other problem:
-- somebody inside the seal reading a file they have no business reading.
-- Prevention is the wrong tool for a three-person team who all legitimately
-- need access; a legible record of who read what is the right one.
-- ---------------------------------------------------------------------------
create table if not exists public.mhpss_note_access_log (
  id         uuid primary key default gen_random_uuid(),
  note_id    uuid not null references public.mhpss_session_notes (id) on delete cascade,
  patient_id uuid not null references public.patients (id),
  read_by    uuid not null default auth.uid(),
  read_at    timestamptz not null default now(),
  context    text
);

create index if not exists mhpss_note_access_log_note_idx
  on public.mhpss_note_access_log (note_id, read_at desc);
create index if not exists mhpss_note_access_log_reader_idx
  on public.mhpss_note_access_log (read_by, read_at desc);

-- ---------------------------------------------------------------------------
-- 3. The seal is around the narrative, not around the danger
--
-- A note cannot be written for a contact where the risk question was left
-- unanswered. This is the mechanism that keeps the two layers honest: the
-- only way to record what was said is to have first recorded, in the open,
-- whether this person is safe.
--
-- The same trigger raises has_sealed_note on the open row, so the chart can
-- show a lock. Nothing else writes that column.
-- ---------------------------------------------------------------------------
create or replace function public.mhpss_note_requires_risk()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_risk text;
begin
  select risk_level into v_risk
    from public.mhpss_sessions
   where id = new.session_id;

  if v_risk is null then
    raise exception 'No MHPSS contact % exists to attach a note to.',
      new.session_id using errcode = 'P0001';
  end if;

  if v_risk = 'notAssessed' then
    raise exception
      'Answer the risk question on this contact before recording what was '
      'said. The seal is around the narrative, not around the danger.'
      using errcode = 'P0001';
  end if;

  update public.mhpss_sessions
     set has_sealed_note = true
   where id = new.session_id;

  return new;
end;
$$;

drop trigger if exists mhpss_note_requires_risk on public.mhpss_session_notes;
create trigger mhpss_note_requires_risk
  before insert on public.mhpss_session_notes
  for each row execute function public.mhpss_note_requires_risk();

grant execute on function public.mhpss_note_requires_risk() to authenticated;

-- ---------------------------------------------------------------------------
-- 4. RLS
--
-- force row level security matters here and nowhere else in this schema:
-- merge_mci_patient runs `security definer` as the table owner, and without
-- force the owner bypasses every policy. It never touches this table (see the
-- session_id comment above), but that should be true by design rather than by
-- luck.
--
-- Every policy uses has_permission_strict(), never has_permission(). The
-- latter short-circuits role 'admin' to true, which is right for every
-- operational permission in this system and wrong for exactly this one.
-- ---------------------------------------------------------------------------
alter table public.mhpss_session_notes enable row level security;
alter table public.mhpss_session_notes force row level security;

drop policy if exists mhpss_session_notes_select on public.mhpss_session_notes;
create policy mhpss_session_notes_select on public.mhpss_session_notes
  for select using (public.has_permission_strict('read_mhpss_note'));

drop policy if exists mhpss_session_notes_insert on public.mhpss_session_notes;
create policy mhpss_session_notes_insert on public.mhpss_session_notes
  for insert with check (public.has_permission_strict('record_mhpss_session'));

-- Amendable by its author alone. A supervisor who disagrees with a
-- formulation writes their own note; they do not edit somebody else's
-- account of a conversation they were not in.
drop policy if exists mhpss_session_notes_update on public.mhpss_session_notes;
create policy mhpss_session_notes_update on public.mhpss_session_notes
  for update using (
    public.has_permission_strict('record_mhpss_session')
    and author_id = auth.uid()
  );

-- No delete policy. See the migration header.

alter table public.mhpss_note_access_log enable row level security;
alter table public.mhpss_note_access_log force row level security;

-- Readable by whoever audits the system, and by MHPSS itself — a counsellor
-- should be able to see who has read their patient's file.
drop policy if exists mhpss_note_access_log_select on public.mhpss_note_access_log;
create policy mhpss_note_access_log_select on public.mhpss_note_access_log
  for select using (
    public.has_permission('view_audit_logs')
    or public.has_permission_strict('read_mhpss_note')
  );

-- Written only by read_mhpss_note(), which is security definer. No insert
-- policy at all, so nothing else can forge or suppress an entry.

-- ---------------------------------------------------------------------------
-- 5. Writing a contact
--
-- One call, one transaction: the open row and the sealed note either both
-- land or neither does. Two separate inserts from the client could leave a
-- narrative with no contact behind it, or — worse — an open contact claiming
-- a risk assessment that the note it was meant to carry never got.
--
-- p_note null records an ordinary contact with nothing written down, which is
-- most of them.
-- ---------------------------------------------------------------------------
create or replace function public.record_mhpss_contact(
  p_contact jsonb,
  p_note    jsonb default null
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_session_id uuid;
begin
  insert into public.mhpss_sessions (
    episode_id, patient_id, encounter_id, contact_at, contact_type,
    attendance, distress_level, functional_impact, risk_level, risk_domains,
    pfa_actions, referred_onward_to, next_contact_due, recorded_by_name
  ) values (
    (p_contact->>'episode_id')::uuid,
    (p_contact->>'patient_id')::uuid,
    nullif(p_contact->>'encounter_id', '')::uuid,
    coalesce((p_contact->>'contact_at')::timestamptz, now()),
    coalesce(p_contact->>'contact_type', 'individualSupport'),
    coalesce(p_contact->>'attendance', 'attended'),
    nullif(p_contact->>'distress_level', ''),
    coalesce(
      array(select jsonb_array_elements_text(p_contact->'functional_impact')),
      '{}'::text[]),
    coalesce(p_contact->>'risk_level', 'notAssessed'),
    coalesce(
      array(select jsonb_array_elements_text(p_contact->'risk_domains')),
      '{}'::text[]),
    coalesce(
      array(select jsonb_array_elements_text(p_contact->'pfa_actions')),
      '{}'::text[]),
    nullif(p_contact->>'referred_onward_to', ''),
    nullif(p_contact->>'next_contact_due', '')::date,
    nullif(p_contact->>'recorded_by_name', '')
  )
  returning id into v_session_id;

  if p_note is not null and coalesce(p_note->>'narrative', '') <> '' then
    insert into public.mhpss_session_notes (
      session_id, narrative, formulation, plan,
      contains_protection_disclosure, author_name
    ) values (
      v_session_id,
      p_note->>'narrative',
      nullif(p_note->>'formulation', ''),
      nullif(p_note->>'plan', ''),
      coalesce((p_note->>'contains_protection_disclosure')::boolean, false),
      coalesce(nullif(p_note->>'author_name', ''), 'MHPSS')
    );
  end if;

  return v_session_id;
end;
$$;

grant execute on function public.record_mhpss_contact(jsonb, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Reading a narrative
--
-- The app reads notes only through this. The select policy above is the
-- backstop, not the door — going through a function is what makes the read
-- loggable, and a read nobody can see is the thing an access log exists to
-- prevent.
--
-- security definer so that the log entry is written even though the caller
-- has no insert policy on the log; the permission check below is therefore
-- doing real work rather than decorating a check RLS would have done.
-- ---------------------------------------------------------------------------
create or replace function public.read_mhpss_note(
  p_note_id uuid,
  p_context text default 'chart'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note    record;
  v_patient uuid;
begin
  if not public.has_permission_strict('read_mhpss_note') then
    raise exception 'Permission denied: reading an MHPSS session note '
      'requires read_mhpss_note.' using errcode = '42501';
  end if;

  select n.*, s.patient_id as pid
    into v_note
    from public.mhpss_session_notes n
    join public.mhpss_sessions s on s.id = n.session_id
   where n.id = p_note_id;

  if not found then
    raise exception 'No MHPSS note % exists.', p_note_id using errcode = 'P0001';
  end if;

  v_patient := v_note.pid;

  insert into public.mhpss_note_access_log (note_id, patient_id, context)
  values (p_note_id, v_patient, coalesce(p_context, 'chart'));

  return jsonb_build_object(
    'id', v_note.id,
    'sessionId', v_note.session_id,
    'narrative', v_note.narrative,
    'formulation', v_note.formulation,
    'plan', v_note.plan,
    'containsProtectionDisclosure', v_note.contains_protection_disclosure,
    'authorId', v_note.author_id,
    'authorName', v_note.author_name,
    'createdAt', v_note.created_at,
    'updatedAt', v_note.updated_at
  );
end;
$$;

grant execute on function public.read_mhpss_note(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 6b. Reading the narrative of a contact
--
-- The chart never holds a note id. It cannot: there is no listing path to
-- these rows, which is the point. What it does hold is the contact -- the
-- open row it just rendered with a lock on it -- so this resolves the one
-- from the other and delegates, keeping a single logging path.
--
-- Safe because the relationship is 1:1 by unique constraint, so "the note for
-- this contact" is never ambiguous.
-- ---------------------------------------------------------------------------
create or replace function public.read_mhpss_note_for_contact(
  p_session_id uuid,
  p_context    text default 'chart'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note_id uuid;
begin
  if not public.has_permission_strict('read_mhpss_note') then
    raise exception 'Permission denied: reading an MHPSS session note '
      'requires read_mhpss_note.' using errcode = '42501';
  end if;

  select id into v_note_id
    from public.mhpss_session_notes
   where session_id = p_session_id;

  if v_note_id is null then
    raise exception 'No MHPSS note is recorded for contact %.', p_session_id
      using errcode = 'P0001';
  end if;

  return public.read_mhpss_note(v_note_id, p_context);
end;
$$;

grant execute on function public.read_mhpss_note_for_contact(uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Realtime: deliberately nothing.
--
-- public.mhpss_session_notes is NOT added to supabase_realtime, and must not
-- be. See the migration header. mhpss_seal_policy_test.dart asserts this by
-- reading the migrations as text, so an absent-minded later addition fails
-- the suite rather than the patient.
-- ---------------------------------------------------------------------------
