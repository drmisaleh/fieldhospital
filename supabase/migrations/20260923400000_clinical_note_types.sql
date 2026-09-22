-- Migration: 20260923400000_clinical_note_types.sql
-- Description: Phase 1b of the clinical note composer
-- (docs/clinical-note-composer-design.md). Makes the set of note types a
-- table a department can extend, instead of eight values frozen into a
-- Postgres enum, and adds the read gate that a confidential note type needs.
--
-- 1. The type was an enum, so adding one meant a migration.
--
--    clinical_entries.type was public.clinical_entry_type, eight values fixed
--    in 20260822193000. A field hospital that wants a transfer note, an
--    operative note or a discharge summary should not need a deployment to
--    get one. The column becomes text with a foreign key to
--    clinical_note_types(code), seeded with the eight codes already in use so
--    every existing row stays valid and every existing Dart
--    ClinicalEntryType.name still matches.
--
-- 2. A note type can be confidential, and the old policy did not know that.
--
--    clinical_entries_select is `using (is_active_user())` -- any active
--    account reads every note. That is right for the eight types in use and
--    wrong the moment a counselling or safeguarding type exists, which is
--    exactly what a configurable catalogue invites somebody to add.
--
--    is_sensitive on the type, and has_permission_strict('read_sensitive_note')
--    in the policy. Strict rather than ordinary for the reason
--    20260922900000 records: has_permission() short-circuits role admin to
--    true, which is correct for operational permissions and wrong for a
--    confidential clinical narrative. Administering a hospital is not
--    treating in it.
--
--    Nothing is marked sensitive by this migration. MHPSS narratives live in
--    mhpss_session_notes behind their own seal and are not moving; the flag
--    is here so that a type added later can be, without another migration.
--
-- 3. What this does NOT do: give the client new payload shapes.
--
--    The eight Dart payload classes are the shapes the app can render. A type
--    added to this table has no bespoke class, so it documents through the
--    generic note shape -- a title and a narrative. The catalogue is display
--    and policy metadata; it is not a schema for arbitrary content. The
--    companion Dart change makes an unrecognised code fall back to
--    genericNote, which is what it is, rather than to initialAssessment,
--    which it is not.
--
-- DATABASE IMPACT
--   table  clinical_note_types      new; seeded with 8 in-use + 6 further codes
--   table  clinical_entries         type: enum -> text, FK to note types
--   type   clinical_entry_type      dropped; nothing else referenced it
--   view   clinical_note_headers    new; timeline rows without the payload
--   RLS    clinical_entries_select  replaced: sensitive types gated strictly
--   perms  read_sensitive_note      new; granted to no seeded role
--   breaking  a role cannot read a sensitive-typed note without the new
--             permission; no type is sensitive today, so nothing changes yet

-- ---------------------------------------------------------------------------
-- 1. The catalogue
-- ---------------------------------------------------------------------------

