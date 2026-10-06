-- Migration: 20261129200000_pin_care_is_kept_on_the_fixation.sql
-- Description: Each pinned device carries when its pin sites were last
-- cared for, so the ward can list what is due without reading every
-- observation in the hospital.
--
-- The ward's pin-site list needs, for every device still on with pins, the
-- last time its pins were cared for. Working that out on the device by
-- streaming fracture_observations would ship every neurovascular check and
-- cast check ever recorded to every ward tablet, and grow without end. So
-- the fixation row keeps the answer, the way an order keeps its last
-- standing-order run: a trigger on fracture_observations moves it forward
-- whenever pin-site care is recorded, and the ward streams only the
-- devices that are still on.
--
-- Forward only: a pin-site record entered late, for a time before the last
-- one, does not move the time back - the latest care is what the next one
-- is counted from.
--
-- DATABASE IMPACT
--   columns  fracture_fixations.last_pin_care_at, last_pin_site_grade   new;
--            written only by the trigger below
--   func     fracture_observations_note_pin_care   new; trigger (invoker:
--            whoever records pin care may already update fixations)
--   data     backfilled from existing pin-site observations
--   index    fracture_fixations_on_idx (devices still on)
--   breaking none

alter table public.fracture_fixations
  add column if not exists last_pin_care_at timestamptz,
  add column if not exists last_pin_site_grade int
    check (last_pin_site_grade is null or last_pin_site_grade between 0 and 6);

comment on column public.fracture_fixations.last_pin_care_at is
  'When this device''s pin sites were last cared for. Kept by '
  'fracture_observations_note_pin_care; never written by the app.';

create index if not exists fracture_fixations_on_idx
  on public.fracture_fixations (patient_id) where removed_at is null;

create or replace function public.fracture_observations_note_pin_care()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.kind = 'pinSite' and new.fixation_id is not null then
    update public.fracture_fixations x
       set last_pin_care_at = new.observed_at,
           last_pin_site_grade = new.pin_site_grade
     where x.id = new.fixation_id
       and (x.last_pin_care_at is null or x.last_pin_care_at <= new.observed_at);
  end if;
  return new;
end;
$$;

drop trigger if exists fracture_observations_note_pin_care on public.fracture_observations;
create trigger fracture_observations_note_pin_care
  after insert on public.fracture_observations
  for each row execute function public.fracture_observations_note_pin_care();

-- Backfill: the latest pin-site record of each device.
update public.fracture_fixations x
   set last_pin_care_at = latest.observed_at,
       last_pin_site_grade = latest.pin_site_grade
  from (
    select distinct on (fixation_id) fixation_id, observed_at, pin_site_grade
      from public.fracture_observations
     where kind = 'pinSite' and fixation_id is not null
     order by fixation_id, observed_at desc
  ) latest
 where latest.fixation_id = x.id;
