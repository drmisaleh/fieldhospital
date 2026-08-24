-- Migration: Drop prescribing_clinician and prescribing_clinician_id from medication_orders
-- Removes the prescribing clinician column as clinician identity is captured at action level and manual input is removed.

alter table public.medication_orders
  drop column if exists prescribing_clinician,
  drop column if exists prescribing_clinician_id;
