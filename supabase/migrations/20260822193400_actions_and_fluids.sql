-- Phase 1 schema design: the collapsed `actions` table + fluid_records.
--
-- This is the schema-level payoff for the migration: Firestore had 12
-- separate collections (one per ActionCategory) because it can't query
-- polymorphically across collections, so database_service.dart hand-rolled
-- a 12-way client-side stream merge (_combineActionCategoryStreams) to
-- present them as one list. All 12 Dart model classes already extend a
-- common ClinicalAction base with the same 14 fields, so one table with a
-- `category` discriminator is a direct fit — see the "ActionCategory
-- resolution" section of docs/supabase_migration/field_inventory.md.
--
-- `medication` is the one ActionCategory NOT stored here: MedicationActionOrder
-- is a Dart-side view over medication_orders, not a separate persisted shape.
-- Phase 2's realtime implementation for getActionsForPlanStream/
-- ForEncounterStream/ForPatientStream therefore merges two subscriptions
-- (this table + medication_orders), not twelve.
create table public.actions (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients (id),
  encounter_id uuid not null references public.encounters (id),
  plan_id uuid not null references public.plans (id),
  diagnosis_id uuid references public.diagnoses (id),
  requested_by text not null,
  requested_by_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  priority public.action_priority not null default 'routine',
  -- Free-text: status vocabulary is category-specific (lab uses
  -- "requested/completed/reported", surgery uses SurgeryStatus's 9 values,
  -- etc.) — see enums.sql for why this isn't a native enum.
  status text not null,
  category public.action_category not null,
  title text not null,
  description text,
  -- Category-specific tail (see field_inventory.md's "Category-specific
  -- tails" table for the exact shape per category). Surgery's tail is the
  -- largest (AnesthesiaRecord/NursingRecord/OperativeReport sub-objects +
  -- perioperative milestone timestamps); Firestore also had top-level
  -- "mirror" fields (operatingSurgeon, anesthesiaDoctor, scrubNurse, etc.)
  -- duplicated out of those nested objects purely so Firestore could query
  -- them — deliberately NOT carried forward here, since Postgres can query
  -- into JSONB directly (see the GIN index below).
  details jsonb not null default '{}'::jsonb,
  constraint actions_category_not_medication check (category <> 'medication')
);

create index actions_patient_id_idx on public.actions (patient_id);
create index actions_encounter_id_idx on public.actions (encounter_id);
create index actions_plan_id_idx on public.actions (plan_id);
create index actions_category_idx on public.actions (category);
-- For category-specific fields inside `details` that need to be queried
-- directly (e.g. surgery's preferredDate, lab/radiology's completedAt) —
-- promote those specific fields to real generated columns if/when a query
-- needs to filter or sort on them at the database level; this GIN index
-- covers ad-hoc containment queries (`details @> '{"key": "value"}'`) in the
-- meantime.
create index actions_details_gin_idx on public.actions using gin (details);

-- ---------------------------------------------------------------------------
-- fluid_records — fluid balance events (I/O)
-- ---------------------------------------------------------------------------
create table public.fluid_records (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients (id),
  encounter_id uuid not null references public.encounters (id),
  "timestamp" timestamptz not null,
  direction public.fluid_direction not null,
  category public.fluid_category not null,
  volume numeric not null,
  notes text,
  recorded_by text,
  status public.fluid_record_status not null default 'active',
  created_at timestamptz default now()
);

create index fluid_records_encounter_id_idx on public.fluid_records (encounter_id);
create index fluid_records_encounter_timestamp_idx on public.fluid_records (encounter_id, "timestamp" desc);
