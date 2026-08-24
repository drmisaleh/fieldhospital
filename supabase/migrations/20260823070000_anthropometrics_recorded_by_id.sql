-- Adds recorded_by_id so anthropometric measurements can resolve the
-- recording user's display name from the AuthController cache (getUserName)
-- instead of a name string frozen at capture time. recorded_by (text, the
-- name) is kept for backward-compat display of pre-existing rows.

alter table public.anthropometrics
  add column if not exists recorded_by_id text;
