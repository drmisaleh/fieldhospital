-- Migration: 20260916200000_clinical_modules.sql
-- Description: Clinical modules - what a chart shows becomes a set, and a
-- chart may hold a set of its own.
--
-- A service line said one thing about what its encounters show:
-- uses_maternity_records. That boolean had two problems. It could only ever
-- describe maternity, so stoma closure and stump revision had nowhere to
-- live; and it tied the records a chart shows to the team that owns the
-- patient, so the only way to put the partograph away was to take the woman
-- off Maternity and out of its census.
--
-- Modules separate the two. A line carries a set of them, and a chart may
-- carry its own set that overrides the line's - which is how a module gets
-- attached to one visit without moving the patient anywhere.
--
--   - service_lines.capabilities: the modules every chart on the line shows.
--     Backfilled from uses_maternity_records.
--   - encounters.modules: NULL means "follow the line". A list, the empty one
--     included, is the clinician's decision for that chart and wins. Not
--     inherited from parent_encounter_id the way service_line_id is: an
--     override is a statement about one chart, not about the patient.
--   - uses_maternity_records is kept, not dropped, and kept in step by a
--     trigger, so an app build that has not been updated keeps working in
--     both directions and a rollback loses nothing.
--   - No check constraint on either array. A module is code - a newer build
--     must be able to write one this database has not been told about yet,
--     and it runs in a field hospital where builds lag. Unknown values are
--     ignored by the app rather than rejected here.
--   - service_line_id, the CareUnitRouter's routing and is_outlier are
--     untouched: a module is not a team.

-- ---------------------------------------------------------------------------
-- 1. service_lines.capabilities
-- ---------------------------------------------------------------------------
alter table public.service_lines
  add column if not exists capabilities text[] not null default '{}';

comment on column public.service_lines.capabilities is
  'Clinical modules every chart on this line shows. Known to the app today: '
  'maternity, stoma_closure, stump_revision, burns, pediatrics, trauma. '
  'Deliberately unconstrained - an unknown value is ignored, not rejected.';

-- ---------------------------------------------------------------------------
-- 2. Backfill from the boolean this replaces
-- ---------------------------------------------------------------------------
update public.service_lines
   set capabilities = capabilities || 'maternity'::text
 where uses_maternity_records
   and not ('maternity' = any (capabilities));

-- ---------------------------------------------------------------------------
-- 3. encounters.modules
-- ---------------------------------------------------------------------------
alter table public.encounters
  add column if not exists modules text[];

comment on column public.encounters.modules is
  'The clinician''s own module set for this chart. NULL means follow the '
  'service line''s capabilities; a list, the empty one included, overrides '
  'them. Not inherited from parent_encounter_id: an override is about one '
  'chart, so an admission opened from an ER visit starts on its line''s set.';

-- ---------------------------------------------------------------------------
-- 4. Keeping capabilities and the legacy flag in step
--
-- Not a one-way derive. An app build that predates this migration sends
-- uses_maternity_records and no capabilities; deriving one way round would
-- silently discard that edit. So whichever of the two actually changed in
-- this statement decides, and the other is brought into line.
-- ---------------------------------------------------------------------------
create or replace function public.service_lines_sync_capabilities()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    -- An older build inserts the boolean and leaves capabilities empty.
    if new.uses_maternity_records and not ('maternity' = any (new.capabilities)) then
      new.capabilities := new.capabilities || 'maternity'::text;
    end if;
  elsif new.capabilities is distinct from old.capabilities then
    -- capabilities is what moved, so it decides; the flag follows below.
    null;
  elsif new.uses_maternity_records is distinct from old.uses_maternity_records then
    -- Only the legacy flag moved: an older build, or a rollback.
    if new.uses_maternity_records then
      new.capabilities := new.capabilities || 'maternity'::text;
    else
      new.capabilities := array_remove(new.capabilities, 'maternity');
    end if;
  end if;

  new.uses_maternity_records := 'maternity' = any (new.capabilities);
  return new;
end;
$$;

drop trigger if exists service_lines_sync_capabilities on public.service_lines;
create trigger service_lines_sync_capabilities
  before insert or update of capabilities, uses_maternity_records
  on public.service_lines
  for each row execute function public.service_lines_sync_capabilities();

grant execute on function public.service_lines_sync_capabilities() to authenticated;

comment on column public.service_lines.uses_maternity_records is
  'Derived from capabilities by service_lines_sync_capabilities. Kept so an '
  'app build that predates modules still works, and so this migration can be '
  'rolled back without losing anything. Do not write it from new code.';

-- ---------------------------------------------------------------------------
-- 5. RLS and realtime: nothing to do, stated so nobody goes looking
--
-- Both tables already have row level security and are already in the
-- supabase_realtime publication - service_lines from 20260915300000,
-- encounters from the original schema - and a new column inherits the
-- table's policies and flows through the publication unchanged. Adding a
-- policy here would only duplicate one that exists.
-- ---------------------------------------------------------------------------

-- To find lines whose modules and legacy flag ever disagree (they should not,
-- the trigger owns it):
--   select id, name, capabilities, uses_maternity_records
--     from public.service_lines
--    where uses_maternity_records <> ('maternity' = any (capabilities));
