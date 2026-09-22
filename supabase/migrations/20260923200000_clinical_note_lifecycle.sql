-- Migration: 20260923200000_clinical_note_lifecycle.sql
-- Description: Phase 0 of the clinical note composer
-- (docs/clinical-note-composer-design.md). Gives clinical_entries a lifecycle
-- and closes the two ways this schema currently lets a clinical note be
-- rewritten by somebody who did not write it.
--
-- 1. Any clinician could rewrite any note.
--
--      create policy clinical_entries_update on public.clinical_entries
--        for update using (is_admin() or is_doctor() or is_nurse());
--        -- 20260822193500, narrowed to has_permission() by 20260904120000
--
--    No ownership predicate and no notion of a closed record. A nurse could
--    overwrite a consultant's assessment and the database would not object.
--    Every other clinical write in this schema is narrower than this one.
--
--    The policy now requires the row to be a draft AND to belong to the
--    caller, and its `with check` refuses any update that moves the row out
--    of 'draft'. Signing therefore cannot happen through the client at all;
--    it happens in sign_clinical_note() or not at all.
--
-- 2. Attribution was whatever the client sent.
--
--    author_id is `text` with no foreign key, set in Dart from
--    `user?.uid ?? 'unknown_user'` (clinical_entry_form_dialog.dart:353).
--    There was no column RLS could test ownership against, which is why the
--    policy above could not have been written narrowly in the first place.
--
--    author_profile_id is added as a real uuid reference to profiles, stamped
--    from auth.uid() by trigger on insert. The client no longer says who
--    wrote a note; the server observes it. author_name and author_role stay
--    as they are -- they are a snapshot of who documented it at the time, and
--    must not follow a later profile edit. A resident who becomes a
--    consultant did not sign as one.
--
-- 3. A merge must still be able to move a signed note.
--
--    merge_mci_patient repoints patient_id on clinical_entries for a chart
--    that may well hold signed notes. Moving a note onto the surviving
--    record is not editing it, so the guard trigger below permits
--    patient_id and encounter_id changes at any status and refuses content
--    changes on anything that is not a draft. Without that distinction this
--    migration would break post-MCI reconciliation, which is irreversible
--    and happens under time pressure.
--
-- WHAT THIS DELIBERATELY DOES NOT FIX YET
--
--    edit_history is still built client-side and sent whole
--    (supabase_database_service.dart:544), so it remains a trail its writer
--    chooses. Replacing it with clinical_note_versions is Phase 1; it needs a
--    table and a data migration, and holding this behind that would leave the
--    authorization hole open for longer than it needs to be.
--
--    Sensitive note types read under has_permission_strict, and the select
--    policy is unchanged here, because that gate keys off
--    clinical_note_types.is_sensitive and that table lands in Phase 1. No
--    sealed material lives in clinical_entries today -- MHPSS narratives are
--    in mhpss_session_notes behind their own seal (20260922400000).
--
--    There is no addendum RPC yet (Phase 4), so in this phase the only
--    correction path for a signed note is mark_note_entered_in_error. The
--    columns it will need are added now so the FK graph settles once.
--
-- DATABASE IMPACT
--   table  clinical_entries        12 columns added, all nullable or defaulted
--   data   clinical_entries        backfill author_profile_id from author_id;
--                                  every existing row becomes status 'draft'
--   fn     stamp_clinical_entry_author   new, BEFORE INSERT trigger
--   fn     guard_clinical_entry_write    new, BEFORE UPDATE trigger
--   fn     sign_clinical_note            new, security definer
--   fn     cosign_clinical_note          new, security definer
--   fn     mark_note_entered_in_error    new, security definer
--   RLS    clinical_entries_update  replaced: ownership + draft-only
--   RLS    clinical_entries_delete  replaced: drafts only, never a signed note
--   RLS    clinical_entries_select  unchanged
--   roles  admin/doctor/surgeon/anesthetist  gain sign_clinical_note;
--          admin/doctor/surgeon gain cosign_clinical_note, amend_clinical_note
--   index  3 added (status, author_profile_id, encounter_id+created_at)
--   breaking  a clinician can no longer edit another clinician's note, and
--             no client can edit a signed one

