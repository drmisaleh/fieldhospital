-- Migration: 20260911170000_blood_order_duration.sql
-- Description: A unit of blood runs over no more than 240 minutes.
--
-- Fluid therapy phase 2 prescribes blood with its transfusion detail in
-- fluid_profile.blood (BloodProductDetails in Dart), including
-- maxDurationMinutes, the time each unit may run over. The prescribing form
-- refuses more than 240 minutes - a unit must be completed within four hours
-- of leaving storage - and this holds the same rule for any other writer.
--
-- Blood orders from before phase 2 have no fluid_profile.blood (the phase 1
-- backfill recognised them by name only), so an absent blood object passes;
-- a present one must say 1-240 minutes.

do $$
begin
  alter table public.medication_orders
    add constraint medication_orders_blood_duration_check
    check (
      coalesce(therapy_category, 'medication') <> 'bloodProduct'
      or fluid_profile -> 'blood' is null
      or (jsonb_typeof(fluid_profile -> 'blood' -> 'maxDurationMinutes') = 'number'
          and (fluid_profile -> 'blood' ->> 'maxDurationMinutes')::numeric between 1 and 240)
    );
exception when duplicate_object then null;
end $$;
