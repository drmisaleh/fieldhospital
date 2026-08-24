-- Same rationale as 20260823070000_anthropometrics_recorded_by_id.sql:
-- recorded_by (text, the name) is kept for backward-compat display of
-- pre-existing rows; recorded_by_id resolves the display name live via the
-- AuthController cache (getUserName).

alter table public.fluid_records
  add column if not exists recorded_by_id text;