-- ---------------------------------------------------------------------------
-- 1. Lifecycle and attribution columns
-- ---------------------------------------------------------------------------

alter table public.clinical_entries
  add column if not exists status            text not null default 'draft',
  add column if not exists author_profile_id uuid references public.profiles (id),
  add column if not exists signed_by         text,
  add column if not exists signed_by_id      uuid references public.profiles (id),
  add column if not exists signed_at         timestamptz,
  add column if not exists cosigned_by       text,
  add column if not exists cosigned_by_id    uuid references public.profiles (id),
  add column if not exists cosigned_at       timestamptz,
  add column if not exists error_reason      text,
  add column if not exists created_from_id   uuid references public.clinical_entries (id),
  add column if not exists parent_note_id    uuid references public.clinical_entries (id);

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'clinical_entries_status_check'
  ) then
    alter table public.clinical_entries
      add constraint clinical_entries_status_check
      check (status in ('draft', 'signed', 'entered_in_error'));
  end if;
end $$;

-- A signed note has a signer and a time, and an unsigned one has neither.
-- Half a signature is not evidence of anything.
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'clinical_entries_signature_complete'
  ) then
    alter table public.clinical_entries
      add constraint clinical_entries_signature_complete
      check (
        (status = 'signed') = (signed_at is not null and signed_by_id is not null)
      );
  end if;
end $$;

comment on column public.clinical_entries.status is
  'draft | signed | entered_in_error. Changed only by sign_clinical_note() and '
  'mark_note_entered_in_error(); guard_clinical_entry_write() refuses any other path.';

comment on column public.clinical_entries.author_profile_id is
  'Who documented this, as the server observed it. Stamped from auth.uid() on '
  'insert. author_id/author_name/author_role remain the display snapshot taken '
  'at the time of writing and are not kept in step with the profile.';

comment on column public.clinical_entries.parent_note_id is
  'Set on an addendum, pointing at the signed note it appends to. The parent is '
  'never modified. The RPC that creates one lands in Phase 4.';

-- ---------------------------------------------------------------------------
-- 2. Backfill
--
-- author_id holds the auth uuid as text for everything the app has written.
-- The exception is the literal 'unknown_user' sentinel, and any row whose
-- author no longer has a profile. Those stay null, which the update policy
-- below reads as not-owned -- failing closed. Such a row can still be read,
-- and an administrator can retire it with mark_note_entered_in_error.
-- ---------------------------------------------------------------------------

update public.clinical_entries e
   set author_profile_id = p.id
  from public.profiles p
 where e.author_profile_id is null
   and e.author_id ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
   and p.id = e.author_id::uuid;

-- ---------------------------------------------------------------------------
-- 3. The server stamps authorship
-- ---------------------------------------------------------------------------

create or replace function public.stamp_clinical_entry_author()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- auth.uid() is null for a migration or a server-side import; those keep
  -- whatever was supplied rather than being blanked.
  if auth.uid() is not null then
    new.author_profile_id := auth.uid();
  end if;

  -- A note is born a draft. Nothing may insert one already signed: a
  -- signature is an act, recorded when it happens, not a field.
  new.status         := 'draft';
  new.signed_by      := null;
  new.signed_by_id   := null;
  new.signed_at      := null;
  new.cosigned_by    := null;
  new.cosigned_by_id := null;
  new.cosigned_at    := null;
  new.error_reason   := null;

  return new;
end;
$$;

drop trigger if exists clinical_entries_stamp_author on public.clinical_entries;
create trigger clinical_entries_stamp_author
  before insert on public.clinical_entries
  for each row execute function public.stamp_clinical_entry_author();

-- ---------------------------------------------------------------------------
-- 4. The guard
--
-- RLS is bypassed by every security definer function in this schema, so the
-- policy alone would leave the lifecycle enforced for clients and unenforced
-- for the twenty-odd RPCs that write clinical tables as their owner. This
-- trigger is where "a signed note does not change" actually lives.
--
-- The RPCs below announce themselves with a transaction-local setting rather
-- than being listed here by name, the same way retriage_encounter passes its
-- reason (20260919400000). set_config(..., true) expires with the
-- transaction, so the opening cannot outlive the statement that needed it.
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

  -- Identity repointing is not editing. merge_mci_patient moves signed notes
  -- onto the surviving chart and must keep working; see header section 3.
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

  if old.status <> 'draft'
     and (new.payload      is distinct from old.payload
          or new.type         is distinct from old.type
          or new.edit_history is distinct from old.edit_history
          or new.version      is distinct from old.version
          or new.updated_at   is distinct from old.updated_at) then
    raise exception
      'Clinical note % is % and its content cannot be changed. Record an addendum instead.',
      old.id, old.status
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

