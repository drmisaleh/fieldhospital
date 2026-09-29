-- =============================================================================
-- smart_phrases: a clinician's phrase can be shared, and the hospital's can
-- be edited
-- =============================================================================
-- 20260923800000_smart_phrases made a phrase either the hospital's
-- (is_system, seeded, editable by nobody) or one clinician's, seen only by
-- them. Now:
--
--   personal  seen only by its author, unless they share it
--   shared    a personal phrase its author offers to everyone: colleagues
--             use it as it is, or copy it into their own list to change it;
--             only the author edits it
--   hospital  is_system: every clinician's, written and edited by whoever
--             configures the facility
--
-- author_name is the author's profile name when the phrase was saved, so a
-- colleague's `.` menu can say whose phrase it is without reading profiles.
--
-- The stamp trigger owns created_by, created_at, updated_at, author_name and
-- is_system after insert: a client sends what the phrase says and whether it
-- is shared, never who wrote it or when. It also fixes an update that sent
-- created_at = null and failed on the not-null constraint.
--
-- The code's shape is SmartPhrase.normalizeCode in
-- lib/data/models/smart_tools/smart_phrase.dart; test/smart_phrase_sharing_test.dart
-- reads both.

alter table public.smart_phrases
  add column if not exists shared boolean not null default false,
  add column if not exists author_name text;

comment on column public.smart_phrases.shared is
  'When true, a personal phrase is offered to every clinician; only its author may change it.';

comment on column public.smart_phrases.author_name is
  'The author''s profile name when the phrase was last saved; set by smart_phrases_stamp().';

comment on column public.smart_phrases.is_system is
  'When true, the phrase is the hospital''s: every clinician''s, edited by whoever configures the facility.';

-- Before the trigger exists, so filling the names does not also move every
-- phrase's updated_at.
update public.smart_phrases s
   set author_name = p.name
  from public.profiles p
 where p.id = s.created_by
   and s.author_name is null;

-- Checked for new and changed rows only: a phrase saved before this keeps
-- working until it is next edited.
alter table public.smart_phrases
  drop constraint if exists smart_phrases_code_shape;
alter table public.smart_phrases
  add constraint smart_phrases_code_shape
  check (code ~ '^[a-z0-9_-]{1,40}$') not valid;

create index if not exists idx_smart_phrases_shared
  on public.smart_phrases (shared)
  where shared;

-- -----------------------------------------------------------------------------
-- Stamp: who and when come from the server
-- -----------------------------------------------------------------------------
create or replace function public.smart_phrases_stamp()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := coalesce(auth.uid(), new.created_by);
    new.created_at := now();
  else
    new.created_by := old.created_by;
    new.created_at := old.created_at;
    new.is_system := old.is_system;
  end if;
  new.updated_at := now();
  -- The hospital's phrases are everyone's already.
  if new.is_system then
    new.shared := false;
  end if;
  new.author_name := (
    select p.name from public.profiles p where p.id = new.created_by
  );
  return new;
end;
$$;

drop trigger if exists smart_phrases_stamp on public.smart_phrases;
create trigger smart_phrases_stamp
  before insert or update on public.smart_phrases
  for each row execute function public.smart_phrases_stamp();

-- -----------------------------------------------------------------------------
-- Row-level security
-- -----------------------------------------------------------------------------
drop policy if exists "smart_phrases_select" on public.smart_phrases;
create policy "smart_phrases_select"
  on public.smart_phrases
  for select
  to authenticated
  using (
    created_by = auth.uid()
    or ((is_system or shared) and public.is_active_user())
  );

drop policy if exists "smart_phrases_insert" on public.smart_phrases;
create policy "smart_phrases_insert"
  on public.smart_phrases
  for insert
  to authenticated
  with check (
    (not is_system and created_by = auth.uid())
    or (is_system and public.has_permission('configure_facility'))
  );

drop policy if exists "smart_phrases_update" on public.smart_phrases;
create policy "smart_phrases_update"
  on public.smart_phrases
  for update
  to authenticated
  using (
    (not is_system and created_by = auth.uid())
    or (is_system and public.has_permission('configure_facility'))
  )
  with check (
    (not is_system and created_by = auth.uid())
    or (is_system and public.has_permission('configure_facility'))
  );

drop policy if exists "smart_phrases_delete" on public.smart_phrases;
create policy "smart_phrases_delete"
  on public.smart_phrases
  for delete
  to authenticated
  using (
    (not is_system and created_by = auth.uid())
    or (is_system and public.has_permission('configure_facility'))
  );

notify pgrst, 'reload schema';
