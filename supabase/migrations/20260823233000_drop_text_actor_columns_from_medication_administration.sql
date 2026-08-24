-- Migration: Drop administered_by, witness, and amended_by text columns from medication_administration
-- The system now solely uses administered_by_id, witness_id, and amended_by_id referencing auth users.

alter table if exists public.medication_administration
  drop column if exists administered_by,
  drop column if exists witness,
  drop column if exists amended_by;