drop trigger if exists clinical_entries_guard_write on public.clinical_entries;
create trigger clinical_entries_guard_write
  before update on public.clinical_entries
  for each row execute function public.guard_clinical_entry_write();

-- ---------------------------------------------------------------------------
-- 5. The transitions
--
-- Each stamps its actor from auth.uid() and its time from the server. A
-- signature carrying a tablet's idea of the time is not one: the order in
-- which two clinicians signed is evidentiary, and a device with a wrong clock
-- would reorder it silently.
-- ---------------------------------------------------------------------------

create or replace function public.sign_clinical_note(p_note_id uuid)
returns public.clinical_entries
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note public.clinical_entries;
  v_name text;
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

  return v_note;
end;
$$;

create or replace function public.cosign_clinical_note(p_note_id uuid)
returns public.clinical_entries
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note public.clinical_entries;
  v_name text;
begin
  if not public.has_permission('cosign_clinical_note') then
    raise exception 'Permission denied: cosign_clinical_note' using errcode = 'insufficient_privilege';
  end if;

  select * into v_note from public.clinical_entries where id = p_note_id for update;
  if not found then
    raise exception 'Clinical note % not found', p_note_id using errcode = 'no_data_found';
  end if;

  if v_note.status <> 'signed' then
    raise exception 'Clinical note % is % and cannot be cosigned before it is signed', p_note_id, v_note.status
      using errcode = 'check_violation';
  end if;

  -- A cosignature is a second pair of eyes. One person cannot be both.
  if v_note.signed_by_id = auth.uid() then
    raise exception 'Clinical note % was signed by this user; a cosignature must come from somebody else', p_note_id
      using errcode = 'check_violation';
  end if;

  if v_note.cosigned_by_id is not null then
    raise exception 'Clinical note % was already cosigned at %', p_note_id, v_note.cosigned_at
      using errcode = 'check_violation';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.clinical_note_transition', '1', true);

  update public.clinical_entries
     set cosigned_at    = now(),
         cosigned_by_id = auth.uid(),
         cosigned_by    = coalesce(v_name, '')
   where id = p_note_id
  returning * into v_note;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action)
  values
    ('clinical_note', p_note_id::text, gen_random_uuid()::text, now(),
     coalesce(auth.uid()::text, ''), coalesce(v_name, ''), 'cosigned');

  return v_note;
end;
$$;

create or replace function public.mark_note_entered_in_error(
  p_note_id uuid,
  p_reason  text
)
returns public.clinical_entries
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note public.clinical_entries;
  v_name text;
begin
  if not public.has_permission('amend_clinical_note') then
    raise exception 'Permission denied: amend_clinical_note' using errcode = 'insufficient_privilege';
  end if;

  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'A reason is required to mark a clinical note entered in error'
      using errcode = 'check_violation';
  end if;

  select * into v_note from public.clinical_entries where id = p_note_id for update;
  if not found then
    raise exception 'Clinical note % not found', p_note_id using errcode = 'no_data_found';
  end if;

  if v_note.status = 'entered_in_error' then
    raise exception 'Clinical note % is already marked entered in error', p_note_id
      using errcode = 'check_violation';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.clinical_note_transition', '1', true);

  -- The row stays, struck through on the chart, with its reason. Retracting a
  -- statement is part of the record; deleting it is not.
  update public.clinical_entries
     set status       = 'entered_in_error',
         error_reason = btrim(p_reason)
   where id = p_note_id
  returning * into v_note;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, reason)
  values
    ('clinical_note', p_note_id::text, gen_random_uuid()::text, now(),
     coalesce(auth.uid()::text, ''), coalesce(v_name, ''), 'entered_in_error', btrim(p_reason));

  return v_note;
