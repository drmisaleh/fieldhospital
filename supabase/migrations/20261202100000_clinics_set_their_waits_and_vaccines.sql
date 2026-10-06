-- A clinic sets its own wait limits and its own vaccination schedule.
--
-- The board coloured a wait amber at 30 minutes and red at 60 (10 and 20
-- once ready for the doctor), and the care gaps checked every child against
-- the WHO EPI baseline: the same in a busy general clinic as in a dressing
-- clinic, and the same in every country, though each programme moves doses
-- and adds its own (yellow fever, a second IPV, the meningococcal vaccine).
--
-- outpatient_clinics gains:
--   wait_long_minutes, wait_too_long_minutes    the waiting room
--   ready_long_minutes, ready_too_long_minutes  ready for the doctor
--   vaccine_schedule  the doses a child is checked against, a jsonb array of
--                     {vaccine, dose, label, dueAtDays, dueAtLabel}
-- Each null keeps the app's default: 30/60 and 10/20 minutes, the WHO EPI
-- baseline (lib/data/models/immunisation.dart). Read by the app only; the
-- server holds and checks them.

alter table public.outpatient_clinics
  add column if not exists wait_long_minutes      integer,
  add column if not exists wait_too_long_minutes  integer,
  add column if not exists ready_long_minutes     integer,
  add column if not exists ready_too_long_minutes integer,
  add column if not exists vaccine_schedule       jsonb;

alter table public.outpatient_clinics
  drop constraint if exists outpatient_clinics_wait_limits_valid;
alter table public.outpatient_clinics
  add constraint outpatient_clinics_wait_limits_valid check (
    (wait_long_minutes is null or wait_long_minutes > 0)
    and (wait_too_long_minutes is null or wait_too_long_minutes > 0)
    and (ready_long_minutes is null or ready_long_minutes > 0)
    and (ready_too_long_minutes is null or ready_too_long_minutes > 0)
    and (wait_long_minutes is null or wait_too_long_minutes is null
         or wait_too_long_minutes > wait_long_minutes)
    and (ready_long_minutes is null or ready_too_long_minutes is null
         or ready_too_long_minutes > ready_long_minutes)
  );

alter table public.outpatient_clinics
  drop constraint if exists outpatient_clinics_vaccine_schedule_is_a_list;
alter table public.outpatient_clinics
  add constraint outpatient_clinics_vaccine_schedule_is_a_list
  check (vaccine_schedule is null or jsonb_typeof(vaccine_schedule) = 'array');

comment on column public.outpatient_clinics.wait_long_minutes is
  'Minutes waiting after which the board shows the wait amber; null for 30.';
comment on column public.outpatient_clinics.wait_too_long_minutes is
  'Minutes waiting after which the board shows the wait red; null for 60.';
comment on column public.outpatient_clinics.ready_long_minutes is
  'Minutes ready for the doctor after which the board shows it amber; null for 10.';
comment on column public.outpatient_clinics.ready_too_long_minutes is
  'Minutes ready for the doctor after which the board shows it red; null for 20.';
comment on column public.outpatient_clinics.vaccine_schedule is
  'The childhood doses its care gaps check, [{vaccine, dose, label, dueAtDays, dueAtLabel}]; null for the WHO EPI baseline.';
