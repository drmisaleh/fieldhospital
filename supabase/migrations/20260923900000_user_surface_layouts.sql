-- Migration: 20260923900000_user_surface_layouts.sql
-- Description: Per-user arrangement of a customisable widget surface — which
-- widgets a clinician keeps on a screen, in what order, at what size. First
-- consumer is the encounter chart's Overview tab. See
-- docs/customisable-widget-surfaces-design.md §3.8.
--
-- The point of storing this server-side rather than on the device: these are
-- shared terminals. A clinician who arranges their chart at one workstation and
-- is then called to another should find it as they left it.
--
-- DATABASE IMPACT
--   Affected table    : NEW public.user_surface_layouts. No existing table or
--                       model is altered.
--   Schema change     : One table, two indexes, four RLS policies, comments.
--   Data migration    : None. Absence of a row means "use the role default in
--                       Dart" — there is nothing to backfill and nothing to seed.
--   RLS impact        : Four new owner-scoped policies. No existing policy is
--                       touched. public.has_permission() is deliberately NOT
--                       used; see section 3.
--   Index impact      : Adds a unique (created_by, surface_key) index — the
--                       upsert conflict target — plus an owner index. Nothing
--                       elsewhere is added or dropped.
--   Breaking change   : No. Every read path degrades to the role default, and a
--                       client meeting a newer schema_version leaves the row be.
--   Realtime          : Not published. See section 5.
--   PHI / audit       : None. The blob holds widget ids and integers: no patient
--                       identifier, no clinical value, nothing to audit. This is
--                       why there is no history trigger here, unlike most tables.

-- =============================================================================
-- 1. Table: public.user_surface_layouts
-- =============================================================================

create table if not exists public.user_surface_layouts (
  id uuid primary key default gen_random_uuid(),
  surface_key text not null,
  layout jsonb not null default '{}'::jsonb,
  schema_version integer not null default 1,
  -- NOT NULL and cascade, deviating from the sibling tables which allow a null
  -- created_by with on delete set null. A smart phrase written by a departed
  -- clinician may still be worth keeping; an ownerless layout is unreachable
  -- under the policies below and is simply garbage.
  --
  -- Worth knowing before this is relaxed: making it nullable is exactly what a
  -- future admin-published "default layout for this role" feature would need,
  -- alongside a role_id column and a configure_facility policy. That is a
  -- deliberate open question in §6 of the design doc, not an oversight here.
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.user_surface_layouts is
  'One clinician''s arrangement of one customisable widget surface. Cosmetic '
  'only: widget identifiers and grid spans, never patient data. A user with no '
  'row for a surface gets the default for their role, which lives in Dart.';

comment on column public.user_surface_layouts.surface_key is
  'Stable surface identifier declared by a SurfaceRegistry, e.g. encounter_overview.';

comment on column public.user_surface_layouts.layout is
  'Placements in reading order, the ids the user removed, and the ids this '
  'layout has already been reconciled against. See '
  'docs/customisable-widget-surfaces-design.md §3.4 for the shape.';

comment on column public.user_surface_layouts.schema_version is
  'Shape of the layout blob. A client that reads a version it does not know '
  'falls back to the role default and writes nothing, so an older build on a '
  'shared tablet mid-rollout cannot clobber a newer build''s arrangement.';

-- =============================================================================
-- 2. Indexes & Constraints
-- =============================================================================

-- One arrangement per user per surface. Also the conflict target the client
-- upserts against, so this index is load-bearing rather than merely tidy.
create unique index if not exists idx_user_surface_layouts_owner_surface
  on public.user_surface_layouts (created_by, surface_key);

create index if not exists idx_user_surface_layouts_created_by
  on public.user_surface_layouts (created_by);

-- =============================================================================
-- 3. Row-Level Security (RLS)
--
-- Owner-only, in both directions, for all four verbs. Note what is absent:
-- there is no has_permission() check anywhere here. Arranging your own screen
-- is not a privilege, and the server must never consult a layout row when
-- deciding what a user may see — the widgets themselves are permission-gated on
-- their own terms, and a row saying "show me the labs card" grants nothing.
-- =============================================================================

alter table public.user_surface_layouts enable row level security;

-- A clinician reads only their own arrangements.
create policy "user_surface_layouts_select"
  on public.user_surface_layouts
  for select
  to authenticated
  using (created_by = auth.uid());

-- And can only create one owned by themselves.
create policy "user_surface_layouts_insert"
  on public.user_surface_layouts
  for insert
  to authenticated
  with check (created_by = auth.uid());

-- The with check matters as much as the using: without it, a clinician could
-- reassign one of their rows to somebody else and change what that person sees.
create policy "user_surface_layouts_update"
  on public.user_surface_layouts
  for update
  to authenticated
  using (created_by = auth.uid())
  with check (created_by = auth.uid());

-- Deleting a row is how "reset to the default for my role" is implemented: the
-- absence of a row means the user follows the default, including future changes
-- to it, which writing a copy of today's default would not.
create policy "user_surface_layouts_delete"
  on public.user_surface_layouts
  for delete
  to authenticated
  using (created_by = auth.uid());

-- =============================================================================
-- 4. Assertions
--
-- Fail the migration rather than ship a table whose rows one clinician could
-- read or rewrite for another.
-- =============================================================================
do $$
declare
  v_policies int;
begin
  if not exists (
    select 1 from pg_tables
     where schemaname = 'public'
       and tablename = 'user_surface_layouts'
       and rowsecurity = true
  ) then
    raise exception
      'RLS is not enabled on user_surface_layouts. Every row would be readable '
      'by every authenticated user.';
  end if;

  select count(*) into v_policies
    from pg_policies
   where schemaname = 'public' and tablename = 'user_surface_layouts';

  if v_policies <> 4 then
    raise exception
      'user_surface_layouts has % policies, expected 4 (select, insert, '
      'update, delete). A missing verb is a silently broken feature; an extra '
      'one is an unreviewed grant.', v_policies;
  end if;

  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public'
       and table_name = 'user_surface_layouts'
       and column_name = 'created_by'
       and is_nullable = 'YES'
  ) then
    raise exception
      'created_by is nullable. An ownerless layout is unreachable under the '
      'policies and would accumulate as garbage.';
  end if;

  if not exists (
    select 1 from pg_indexes
     where schemaname = 'public'
       and tablename = 'user_surface_layouts'
       and indexname = 'idx_user_surface_layouts_owner_surface'
  ) then
    raise exception
      'the unique (created_by, surface_key) index is missing. It is the upsert '
      'conflict target, so saving a layout would insert a duplicate row each '
      'time rather than update the existing one.';
  end if;
end $$;

-- =============================================================================
-- 5. Realtime — deliberately not added
--
-- A layout is read once per surface per session and written only by its own
-- owner, from the device they are sitting at. A subscription per user per
-- surface would buy nothing and would fight the optimistic local state the
-- client keeps while a clinician is dragging cards around. If a genuine
-- multi-device case appears, add it then, with a reason.
-- =============================================================================
