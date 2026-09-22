-- Migration: 20260923500000_clinical_note_addenda.sql
-- Description: Phase 4a of the clinical note composer
-- (docs/clinical-note-composer-design.md). Gives a signed note a correction
-- path that is not retraction.
--
-- Phase 0 made a signed note immutable and shipped exactly one way to correct
-- one: mark_note_entered_in_error, which retracts the whole note. That is the
-- right tool for a note written on the wrong patient and much too blunt for a
-- CT result that arrived twenty minutes after signing. Until now the honest
-- description of the system was that it could close a record but not add to
-- one.
--
-- An addendum is a note in its own right -- its own row, author, signature and
-- audit trail -- carrying parent_note_id and a reason. The parent is not
-- touched, which is the point: §16 of the design settles on append-only
-- addenda rather than superseding amendments precisely so that the immutability
-- Phase 0 established stays true. Nothing in this migration writes to a signed
-- row.
--
-- Three refusals worth stating.
--
--   A draft cannot take an addendum. Appending to something still being
--   written is just editing it, and the author can do that directly.
--
--   A retracted note cannot take one. The note has been withdrawn; adding to
--   a withdrawal says nothing useful and implies the content still stands.
--
--   An addendum cannot take an addendum. A chain reads as a chain, and
--   reconstructing what a note says would mean walking it. Addenda hang off
--   the original, flat, in time order, however many there are.
--
-- DATABASE IMPACT
--   table  clinical_entries      addendum_reason added
--   fn     add_note_addendum     new, security definer
--   index  clinical_entries      parent_note_id, for the chart's children
--   constraint  an addendum must carry a reason, and a non-addendum must not
--   breaking  none; nothing could create an addendum before

alter table public.clinical_entries
  add column if not exists addendum_reason text;

comment on column public.clinical_entries.addendum_reason is
  'Why this addendum was written. Non-null exactly when parent_note_id is, '
  'enforced by clinical_entries_addendum_reason_check.';

-- A reason is not optional. An addendum whose reason is blank is an edit
-- somebody chose not to explain, and the whole value of appending rather than
-- rewriting is that the record says why it grew.
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'clinical_entries_addendum_reason_check'
  ) then
    alter table public.clinical_entries
      add constraint clinical_entries_addendum_reason_check
      check (
        (parent_note_id is null and addendum_reason is null)
        or (parent_note_id is not null
            and addendum_reason is not null
            and btrim(addendum_reason) <> '')
      );
  end if;
end $$;

create index if not exists clinical_entries_parent_note_id_idx
  on public.clinical_entries (parent_note_id)
  where parent_note_id is not null;

-- ---------------------------------------------------------------------------
-- add_note_addendum
--
-- Creates the child and returns it as a draft. It is not signed here: an
-- addendum is documentation like any other, and the author signs it when they
-- are finished, through the same sign_clinical_note() everything else uses.
-- ---------------------------------------------------------------------------

create or replace function public.add_note_addendum(
  p_parent_id uuid,
  p_reason    text,
  p_payload   jsonb default '{}'::jsonb
)
returns public.clinical_entries
language plpgsql
security definer
set search_path = public
as $$
declare
  v_parent public.clinical_entries;
  v_child  public.clinical_entries;
  v_name   text;
  v_role   text;
begin
  if not public.has_permission('enter_progress_note') then
    raise exception 'Permission denied: enter_progress_note'
      using errcode = 'insufficient_privilege';
  end if;

  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'An addendum must say why it was written'
      using errcode = 'check_violation';
  end if;

  select * into v_parent from public.clinical_entries where id = p_parent_id;
  if not found then
    raise exception 'Clinical note % not found', p_parent_id
      using errcode = 'no_data_found';
  end if;

  if v_parent.status = 'draft' then
    raise exception
      'Clinical note % is still a draft; edit it rather than appending to it',
      p_parent_id using errcode = 'check_violation';
  end if;

  if v_parent.status = 'entered_in_error' then
    raise exception
      'Clinical note % was retracted; an addendum would imply it still stands',
      p_parent_id using errcode = 'check_violation';
  end if;

  if v_parent.parent_note_id is not null then
    raise exception
      'Clinical note % is itself an addendum; append to the original note %',
      p_parent_id, v_parent.parent_note_id using errcode = 'check_violation';
  end if;

  select name, role into v_name, v_role from public.profiles where id = auth.uid();

  -- The insert trigger stamps authorship and forces status to draft, so the
  -- author columns here are the display snapshot only.
  insert into public.clinical_entries
    (encounter_id, patient_id, type, author_id, author_name, author_role,
     author_department, payload, parent_note_id, addendum_reason)
  values
    (v_parent.encounter_id, v_parent.patient_id, v_parent.type,
     coalesce(auth.uid()::text, ''), coalesce(v_name, ''), coalesce(v_role, ''),
     v_parent.author_department, coalesce(p_payload, '{}'::jsonb),
     p_parent_id, btrim(p_reason))
  returning * into v_child;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, reason, changes)
  values
    ('clinical_note', p_parent_id::text, gen_random_uuid()::text, now(),
     coalesce(auth.uid()::text, ''), coalesce(v_name, ''), 'addendum_added',
     btrim(p_reason), jsonb_build_object('addendum_id', v_child.id));

  return v_child;
end;
$$;

revoke all on function public.add_note_addendum(uuid, text, jsonb) from public;
grant execute on function public.add_note_addendum(uuid, text, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'clinical_entries_addendum_reason_check'
  ) then
    raise exception 'an addendum could be written without saying why';
  end if;

  if exists (
    select 1 from public.clinical_entries c
      join public.clinical_entries p on p.id = c.parent_note_id
     where p.parent_note_id is not null
  ) then
    raise exception 'an addendum hangs off another addendum';
  end if;

  -- The parent must be untouched by all of this.
  if exists (
    select 1 from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = 'add_note_addendum'
       and p.prosrc like '%update public.clinical_entries%'
  ) then
    raise exception 'add_note_addendum writes to a note; the parent must stay immutable';
  end if;
end $$;
