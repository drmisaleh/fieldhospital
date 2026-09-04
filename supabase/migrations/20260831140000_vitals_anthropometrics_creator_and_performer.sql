-- Migration: Enable dual-author tracking (Creator & Performer) for vitals and anthropometrics
-- Creator (created_by): The authenticated user who created the database record.
-- Performer (taken_by / recorded_by_id): The clinician or nurse who took the measurements.

-- -----------------------------------------------------------------------------
-- 1. Vitals Table
-- -----------------------------------------------------------------------------
alter table public.vitals
  add column if not exists created_by text,
  add column if not exists taken_by text;

-- Backfill missing values from each other if one is set
update public.vitals
set taken_by = coalesce(taken_by, created_by)
where taken_by is null and created_by is not null;

update public.vitals
set created_by = coalesce(created_by, taken_by)
where created_by is null and taken_by is not null;

-- -----------------------------------------------------------------------------
-- 2. Anthropometrics Table
-- -----------------------------------------------------------------------------
alter table public.anthropometrics
  add column if not exists created_by text,
  add column if not exists recorded_by_id text;

-- If recorded_by exists from earlier schema, backfill recorded_by_id and created_by
do $$
begin
  if exists (
    select 1 from information_schema.columns 
    where table_schema = 'public' 
      and table_name = 'anthropometrics' 
      and column_name = 'recorded_by'
  ) then
    execute 'update public.anthropometrics set recorded_by_id = coalesce(recorded_by_id, recorded_by) where recorded_by_id is null and recorded_by is not null';
    execute 'update public.anthropometrics set created_by = coalesce(created_by, recorded_by_id, recorded_by) where created_by is null';
  else
    execute 'update public.anthropometrics set created_by = coalesce(created_by, recorded_by_id) where created_by is null and recorded_by_id is not null';
    execute 'update public.anthropometrics set recorded_by_id = coalesce(recorded_by_id, created_by) where recorded_by_id is null and created_by is not null';
  end if;
end $$;
