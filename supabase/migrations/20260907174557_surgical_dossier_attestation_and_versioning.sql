-- Migration: 20260907174557_surgical_dossier_attestation_and_versioning.sql
-- Description: Add the per-phase WHO attestation columns, the last-editor
-- columns, the optimistic-concurrency version, and the PACU observation
-- series to the surgical case dossier tables.
--
-- These are all written by the Dart models already. SupabaseDatabaseService
-- upserts each record's toMap() wholesale, so until these columns exist every
-- dossier save fails against PostgREST with an unknown-column error, rather
-- than merely losing the new fields.

-- ---------------------------------------------------------------------------
-- 1. WHO Surgical Safety Checklist: per-phase attestation
--
-- Sign In, Time Out and Sign Out are attested at different moments by
-- different people, which the single completed_by could not express. Each
-- phase is signed when it first completes, and the signature is cleared if the
-- phase is reopened, so all three are nullable.
-- ---------------------------------------------------------------------------
alter table public.who_surgical_checklists
  add column if not exists sign_in_by text,
  add column if not exists sign_in_by_id uuid references public.profiles (id) on delete set null,
  add column if not exists sign_in_at timestamptz,
  add column if not exists time_out_by text,
  add column if not exists time_out_by_id uuid references public.profiles (id) on delete set null,
  add column if not exists time_out_at timestamptz,
  add column if not exists sign_out_by text,
  add column if not exists sign_out_by_id uuid references public.profiles (id) on delete set null,
  add column if not exists sign_out_at timestamptz;

-- ---------------------------------------------------------------------------
-- 2. Last editor, on every dossier table
--
-- created_by records who opened the record; these record who last changed it.
-- Nullable: rows written before attribution existed have no editor to name.
-- ---------------------------------------------------------------------------
alter table public.who_surgical_checklists
  add column if not exists updated_by text,
  add column if not exists updated_by_id uuid references public.profiles (id) on delete set null;

alter table public.anesthesia_records
  add column if not exists updated_by text,
  add column if not exists updated_by_id uuid references public.profiles (id) on delete set null;

alter table public.perioperative_nurse_records
  add column if not exists updated_by text,
  add column if not exists updated_by_id uuid references public.profiles (id) on delete set null;

alter table public.pacu_records
  add column if not exists updated_by text,
  add column if not exists updated_by_id uuid references public.profiles (id) on delete set null;

-- ---------------------------------------------------------------------------
-- 3. Optimistic concurrency
--
-- The scrub nurse, anesthetist and surgeon document the same case at the same
-- time. Each write carries the version it was read at, so a save made against
-- a superseded version can be rejected instead of silently discarding the
-- other clinician's entry.
--
-- NOTE: this column is the storage half only. Rejecting a stale write requires
-- the client to update conditionally on version (or an RPC/trigger to do it);
-- SupabaseDatabaseService currently upserts unconditionally, so adding the
-- column alone does not yet protect anything in production.
-- ---------------------------------------------------------------------------
alter table public.who_surgical_checklists
  add column if not exists version integer not null default 0;

alter table public.anesthesia_records
  add column if not exists version integer not null default 0;

alter table public.perioperative_nurse_records
  add column if not exists version integer not null default 0;

alter table public.pacu_records
  add column if not exists version integer not null default 0;

-- ---------------------------------------------------------------------------
-- 4. PACU recovery as a series
--
-- Recovery is a series of assessments, not a state: Aldrete is scored on
-- arrival and at intervals until discharge. Assessments are never edited in
-- place — amending one appends a further version carrying the same
-- observationId — so every version is held here, in the record's own row,
-- alongside the aldrete_details snapshot of the latest one.
--
-- Shape of each element:
--   observationId, version, enteredAt, amendmentReason, recordedAt, aldrete,
--   painScore, airwayPatency, oxygenTherapy, nauseaVomiting, shivering,
--   notes, recordedBy, recordedById
-- ---------------------------------------------------------------------------
alter table public.pacu_records
  add column if not exists observations jsonb not null default '[]'::jsonb;

-- ---------------------------------------------------------------------------
-- 5. Backfill
--
-- Existing rows are treated as authored but never edited: the last editor is
-- the original author, and version 1 is the row as it stands, so the first
-- client write does not read as a conflict against version 0.
-- ---------------------------------------------------------------------------
update public.who_surgical_checklists
set updated_by = coalesce(updated_by, completed_by),
    updated_by_id = coalesce(updated_by_id, completed_by_id),
    version = greatest(version, 1);

update public.anesthesia_records
set updated_by = coalesce(updated_by, created_by),
    updated_by_id = coalesce(updated_by_id, created_by_id),
    version = greatest(version, 1);

update public.perioperative_nurse_records
set updated_by = coalesce(updated_by, created_by),
    updated_by_id = coalesce(updated_by_id, created_by_id),
    version = greatest(version, 1);

update public.pacu_records
set updated_by = coalesce(updated_by, created_by),
    updated_by_id = coalesce(updated_by_id, created_by_id),
    version = greatest(version, 1);

-- ---------------------------------------------------------------------------
-- 6. Indexes for the attestation trail
--
-- "What did this clinician sign off, and when" is the audit question these
-- columns exist to answer.
-- ---------------------------------------------------------------------------
create index if not exists idx_who_checklists_sign_in_by_id
  on public.who_surgical_checklists (sign_in_by_id)
  where sign_in_by_id is not null;

create index if not exists idx_who_checklists_time_out_by_id
  on public.who_surgical_checklists (time_out_by_id)
  where time_out_by_id is not null;

create index if not exists idx_who_checklists_sign_out_by_id
  on public.who_surgical_checklists (sign_out_by_id)
  where sign_out_by_id is not null;
