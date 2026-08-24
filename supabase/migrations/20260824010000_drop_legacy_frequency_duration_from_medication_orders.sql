-- Migration: Drop legacy frequency, duration, effective_date, and schedule_type columns from medication_orders
--
-- schedule and course jsonb objects are now the single source of truth for
-- prescription scheduling and course duration.

-- 1. Defensive backfill: ensure schedule has a valid structure for any row missing it.
update public.medication_orders
set schedule = jsonb_build_object(
  'kind', case
    when schedule_type = 'stat' or frequency = 'STAT' then 'oneTime'
    when schedule_type = 'prn' or frequency ilike '%prn%' then 'prn'
    when schedule_type = 'continuous' or frequency ilike '%continuous%' then 'continuous'
    when frequency = 'BID' or frequency = 'Q12H' then 'fixedInterval'
    when frequency = 'TID' then 'daily'
    when frequency = 'QID' then 'daily'
    when frequency = 'Q8H' then 'fixedInterval'
    when frequency = 'Q6H' then 'fixedInterval'
    when frequency = 'Q4H' then 'fixedInterval'
    else 'fixedInterval'
  end,
  'intervalHours', case
    when frequency = 'BID' or frequency = 'Q12H' then 12
    when frequency = 'Q8H' then 8
    when frequency = 'Q6H' then 6
    when frequency = 'Q4H' then 4
    when frequency = 'Q24H' or frequency = 'QD' or frequency = 'DAILY' or frequency = 'ONCE' then 24
    when frequency = 'QOD' then 48
    when frequency = 'Q72H' then 72
    else 24
  end,
  'timesPerDay', case
    when frequency = 'TID' then 3
    when frequency = 'QID' then 4
    else null
  end,
  'clockTimes', case
    when frequency = 'TID' then jsonb_build_array('08:00', '14:00', '20:00')
    when frequency = 'QID' then jsonb_build_array('08:00', '12:00', '16:00', '20:00')
    when frequency = 'QHS' then jsonb_build_array('21:00')
    else null
  end
)
where schedule is null;

-- 2. Defensive backfill: ensure course has a valid structure for any row missing it.
update public.medication_orders
set course = jsonb_build_object(
  'kind', case
    when schedule_type = 'stat' or frequency = 'STAT' then 'singleDose'
    when stop_at is not null then 'endDate'
    when duration is not null and duration ilike '%day%' then 'duration'
    when duration is not null and duration ilike '%dose%' then 'doseCount'
    else 'untilDiscontinued'
  end,
  'endDateTime', stop_at
)
where course is null;

-- 3. Drop legacy columns and enum type.
alter table public.medication_orders
  drop column if exists frequency,
  drop column if exists duration,
  drop column if exists effective_date,
  drop column if exists schedule_type;

drop type if exists public.medication_schedule_type;