create table if not exists public.clinical_note_types (
  id                 uuid primary key default gen_random_uuid(),
  code               text not null unique,
  name               text not null,
  description        text,
  category           text,
  requires_cosign    boolean not null default false,
  is_sensitive       boolean not null default false,
  allowed_permission text,
  active             boolean not null default true,
  sort_order         int  not null default 0,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

comment on table public.clinical_note_types is
  'The note types a facility offers. The eight seeded codes match '
  'ClinicalEntryType in Dart and carry bespoke payload shapes; a code added '
  'later documents through the generic note shape. Display and policy '
  'metadata, not a schema for arbitrary content.';

comment on column public.clinical_note_types.is_sensitive is
  'Reads require has_permission_strict(''read_sensitive_note''). Strict, so '
  'that role admin does not inherit access to a confidential narrative -- see '
  '20260922900000.';

comment on column public.clinical_note_types.requires_cosign is
  'Drives the cosign queue rather than hard-coding which roles need one. '
  'Consumed from Phase 4; cosign_clinical_note() does not read it yet.';

comment on column public.clinical_note_types.allowed_permission is
  'Permission a user needs to author this type. Null means the general '
  'enter_progress_note gate applies, which is the only rule in force today.';

-- The eight already in use. Codes are exactly ClinicalEntryType.name, which is
-- what the column holds and what the Dart model round-trips.
insert into public.clinical_note_types (code, name, description, category, sort_order) values
  ('initialAssessment', 'Initial Assessment', 'First clinical assessment of an encounter', 'assessment', 10),
  ('fullHxEx',          'Full History & Examination', 'Complete history and physical examination', 'assessment', 20),
  ('diagnosis',         'Diagnosis',          'Coded diagnosis with clinical reasoning', 'assessment', 30),
  ('consultation',      'Consultation',       'Specialty opinion on a referred question', 'consultation', 40),
  ('planOrders',        'Plan & Orders',      'Management plan and the orders carrying it out', 'plan', 50),
  ('clinicalProgress',  'Progress Note',      'Interval clinical progress', 'progress', 60),
  ('nurseProgress',     'Nursing Note',       'Nursing observations and interventions', 'progress', 70),
  ('genericNote',       'Note',               'Free clinical note', 'other', 80)
on conflict (code) do nothing;

-- Further types from §5 of the design. Seeded inactive: a facility turns on
-- what it actually uses rather than being handed fourteen pickers on day one.
insert into public.clinical_note_types
  (code, name, description, category, active, requires_cosign, sort_order) values
  ('procedureNote',     'Procedure Note',     'Bedside or minor procedure record', 'procedure', false, false, 90),
  ('operativeNote',     'Operative Note',     'Operative findings and technique', 'procedure', false, false, 100),
  ('preoperativeNote',  'Pre-operative Note', 'Pre-operative assessment and fitness', 'procedure', false, false, 110),
  ('postoperativeNote', 'Post-operative Note','Immediate post-operative course', 'procedure', false, false, 120),
  ('dischargeSummary',  'Discharge Summary',  'Summary of the admission at discharge', 'discharge', false, true, 130),
  ('transferNote',      'Transfer Note',      'Handover on transfer to another facility', 'discharge', false, false, 140)
on conflict (code) do nothing;

alter table public.clinical_note_types enable row level security;

create policy clinical_note_types_select on public.clinical_note_types
  for select using (public.is_active_user());

-- Only an administrator curates the catalogue, and only through a role that
-- already configures the facility.
create policy clinical_note_types_write on public.clinical_note_types
  for all using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

grant select on public.clinical_note_types to authenticated;

-- ---------------------------------------------------------------------------
-- 2. The column stops being an enum
--
-- Every existing value is one of the eight seeded codes, so the cast is
-- lossless and the foreign key is satisfiable immediately. The FK is what
-- stops a typo becoming a note type.
-- ---------------------------------------------------------------------------

do $$
begin
  if exists (
    select 1
      from information_schema.columns
     where table_schema = 'public' and table_name = 'clinical_entries'
       and column_name = 'type' and data_type = 'USER-DEFINED'
  ) then
    alter table public.clinical_entries
      alter column type type text using type::text;
  end if;
end $$;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'clinical_entries_type_fkey'
  ) then
    alter table public.clinical_entries
      add constraint clinical_entries_type_fkey
      foreign key (type) references public.clinical_note_types (code);
  end if;
end $$;

-- Nothing else ever referenced the enum: it was created in 20260822193000 and
-- used by this one column. Leaving it behind would invite a later migration to
-- cast back to it.
drop type if exists public.clinical_entry_type;

-- ---------------------------------------------------------------------------
-- 3. The read gate
--
-- Replaces `using (is_active_user())`. A type that is not sensitive reads
-- exactly as before, so this is a no-op for every note in the system today.
-- ---------------------------------------------------------------------------

