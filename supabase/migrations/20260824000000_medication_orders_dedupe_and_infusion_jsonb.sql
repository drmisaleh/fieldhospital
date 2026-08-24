-- medication_orders schema cleanup.
--
-- Removes 16 columns that duplicated data already present on the existing
-- `schedule` jsonb column (or, for is_stat, trivially derivable from
-- schedule_type), and consolidates the 4 live/mutable continuous-infusion
-- runtime-state columns into a single `infusion_state` jsonb column —
-- matching the app's MedicationOrder model change in the same commit.
--
-- is_stat: always set as (schedule_type = 'stat') at every write site; never
--   an independent fact.
-- infusion_rate/concentration/carrier_fluid/dosing_unit/titration_target/
--   min_infusion_rate/max_infusion_rate: byte-for-byte duplicated inside
--   schedule's MedicationSchedule payload (same field names).
-- minimum_interval_minutes/max_dose_amount_per_24h/max_dose_unit: same —
--   duplicated inside schedule (minIntervalMinutes/maxDoseAmountPer24h/
--   maxDoseUnit).
-- max_daily_dose: free-text "legacy display, not enforced" string,
--   superseded by the structured pair above (regenerated as a Dart getter).
-- current_infusion_rate/current_infusion_status/paused_at_rate/
--   total_volume_infused_ml: live runtime state, grouped into
--   infusion_state jsonb — the migration's own original comment on this
--   table anticipated exactly this kind of split.

-- 1. Add infusion_state, backfilled from the 4 columns it replaces.
alter table public.medication_orders
  add column if not exists infusion_state jsonb;

update public.medication_orders
set infusion_state = jsonb_strip_nulls(jsonb_build_object(
  'currentRate', current_infusion_rate,
  'status', current_infusion_status,
  'pausedAtRate', paused_at_rate,
  'totalVolumeInfusedMl', total_volume_infused_ml
))
where current_infusion_rate is not null
   or current_infusion_status is not null
   or paused_at_rate is not null
   or total_volume_infused_ml is not null;

-- 2. Defensive backfill: ensure `schedule` carries the static
-- infusion/PRN fields for any row where they might be missing, before the
-- flat mirror columns are dropped below. The app has always derived
-- `schedule` from these flat fields at write time (MedicationOrder's
-- constructor), so this is a no-op for well-formed rows and just a safety
-- net for anything written outside that path.
update public.medication_orders
set schedule = jsonb_strip_nulls(jsonb_build_object(
    'infusionRate', infusion_rate,
    'concentration', concentration,
    'carrierFluid', carrier_fluid,
    'dosingUnit', dosing_unit,
    'titrationTarget', titration_target,
    'minInfusionRate', min_infusion_rate,
    'maxInfusionRate', max_infusion_rate,
    'minIntervalMinutes', minimum_interval_minutes,
    'maxDoseAmountPer24h', max_dose_amount_per_24h,
    'maxDoseUnit', max_dose_unit
  )) || schedule;

-- 3. Drop the now-redundant flat columns.
alter table public.medication_orders
  drop column if exists is_stat,
  drop column if exists infusion_rate,
  drop column if exists concentration,
  drop column if exists carrier_fluid,
  drop column if exists dosing_unit,
  drop column if exists titration_target,
  drop column if exists min_infusion_rate,
  drop column if exists max_infusion_rate,
  drop column if exists minimum_interval_minutes,
  drop column if exists max_dose_amount_per_24h,
  drop column if exists max_dose_unit,
  drop column if exists max_daily_dose,
  drop column if exists current_infusion_rate,
  drop column if exists current_infusion_status,
  drop column if exists paused_at_rate,
  drop column if exists total_volume_infused_ml;
