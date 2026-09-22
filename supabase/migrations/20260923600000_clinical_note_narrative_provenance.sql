-- Migration: 20260923600000_clinical_note_narrative_provenance.sql
-- Description: Phase 3a of the clinical note composer
-- (docs/clinical-note-composer-design.md), correcting where §4.5 said this
-- would live.
--
-- §4.5 proposed keeping each section's narrative provenance -- where the text
-- came from, and whether a clinician has edited it -- inside the note's
-- existing payload jsonb. That does not survive a round trip.
-- clinical_entries.payload is not free-form: it is written by whichever of the
-- eight Dart payload classes matches the note's type, and each of those emits
-- its own known keys and drops everything else. Provenance stored beside
-- `content` would be read once and lost on the next save.
--
-- It is also, on reflection, not payload. The payload is what the clinician
-- documented; provenance is a statement about how that text was produced. A
-- column of its own says that, and round-trips independently of all eight
-- classes.
--
-- Shape, keyed by payload field:
--
--   {"hpi": {"origin": "ai", "edited": false, "reviewed": false,
--            "structured": {...}}}
--
-- WHO WRITES IT
--
-- The client does, unlike every other column added by this phase series. That
-- is not an oversight. Only the client knows whether a sentence was typed,
-- dictated, generated from findings or drafted by a model; the server sees a
-- string either way and has no way to check the claim. This is the same trust
-- already placed in the payload itself, which is also whatever the client
-- says it is.
--
-- What the server does still guarantee is that the claim cannot be changed
-- after the fact: guard_clinical_entry_write() refuses content changes on a
-- signed note, and this column is content by that definition -- see the
-- restated guard below. So provenance can be wrong at the moment of writing
-- and cannot be quietly corrected afterwards, which is the property that
-- matters for a record somebody signs.
--
-- DATABASE IMPACT
--   table  clinical_entries   narrative_provenance jsonb added, default {}
--   fn     guard_clinical_entry_write   restated: the new column counts as
--                                       content on a signed note
--   RLS    no change; it rides on the note's own policies
--   breaking  none

alter table public.clinical_entries
  add column if not exists narrative_provenance jsonb not null default '{}'::jsonb;

comment on column public.clinical_entries.narrative_provenance is
  'Per-section narrative provenance, keyed by payload field: origin '
  '(human | generated | dictated | ai | unknown), whether a clinician has '
  'edited the text, and whether an AI draft has been reviewed. Written by the '
  'client, because only the client knows; frozen by the guard trigger once the '
  'note is signed. A section absent from this object reads as unknown, which '
  'the composer treats as untouchable.';

-- ---------------------------------------------------------------------------
-- The guard, restated so the new column is content
--
-- Without this, narrative_provenance is the one part of a signed note that
-- could still be rewritten -- and rewriting it is exactly how an AI-drafted
-- section would come to claim it was typed by the clinician who signed it.
-- The rest of the body is restated verbatim from 20260923300000; plpgsql has
-- no way to amend a function in place.
-- ---------------------------------------------------------------------------

create or replace function public.guard_clinical_entry_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(current_setting('app.clinical_note_transition', true), '') = '1' then
    return new;
  end if;

  if new.status            is distinct from old.status
     or new.author_profile_id is distinct from old.author_profile_id
     or new.signed_by      is distinct from old.signed_by
     or new.signed_by_id   is distinct from old.signed_by_id
     or new.signed_at      is distinct from old.signed_at
     or new.cosigned_by    is distinct from old.cosigned_by
     or new.cosigned_by_id is distinct from old.cosigned_by_id
     or new.cosigned_at    is distinct from old.cosigned_at
     or new.error_reason   is distinct from old.error_reason then
    raise exception
      'Clinical note lifecycle columns are written only by sign_clinical_note(), '
      'cosign_clinical_note() and mark_note_entered_in_error()'
      using errcode = 'check_violation';
  end if;

  -- Identity repointing is not editing: merge_mci_patient moves signed notes
  -- onto the surviving chart and must keep working.
  if old.status <> 'draft'
     and (new.payload              is distinct from old.payload
          or new.narrative_provenance is distinct from old.narrative_provenance
          or new.type                 is distinct from old.type
          or new.version              is distinct from old.version
          or new.updated_at           is distinct from old.updated_at) then
    raise exception
      'Clinical note % is % and its content cannot be changed. Record an addendum instead.',
      old.id, old.status
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------

do $$
begin
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'clinical_entries'
       and column_name = 'narrative_provenance'
  ) then
    raise exception 'narrative_provenance was not added';
  end if;

  if not exists (
    select 1 from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = 'guard_clinical_entry_write'
       and p.prosrc like '%narrative_provenance%'
  ) then
    raise exception
      'the guard does not freeze narrative_provenance; an AI-drafted section '
      'could be relabelled as clinician-written after signing';
  end if;
end $$;
