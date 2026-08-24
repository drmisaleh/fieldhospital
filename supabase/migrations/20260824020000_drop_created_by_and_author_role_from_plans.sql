-- Migration: Drop created_by and author_role text columns from plans
-- The system now solely uses created_by_id referencing auth users, resolved to a display name/role client-side.

alter table if exists public.plans
  drop column if exists created_by,
  drop column if exists author_role;
