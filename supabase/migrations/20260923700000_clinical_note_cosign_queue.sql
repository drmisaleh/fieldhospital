-- Migration: 20260923700000_clinical_note_cosign_queue.sql
-- Description: Phase 4c of the clinical note composer
-- (docs/clinical-note-composer-design.md). Makes a required cosignature
-- something that reaches a person, rather than a column nobody looks at.
--
-- §4 of the design describes the resident-signs / attending-cosigns flow, and
-- 20260923200000 gave clinical_entries the columns for it. What it did not
-- give anybody is a way to know a note is waiting. cosign_clinical_note works
-- perfectly and is reachable only by somebody who already knew to go looking,
-- which for a note written on a night shift means the cosignature happens when
-- somebody remembers, or not at all.
--
-- 20260923400000 already put requires_cosign on the note type, and left it
-- documented as consumed from Phase 4. This is that.
--
-- WHAT COUNTS AS WAITING
--
-- Signed, of a type whose requires_cosign is true, and not yet cosigned.
-- Deliberately not "every signed note": a cosign queue that lists everything
-- is a queue nobody reads, and the catalogue is where a facility says which
-- documentation needs a second pair of eyes.
--
-- Retracted notes drop out. A note marked entered in error does not need
-- endorsing, and leaving it in the queue would invite somebody to endorse a
-- withdrawal.
--
-- WHO IS TOLD
--
-- Everyone holding cosign_clinical_note, minus the signer -- notify_users()
-- already excludes the acting user, which is the same rule
-- cosign_clinical_note() enforces when it refuses a self-cosignature. The
-- notification is idempotent on the note id, so re-signing or a future sweep
-- cannot duplicate it.
--
-- DATABASE IMPACT
--   view   clinical_notes_awaiting_cosign   new, security_invoker
--   fn     sign_clinical_note               restated: notifies on a type that
--                                           requires a cosignature
--   index  clinical_entries                 partial, for the queue
--   breaking  none

-- ---------------------------------------------------------------------------
-- 1. The queue
--
-- security_invoker, so the view applies the caller's row level security on
-- clinical_entries rather than the owner's. Without it this would hand every
-- reader the sensitive-typed notes that 20260923400000 exists to withhold --
-- the mistake clinical_note_headers made and had fixed in the same migration.
-- ---------------------------------------------------------------------------

create or replace view public.clinical_notes_awaiting_cosign
with (security_invoker = true) as
select e.id,
       e.encounter_id,
       e.patient_id,
       e.type,
       t.name as type_name,
       e.author_id,
       e.author_name,
       e.author_role,
       e.signed_at,
       e.signed_by,
       e.signed_by_id,
       e.created_at,
       e.parent_note_id
  from public.clinical_entries e
  join public.clinical_note_types t on t.code = e.type
 where e.status = 'signed'
   and t.requires_cosign
   and e.cosigned_at is null;

comment on view public.clinical_notes_awaiting_cosign is
  'Signed notes whose type requires a second signature and have not had one. '
  'security_invoker, so a reader sees only the notes their own policies allow. '
  'Retracted notes are excluded: a withdrawal does not need endorsing.';

-- The queue filters on status and cosigned_at together; neither index alone
-- narrows it well on a chart with a long history.
create index if not exists clinical_entries_awaiting_cosign_idx
  on public.clinical_entries (type, signed_at)
  where status = 'signed' and cosigned_at is null;

grant select on public.clinical_notes_awaiting_cosign to authenticated;

-- ---------------------------------------------------------------------------
-- 2. sign_clinical_note, restated to raise the flag
--
-- Everything above the notification is verbatim from 20260923200000; plpgsql
-- has no way to extend a function, as the four previous fixes to the MCI merge
-- already noted.
--
-- The notification failing must not fail the signature. A signed note is the
-- clinical record; a notification is a convenience for finding it. If the
-- fan-out raises -- no recipients, a permission renamed, the notifications
-- table locked -- the signature still stands and the note still appears in the
-- queue view, which is the durable half of this feature.
-- ---------------------------------------------------------------------------

create or replace function public.sign_clinical_note(p_note_id uuid)
returns public.clinical_entries
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note     public.clinical_entries;
  v_name     text;
  v_cosign   boolean;
  v_notified integer;
begin
  if not public.has_permission('sign_clinical_note') then
    raise exception 'Permission denied: sign_clinical_note' using errcode = 'insufficient_privilege';
  end if;

  select * into v_note from public.clinical_entries where id = p_note_id for update;
  if not found then
    raise exception 'Clinical note % not found', p_note_id using errcode = 'no_data_found';
  end if;

  if v_note.status = 'signed' then
    raise exception 'Clinical note % was already signed at %', p_note_id, v_note.signed_at
      using errcode = 'check_violation';
  end if;

  if v_note.status = 'entered_in_error' then
    raise exception 'Clinical note % is marked entered in error and cannot be signed', p_note_id
      using errcode = 'check_violation';
  end if;

  -- The author signs their own note. A second clinician endorsing it is
  -- cosigning, which is a different act with a different record.
  if v_note.author_profile_id is distinct from auth.uid() then
    raise exception 'Clinical note % belongs to another author; a reviewer cosigns rather than signs', p_note_id
      using errcode = 'insufficient_privilege';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.clinical_note_transition', '1', true);

  update public.clinical_entries
     set status       = 'signed',
         signed_at    = now(),
         signed_by_id = auth.uid(),
         signed_by    = coalesce(v_name, '')
   where id = p_note_id
  returning * into v_note;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, changes)
  values
    ('clinical_note', p_note_id::text, gen_random_uuid()::text, now(),
     coalesce(auth.uid()::text, ''), coalesce(v_name, ''), 'signed',
     jsonb_build_object('status', jsonb_build_object('from', 'draft', 'to', 'signed')));

  -- New in this migration: tell whoever can cosign, if this type needs one.
  select t.requires_cosign into v_cosign
    from public.clinical_note_types t where t.code = v_note.type;

  if coalesce(v_cosign, false) then
    begin
      v_notified := public.notify_users(
        public.users_with_permission('cosign_clinical_note'),
        'clinical_note_cosign',
        'info',
        'Note awaiting cosignature',
        coalesce(v_name, 'A clinician') || ' signed a '
          || coalesce((select t.name from public.clinical_note_types t
                        where t.code = v_note.type), 'clinical note')
          || ' that needs a second signature.',
        p_note_id::text,
        v_note.patient_id,
        v_note.encounter_id,
        'clinical_entries',
        p_note_id,
        '/encounter-details?encounterId=' || v_note.encounter_id::text
      );
    exception when others then
      -- Deliberately swallowed, and only here. See the header: the signature
      -- is the record, the notification is a convenience, and the queue view
      -- finds the note either way.
      raise warning 'Cosign notification failed for note %: %', p_note_id, sqlerrm;
    end;
  end if;

  return v_note;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Assertions
-- ---------------------------------------------------------------------------

do $$
begin
  if not exists (
    select 1 from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relname = 'clinical_notes_awaiting_cosign'
       and c.reloptions @> array['security_invoker=true']
  ) then
    raise exception
      'clinical_notes_awaiting_cosign is not security_invoker; it would list '
      'sensitive-typed notes to readers who cannot open them';
  end if;

  -- The restatement must not have dropped the checks it was copied from.
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = 'sign_clinical_note'
       and p.prosrc like '%has_permission(''sign_clinical_note'')%'
       and p.prosrc like '%already signed%'
       and p.prosrc like '%a reviewer cosigns rather than signs%'
  ) then
    raise exception 'the restated sign_clinical_note lost one of its guards';
  end if;
end $$;
