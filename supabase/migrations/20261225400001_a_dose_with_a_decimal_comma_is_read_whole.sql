-- A dose with a decimal comma is read whole.
--
-- _dose_parts takes the amount from the start of a dose as written, for the
-- PRN 24-hour total and the daily ceiling (record_medication_administration).
-- It read only a decimal point: "2,5 mg", as a French- or Arabic-region
-- keyboard types it, was read as 2, so the day's total came out short and a
-- maximum could be passed (the 2026-10-09 review).
--
-- Now:
--   "2,5" / ",5"         a decimal comma          2.5 / 0.5
--   "1,000" / "1,000.5"  commas grouping thousands 1000 / 1000.5
--   "2.5" / ".5" / "10"  as before
-- A comma before exactly three digits is read as grouping thousands: of the
-- two readings of "1,250" that is the larger, so a total it feeds errs on
-- the side of holding a dose, never of giving one too many.
--
-- DATABASE IMPACT
--   function  _dose_parts replaced (same signature, immutable)
--   tables / data / RLS / indexes  none

create or replace function public._dose_parts(p_dose text, p_unit text)
returns table(amount numeric, unit text)
language sql
immutable
set search_path = public
as $$
  with d as (
    select btrim(coalesce(p_dose, '')) as dose
  ),
  n as (
    select dose,
           (regexp_match(dose, '^([0-9]*(?:[.,][0-9]+)+|[0-9]+)'))[1] as raw
      from d
  )
  select case
           when raw is null then null
           -- 1,000 / 12,500,000 / 1,000.5: commas group thousands.
           when raw ~ '^[0-9]{1,3}(,[0-9]{3})+(\.[0-9]+)?$' then replace(raw, ',', '')::numeric
           -- 2,5 / ,5: a decimal comma.
           when raw ~ '^[0-9]*,[0-9]+$' then ('0' || replace(raw, ',', '.'))::numeric
           -- 2.5 / .5 / 10.
           when raw ~ '^[0-9]*\.?[0-9]+$' then ('0' || raw)::numeric
         end,
         coalesce(nullif(btrim(p_unit), ''),
                  -- What follows the whole number, never a piece of it.
                  (regexp_match(dose, '^[0-9]*(?:[.,][0-9]+)*\s*([^0-9.,\s]\S*)$'))[1])
    from n
$$;
