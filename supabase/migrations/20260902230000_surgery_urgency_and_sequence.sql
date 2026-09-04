-- Migration: 20260902230000_surgery_urgency_and_sequence.sql
-- Description: Allow null priority in actions table, add top-level urgency column,
-- backfill urgency and sequence (default 0) in details jsonb for surgery actions, and clear priority for surgery.

-- 1. Make priority column nullable in actions table
alter table public.actions
  alter column priority drop not null,
  alter column priority set default null;

-- 2. Add top-level urgency column
alter table public.actions
  add column if not exists urgency text;

-- 3. Backfill urgency and clear priority for surgery records
update public.actions
set 
  urgency = coalesce(details->>'urgency', 'urgent'),
  priority = null
where category = 'surgery';

-- 4. Initialize sequence = 0 in details jsonb for surgery records if not already set
update public.actions
set details = jsonb_set(
  coalesce(details, '{}'::jsonb),
  '{sequence}',
  '0'::jsonb,
  true
)
where category = 'surgery' and (details->'sequence' is null);

-- 5. Add check constraint for allowed urgency values
alter table public.actions
  drop constraint if exists actions_urgency_check;

alter table public.actions
  add constraint actions_urgency_check
  check (urgency is null or urgency in ('elective', 'urgent', 'emergency'));

-- 6. Add partial index on surgery urgency
create index if not exists actions_surgery_urgency_idx
  on public.actions (urgency)
  where category = 'surgery';
