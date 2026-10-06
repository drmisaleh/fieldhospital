-- A clinic says how many patients it can see in a day.
--
-- Booking checked only that the clinic ran on the day chosen, so a clinic
-- with one doctor could be given eighty bookings for a Monday and nobody
-- would know until the queue formed. Epic books into slots on provider
-- templates; a field clinic runs a list, so this is a list's limit instead:
-- daily_capacity, the visits a clinic takes in a day. Null is no limit.
--
-- It is a warning, not a refusal - the booking dialog and the sign-off say
-- the day is full and offer the next day with space, and the clerk may book
-- anyway for the patient who cannot come back another day. So the column is
-- all the server holds.

alter table public.outpatient_clinics
  add column if not exists daily_capacity integer;

alter table public.outpatient_clinics
  drop constraint if exists outpatient_clinics_daily_capacity_positive;
alter table public.outpatient_clinics
  add constraint outpatient_clinics_daily_capacity_positive
  check (daily_capacity is null or daily_capacity > 0);

comment on column public.outpatient_clinics.daily_capacity is
  'How many visits the clinic takes in a day; null for no limit. A warning when booking, not a refusal.';
