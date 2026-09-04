-- Migration: 20260902220000_drop_requested_by_from_actions.sql
-- Description: Drop redundant requested_by column from actions table,
-- retain requested_by_id as single canonical author/requester ID, and set default to auth.uid().

-- 1. Backfill requested_by_id from requested_by where requested_by_id is null
update public.actions
set requested_by_id = requested_by
where requested_by_id is null and requested_by is not null;

-- 2. Drop the redundant requested_by column
alter table public.actions
  drop column if exists requested_by;

-- 3. Set default to auth.uid()::text for automatic authenticated user logging
alter table public.actions
  alter column requested_by_id set default auth.uid()::text;
