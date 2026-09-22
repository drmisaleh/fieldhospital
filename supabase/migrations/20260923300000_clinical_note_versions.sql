-- Migration: 20260923300000_clinical_note_versions.sql
-- Description: Phase 1a of the clinical note composer
-- (docs/clinical-note-composer-design.md). Takes the version history of a
-- clinical note away from the client and puts it in a table the client cannot
-- write.
--
-- 1. The trail was built by the thing it was a trail of.
--
--    updateClinicalEntry reads the existing row, nests it into the new one's
--    history, and sends the whole array back
--    (supabase_database_service.dart:544, database_service.dart:2171). A
--    client that sends a different array wins. A trail its writer chooses is
--    not a trail, and Phase 0 closed the policy hole above it while leaving
--    this one open on purpose -- it needs a table and a data migration, and
--    holding the authorization fix behind that would have left the wider
--    problem open for longer.
--
--    Versions are now written by an AFTER trigger, from the row the database
--    actually committed. clinical_note_versions has no insert, update or
--    delete policy at all: the trigger is security definer and writes as the
--    table owner, so nothing reachable from PostgREST can add, alter or
--    remove a version.
--
-- 2. edit_history grew with the square of the edit count.
--
--    It is `List<ClinicalEntry> editHistory` -- each version embedding every
--    prior version of itself. Twenty edits carried twenty nested copies of
--    the payload. 20260822193200 says as much in a comment: it was kept "to
--    match existing semantics exactly rather than redesigning versioning".
--    This is that redesign. The column is unnested into rows and dropped.
--
-- 3. Not every write is a version.
--
--    merge_mci_patient repoints patient_id on every note of a merged chart.
--    Versioning that would write a snapshot per note per merge and say
--    nothing about the documentation. The trigger fires on content, type,
--    status and cosignature, and ignores identity repointing -- the same
--    distinction guard_clinical_entry_write() draws for a different reason.
--
--    For the same reason clinical_note_versions is keyed by note_id alone and
--    carries no patient_id. It follows its note through a merge with no work,
--    and there is nothing here for merge_mci_patient to repoint. A
--    denormalised patient_id would have created that obligation, and a new
--    clinical table missing from the merge is how notes end up orphaned on a
--    tombstone (20260922500000 exists because that happened).
--
-- 4. Where audit rows come from.
--
--    The Phase 0 transitions already write their own audit_events rows, with
--    the retraction reason attached. This trigger therefore writes audit only
--    for 'created' and 'edited', which nothing else records, and writes a
--    version row for every change including those three. A signed note's
--    snapshot has to be in the table -- that immutable version is what the
--    signature is a signature of.
--
-- DATABASE IMPACT
--   table  clinical_note_versions   new; RLS on, select only, no write policy
--   table  clinical_entries         edit_history dropped after backfill
--   data   clinical_note_versions   backfilled from edit_history, plus one row
--                                   per existing note for its current content
--   fn     snapshot_clinical_entry_version   new, AFTER INSERT OR UPDATE
--   fn     guard_clinical_entry_write        restated: the edit_history term
--                                            removed, otherwise verbatim
--   index  clinical_entries(type)   added; §35 of the design
--   merge  no change, by construction (see header section 3)
--   breaking  ClinicalEntry.editHistory no longer exists; the history dialog
--             reads clinical_note_versions instead

-- ---------------------------------------------------------------------------
-- 1. The table
-- ---------------------------------------------------------------------------

create table if not exists public.clinical_note_versions (
  id             uuid primary key default gen_random_uuid(),
  note_id        uuid not null references public.clinical_entries (id) on delete cascade,
  version_number int  not null,
  note_type      text not null,
  payload        jsonb not null default '{}'::jsonb,
  change_type    text not null,
  created_by     text not null default '',
  created_by_id  uuid references public.profiles (id),
  created_at     timestamptz not null default now(),
  unique (note_id, version_number),
  constraint clinical_note_versions_change_type_check check (
    change_type in ('created', 'edited', 'signed', 'cosigned', 'entered_in_error', 'imported')
  )
);

comment on table public.clinical_note_versions is
  'Immutable version history of clinical_entries, written only by '
  'snapshot_clinical_entry_version(). No insert, update or delete policy '
  'exists: a version a client can write is not a version. Keyed by note_id '
  'alone so it follows its note through merge_mci_patient untouched.';

