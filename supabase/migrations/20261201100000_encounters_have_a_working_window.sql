-- The app streams the encounters it is working with, not every encounter
-- the hospital has ever had.
--
-- Every signed-in device subscribed to the whole encounters table
-- (getAllEncountersStream): every visit, admission and ER attendance since
-- the hospital opened, sent in full on sign-in and kept in memory, growing
-- for ever. What the portals, boards and counts work with is far smaller:
-- what is still open, and what closed lately.
--
-- active_until says how long an encounter stays in that working set:
--   - open (not discharged, not cancelled, not a no-show): 9999-12-31,
--     always in it - an admission from last year still on the ward, a
--     booking for next month;
--   - closed: the latest of its times (arrival or booking, admission,
--     discharge, cancellation), so it stays for the app's window after
--     it closes.
-- The app streams active_until >= now - its window. An older encounter is
-- fetched when it is opened, with its patient's others.
--
-- A plain column kept by a trigger, not a generated one: realtime reads the
-- write-ahead log, which on Postgres 17 carries no generated columns, so a
-- filter on one could not be evaluated for a change.

alter table public.encounters
  add column if not exists active_until timestamptz;

comment on column public.encounters.active_until is
  'How long the encounter stays in the app''s working set: 9999-12-31 while open, else the latest of its times. Kept by encounters_keep_active_until.';

create or replace function public.encounter_active_until(
  p_timestamp      timestamptz,
  p_admitted_at    timestamptz,
  p_discharged_at  timestamptz,
  p_cancelled_at   timestamptz,
  p_is_no_show     boolean
)
returns timestamptz
language sql
immutable
set search_path = public
as $$
  select case
    when p_discharged_at is null and p_cancelled_at is null and not coalesce(p_is_no_show, false)
      then '9999-12-31 00:00:00+00'::timestamptz
    else greatest(p_timestamp, p_admitted_at, p_discharged_at, p_cancelled_at)
  end
$$;

comment on function public.encounter_active_until(timestamptz, timestamptz, timestamptz, timestamptz, boolean) is
  'The active_until of an encounter with these times: far in the future while open, else the latest of them.';

create or replace function public.keep_encounter_active_until()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.active_until := public.encounter_active_until(
    new."timestamp", new.admission_date_time, new.discharge_date_time,
    new.cancelled_at, new.is_no_show);
  return new;
end;
$$;

revoke execute on function public.keep_encounter_active_until() from public, anon;

drop trigger if exists encounters_keep_active_until on public.encounters;
create trigger encounters_keep_active_until
  before insert or update on public.encounters
  for each row execute function public.keep_encounter_active_until();

-- Existing rows, without firing the encounter guards and audit triggers:
-- nothing about them changes but the new column.
alter table public.encounters disable trigger user;
update public.encounters
   set active_until = public.encounter_active_until(
         "timestamp", admission_date_time, discharge_date_time, cancelled_at, is_no_show);
alter table public.encounters enable trigger user;

create index if not exists encounters_active_until_idx
  on public.encounters (active_until);