drop policy if exists clinical_entries_select on public.clinical_entries;
create policy clinical_entries_select on public.clinical_entries
  for select using (
    public.is_active_user()
    and (
      not exists (
        select 1 from public.clinical_note_types t
         where t.code = clinical_entries.type and t.is_sensitive
      )
      or public.has_permission_strict('read_sensitive_note')
    )
  );

-- The version trail must not become a way around the gate: a sensitive note's
-- payload is in there too.
drop policy if exists clinical_note_versions_select on public.clinical_note_versions;
create policy clinical_note_versions_select on public.clinical_note_versions
  for select using (
    public.is_active_user()
    and (
      not exists (
        select 1 from public.clinical_note_types t
         where t.code = clinical_note_versions.note_type and t.is_sensitive
      )
      or public.has_permission_strict('read_sensitive_note')
    )
  );

-- ---------------------------------------------------------------------------
-- 4. The timeline's view
--
-- §27: the encounter timeline must not load a note body per row. This is the
-- header only -- everything but payload -- so a chart with a hundred notes
-- reads a hundred short rows and fetches a body when one is opened.
--
-- security_invoker is not optional here. A Postgres view runs as its owner by
-- default, so without it this view reads clinical_entries as the table owner
-- and returns every row -- including the sensitive-typed ones the policy two
-- sections above exists to withhold. Caught in a scratch database: a doctor
-- without read_sensitive_note saw one note through the table and two through
-- the view.
-- ---------------------------------------------------------------------------

create or replace view public.clinical_note_headers
with (security_invoker = true) as
select e.id,
       e.encounter_id,
       e.patient_id,
       e.type,
       t.name as type_name,
       t.category as type_category,
       e.status,
       e.author_id,
       e.author_name,
       e.author_role,
       e.author_department,
       e.author_profile_id,
       e.created_at,
       e.updated_at,
       e.version,
       e.signed_at,
       e.signed_by,
       e.cosigned_at,
       e.cosigned_by,
       e.parent_note_id
  from public.clinical_entries e
  left join public.clinical_note_types t on t.code = e.type;

comment on view public.clinical_note_headers is
  'Timeline rows without the note body. security_invoker makes it read '
  'clinical_entries as the caller, so it inherits that table''s row level '
  'security -- the sensitive-type gate included -- instead of bypassing it as '
  'an owner-rights view would.';

grant select on public.clinical_note_headers to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Assertions
-- ---------------------------------------------------------------------------

do $$
declare
  v_orphans int;
begin
  select count(*) into v_orphans
    from public.clinical_entries e
    left join public.clinical_note_types t on t.code = e.type
   where t.code is null;
  if v_orphans > 0 then
    raise exception '% clinical entries hold a type with no catalogue row', v_orphans;
  end if;

  if exists (select 1 from pg_type where typname = 'clinical_entry_type') then
    raise exception 'the clinical_entry_type enum survived the migration';
  end if;

  if not exists (
    select 1 from pg_policies
     where schemaname = 'public' and tablename = 'clinical_entries'
       and policyname = 'clinical_entries_select'
       and qual like '%read_sensitive_note%'
  ) then
    raise exception 'the select policy lost its sensitive-type gate';
  end if;

  if not exists (
    select 1 from pg_policies
     where schemaname = 'public' and tablename = 'clinical_note_versions'
       and policyname = 'clinical_note_versions_select'
       and qual like '%read_sensitive_note%'
  ) then
    raise exception 'the version trail is a way around the sensitive-type gate';
  end if;

  if (select count(*) from public.clinical_note_types where active) < 8 then
    raise exception 'the eight in-use note types are not all active';
  end if;

  -- Without security_invoker the view reads as its owner and hands back the
  -- rows the select policy withholds.
  if not exists (
    select 1 from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relname = 'clinical_note_headers'
       and c.reloptions @> array['security_invoker=true']
  ) then
    raise exception
      'clinical_note_headers is not security_invoker; it bypasses the '
      'sensitive-type gate on clinical_entries';
  end if;
end $$;