comment on column public.clinical_note_versions.change_type is
  '''imported'' marks a row recovered from the legacy edit_history column, '
  'where whether a snapshot was a creation or an edit was not recorded.';

comment on column public.clinical_note_versions.note_type is
  'The note type as at this version. Held here rather than read from the '
  'parent because the payload shape depends on it and a type can change.';

create index if not exists clinical_note_versions_note_id_created_idx
  on public.clinical_note_versions (note_id, created_at);

-- §35: the unsigned-notes worklist and the type filter. status and
-- author_profile_id were indexed in Phase 0; type was not.
create index if not exists clinical_entries_type_idx
  on public.clinical_entries (type);

alter table public.clinical_note_versions enable row level security;

-- Readable by anyone who may read clinical notes, on the same terms. There is
-- deliberately no insert, update or delete policy; see the table comment.
create policy clinical_note_versions_select on public.clinical_note_versions
  for select using (public.is_active_user());

grant select on public.clinical_note_versions to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Backfill
--
-- Each edit_history element is a whole ClinicalEntry.toMap(), so its payload
-- sits under a key equal to its own type name -- the same identity
-- _clinicalEntryFromRow relies on to restore a row. Array order is already
-- chronological: the client appends with [...existing, snapshot].
--
-- A note with no history still gets a row, for its current content, so the
-- invariant is uniform afterwards: the highest version_number of a note is
-- what the note says now.
-- ---------------------------------------------------------------------------

do $$
declare
  v_history int;
  v_current int;
begin
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'clinical_entries'
       and column_name = 'edit_history'
  ) then
    raise notice 'edit_history already gone; backfill skipped';
    return;
  end if;

  insert into public.clinical_note_versions
    (note_id, version_number, note_type, payload, change_type,
     created_by, created_by_id, created_at)
  select e.id,
         h.ord::int,
         coalesce(h.elem->>'type', e.type::text),
         coalesce(h.elem -> (h.elem->>'type'), '{}'::jsonb),
         'imported',
         coalesce(h.elem->>'authorName', ''),
         case
           when h.elem->>'authorId' ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
             then (h.elem->>'authorId')::uuid
         end,
         coalesce(
           nullif(h.elem->>'updatedAt', '')::timestamptz,
           nullif(h.elem->>'createdAt', '')::timestamptz,
           e.created_at)
    from public.clinical_entries e
    cross join lateral jsonb_array_elements(coalesce(e.edit_history, '[]'::jsonb))
         with ordinality as h(elem, ord)
   where jsonb_typeof(e.edit_history) = 'array'
  on conflict (note_id, version_number) do nothing;

  get diagnostics v_history = row_count;

  -- The live content, one version above whatever history it had.
  insert into public.clinical_note_versions
    (note_id, version_number, note_type, payload, change_type,
     created_by, created_by_id, created_at)
  select e.id,
         case when jsonb_typeof(e.edit_history) = 'array'
              then jsonb_array_length(e.edit_history) else 0 end + 1,
         e.type::text,
         coalesce(e.payload, '{}'::jsonb),
         'imported',
         coalesce(e.author_name, ''),
         e.author_profile_id,
         coalesce(e.updated_at, e.created_at)
    from public.clinical_entries e
  on conflict (note_id, version_number) do nothing;

  get diagnostics v_current = row_count;

  raise notice 'clinical_note_versions backfilled: % historical, % current',
    v_history, v_current;
end $$;

alter table public.clinical_entries drop column if exists edit_history;

-- ---------------------------------------------------------------------------
-- 3. The trigger
--
-- version_number is max+1 per note. Two concurrent edits to one note would
-- collide on the unique constraint and the second would raise rather than
-- overwrite. That is the intended failure: only the author may edit their own
-- draft (Phase 0), so concurrent edits mean two sessions of one person, and
-- losing one silently is worse than refusing it.
-- ---------------------------------------------------------------------------

create or replace function public.snapshot_clinical_entry_version()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_change text;
  v_next   int;
  v_name   text;
begin
  if tg_op = 'INSERT' then
    v_change := 'created';
  elsif new.status is distinct from old.status then
    v_change := case new.status
                  when 'signed'           then 'signed'
                  when 'entered_in_error' then 'entered_in_error'
                  else 'edited'
                end;
  elsif new.cosigned_at is distinct from old.cosigned_at then
    v_change := 'cosigned';
  elsif new.payload is distinct from old.payload
     or new.type    is distinct from old.type then
    v_change := 'edited';
  else
    -- Identity repointing by merge_mci_patient, or a no-op write. Neither is
    -- a version of the documentation.
    return null;
  end if;

  select coalesce(max(version_number), 0) + 1
    into v_next
    from public.clinical_note_versions
   where note_id = new.id;

  select name into v_name from public.profiles where id = auth.uid();

  insert into public.clinical_note_versions
    (note_id, version_number, note_type, payload, change_type, created_by, created_by_id)
  values
    (new.id, v_next, new.type::text, coalesce(new.payload, '{}'::jsonb), v_change,
     coalesce(v_name, new.author_name, ''), auth.uid());

  -- The Phase 0 transitions write their own audit rows, and the retraction
  -- carries a reason this trigger does not have. Only the two nothing else
  -- records are written here.
  if v_change in ('created', 'edited') then
    insert into public.audit_events
      (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, changes)
    values
      ('clinical_note', new.id::text, gen_random_uuid()::text, now(),
       coalesce(auth.uid()::text, ''), coalesce(v_name, new.author_name, ''), v_change,
       jsonb_build_object('version', v_next));
  end if;

  return null;
end;
$$;

drop trigger if exists clinical_entries_snapshot_version on public.clinical_entries;
create trigger clinical_entries_snapshot_version
  after insert or update on public.clinical_entries
  for each row execute function public.snapshot_clinical_entry_version();

-- ---------------------------------------------------------------------------
-- 4. The Phase 0 guard, restated without the column this migration dropped
--
-- guard_clinical_entry_write() named new.edit_history among the content
-- columns it refuses to see changed on a signed note. plpgsql resolves record
-- fields at run time, so dropping the column does not fail the migration -- it
-- fails every later UPDATE of a non-draft note with `record "new" has no field
-- "edit_history"`.
--
-- That is worse than it sounds. Refusing an edit to a signed note is the
-- intent, so the error looks harmless. But the same branch is reached by
-- merge_mci_patient repointing a signed note onto the surviving chart, which
-- 20260923200000 went out of its way to keep working -- and post-MCI
-- reconciliation is irreversible and done under time pressure. Caught by
-- applying this migration to a scratch database and then exercising a merge.
--
-- The body is otherwise restated verbatim. plpgsql has no way to amend a
-- function in place.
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
     and (new.payload    is distinct from old.payload
          or new.type       is distinct from old.type
          or new.version    is distinct from old.version
          or new.updated_at is distinct from old.updated_at) then
    raise exception
      'Clinical note % is % and its content cannot be changed. Record an addendum instead.',
      old.id, old.status
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Assertions
-- ---------------------------------------------------------------------------

do $$
begin
  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'clinical_entries'
       and column_name = 'edit_history'
  ) then
    raise exception 'edit_history survived the migration';
  end if;

  -- Every note must have at least one version, or the backfill missed rows.
  if exists (
    select 1 from public.clinical_entries e
     where not exists (
       select 1 from public.clinical_note_versions v where v.note_id = e.id
     )
  ) then
    raise exception 'a clinical entry has no version row; the backfill is incomplete';
  end if;

  if exists (
    select 1 from pg_policies
     where schemaname = 'public' and tablename = 'clinical_note_versions'
       and cmd in ('INSERT', 'UPDATE', 'DELETE')
  ) then
    raise exception 'clinical_note_versions has a write policy; a client could forge a version';
  end if;

  if not exists (
    select 1 from pg_trigger
     where tgname = 'clinical_entries_snapshot_version'
       and tgrelid = 'public.clinical_entries'::regclass
  ) then
    raise exception 'the version trigger is not attached';
  end if;

  -- A function naming a dropped column compiles and then fails at run time,
  -- on whichever write happens to reach that branch first.
  if exists (
    select 1 from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prosrc like '%edit_history%'
  ) then
    raise exception
      'a server function still references edit_history, which no longer exists';
  end if;
end $$;
