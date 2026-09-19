-- Phase 3: Unidentified Patients Schema Migration
-- Allows unconscious/unidentified casualties to be accepted without fabricating
-- a national ID, while preserving strict invariants for routine patients.
-- References: docs/mci-mode-design.md §Phase 3

-- Relax national_id NOT NULL constraint
alter table public.patients
  alter column national_id drop not null;

-- Add sentinel columns for unidentified patients
alter table public.patients
  add column if not exists is_unidentified boolean not null default false,
  add column if not exists dob_is_estimated boolean not null default false,
  add column if not exists unidentified_label text,
  add column if not exists identified_at timestamptz,
  add column if not exists identified_by_id uuid references auth.users (id);

-- Enforce that identified patients MUST retain a national_id
alter table public.patients
  drop constraint if exists patients_national_id_check;

alter table public.patients
  add constraint patients_national_id_check
  check ((not is_unidentified and national_id is not null) or is_unidentified);

-- Filtered index to rapidly find unidentified casualties awaiting reconciliation
create index if not exists patients_unidentified_idx
  on public.patients (is_unidentified)
  where is_unidentified is true;
