-- Backfill and drop redundant `taken_by` column from `public.vitals`
-- (using `created_by` for author/recorder user ID) and redundant
-- `recorded_by` from `public.anthropometrics` (using `recorded_by_id`).

-- 1. Vitals: backfill created_by with taken_by if created_by is null
update public.vitals
set created_by = taken_by
where created_by is null and taken_by is not null;

-- Drop taken_by column from vitals
alter table public.vitals
  drop column if exists taken_by;

-- 2. Anthropometrics: backfill recorded_by_id with recorded_by if recorded_by_id is null
update public.anthropometrics
set recorded_by_id = recorded_by
where recorded_by_id is null and recorded_by is not null;

-- Drop recorded_by column from anthropometrics
alter table public.anthropometrics
  drop column if exists recorded_by;