end;
$$;

revoke all on function public.sign_clinical_note(uuid)            from public;
revoke all on function public.cosign_clinical_note(uuid)          from public;
revoke all on function public.mark_note_entered_in_error(uuid, text) from public;
grant execute on function public.sign_clinical_note(uuid)            to authenticated;
grant execute on function public.cosign_clinical_note(uuid)          to authenticated;
grant execute on function public.mark_note_entered_in_error(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Policies
--
-- The `with check (status = 'draft')` is the load-bearing clause: it means no
-- client UPDATE can move a row into 'signed' whatever else it sends. Signing
-- exists in sign_clinical_note() or nowhere.
--
-- The `author_id = auth.uid()::text` branch covers rows the backfill could not
-- match to a profile but which do carry the caller's uid, so a clinician does
-- not lose a draft they were part-way through when this deploys.
-- ---------------------------------------------------------------------------

drop policy if exists clinical_entries_update on public.clinical_entries;
create policy clinical_entries_update on public.clinical_entries
  for update using (
    status = 'draft'
    and public.has_permission('enter_progress_note')
    and (
      author_profile_id = auth.uid()
      or (author_profile_id is null and author_id = auth.uid()::text)
    )
  )
  with check (status = 'draft');

-- Deletion was admin-only and unqualified. A signed note is a record; losing
-- it to a mis-click is not a recoverable mistake, and entered_in_error is the
-- supported way to retract one.
drop policy if exists clinical_entries_delete on public.clinical_entries;
create policy clinical_entries_delete on public.clinical_entries
  for delete using (public.is_admin() and status = 'draft');

-- ---------------------------------------------------------------------------
-- 7. Permissions
--
-- sign_clinical_note goes to every role that already holds
-- enter_progress_note and documents under its own name. Nurses sign nursing
-- notes, so 'nurse' is included.
--
-- cosign_clinical_note and amend_clinical_note are narrower: endorsing
-- somebody else's documentation, and retracting a signed record, are
-- supervisory acts.
-- ---------------------------------------------------------------------------

update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['sign_clinical_note']) as code
),
updated_at = now()
where id in ('admin', 'doctor', 'surgeon', 'anesthetist', 'nurse');

update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['cosign_clinical_note', 'amend_clinical_note']) as code
),
updated_at = now()
where id in ('admin', 'doctor', 'surgeon');

-- ---------------------------------------------------------------------------
-- 8. Indexes
--
-- The unsigned-notes worklist filters on status and author, and the chart
-- reads an encounter's notes newest-first. None of the three was indexed.
-- ---------------------------------------------------------------------------

create index if not exists clinical_entries_status_idx
  on public.clinical_entries (status);

create index if not exists clinical_entries_author_profile_id_idx
  on public.clinical_entries (author_profile_id);

create index if not exists clinical_entries_encounter_created_idx
  on public.clinical_entries (encounter_id, created_at desc);

-- ---------------------------------------------------------------------------
-- 9. Assertions
--
-- Fail the migration rather than deploy a lifecycle that does not hold.
-- ---------------------------------------------------------------------------

do $$
declare
  v_check text;
begin
  select pg_get_expr(conbin, conrelid) into v_check
    from pg_constraint
   where conname = 'clinical_entries_status_check';
  if v_check is null then
    raise exception 'clinical_entries_status_check did not survive the migration';
  end if;

  select with_check into v_check
    from pg_policies
   where schemaname = 'public'
     and tablename  = 'clinical_entries'
     and policyname = 'clinical_entries_update';
  if v_check is null or v_check not like '%draft%' then
    raise exception 'clinical_entries_update lost its with-check; a client could sign a note';
  end if;

  if not exists (
    select 1 from pg_trigger
     where tgname = 'clinical_entries_guard_write'
       and tgrelid = 'public.clinical_entries'::regclass
  ) then
    raise exception 'the guard trigger is not attached; security definer writes are unpoliced';
  end if;

  if exists (
    select 1 from public.clinical_entries where status not in ('draft', 'signed', 'entered_in_error')
  ) then
    raise exception 'a clinical entry holds a status outside the lifecycle';
  end if;
end $$;
