-- Same rationale as the anthropometrics/fluid_records recorded_by_id
-- migrations: the *_by text columns are kept for backward-compat display of
-- pre-existing rows, the new *_by_id columns let the app resolve a live
-- display name via the AuthController cache (getUserName) instead of a
-- name frozen at write time.

alter table public.medication_orders
  add column if not exists discontinued_by_id text;

alter table public.medication_administration
  add column if not exists administered_by_id text,
  add column if not exists witness_id text,
  add column if not exists amended_by_id text;

alter table public.medication_order_actions
  add column if not exists performed_by_id text;
