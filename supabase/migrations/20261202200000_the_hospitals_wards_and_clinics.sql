-- Migration: 20261202200000_the_hospitals_wards_and_clinics.sql
-- Description: A ward and an outpatient clinic for each of the hospital's
-- five service lines (20261201200000), so routing, the census and the
-- sidebar's per-line sections have units to work with.
--
--   Ward                       Beds  Line              Overflows into
--   Paediatric Ward  (PEDW)     20   Paediatrics       -
--   Maternity & Gynae (MATW)    20   Obs & Gyne        -   (women only)
--   Orthopaedic Ward (ORTW)     30   Orthopaedics      Surgical Ward
--   Surgical Ward    (SURW)     30   General Surgery   Orthopaedic Ward
--   Medical Ward     (MEDW)     20   General Medicine  Surgical Ward
--
--   Clinic                       Line              Days            Hours
--   Paediatric Clinic  (PEDC)    Paediatrics       Sun - Thu       08:00-14:00
--   ANC & Gynae Clinic (ANCC)    Obs & Gyne        Sun - Thu       08:00-14:00
--   Orthopaedic Clinic (ORTC)    Orthopaedics      Sun - Thu       08:00-14:00
--   Surgical Clinic    (SURC)    General Surgery   Sun - Thu       08:00-14:00
--   Medical Clinic     (MEDC)    General Medicine  Sun - Thu       08:00-14:00
--
-- The ER rooms (Red, Yellow) stay on no line: they are triage rooms that
-- take every team's patients.
--
-- Data, not schema. Each unit is added only when no unit of its kind has
-- its code, and an overflow list only when the ward has none, so a change
-- made in Settings since is never overwritten. History entries go to
-- audit_events (divert_history_to_audit); a ward gets its stock location
-- (stock_location_for_ward) and a clinic its default quick orders
-- (seed_clinic_quick_orders) through their existing triggers.
--
-- DATABASE IMPACT
--   data   wards: 5 rows; outpatient_clinics: 5 rows
--   schema / RLS  no change

-- ---------------------------------------------------------------------------
-- 1. Wards
-- ---------------------------------------------------------------------------
insert into public.wards
  (name, code, capacity, service_line_id, gender_restriction, history)
select v.name, v.code, v.capacity, sl.id, v.gender,
       jsonb_build_array(jsonb_build_object(
         'eventId', 'seed_20261202200000_' || lower(v.code),
         'timestamp', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
         'userId', 'system', 'userName', 'System', 'action', 'create',
         'reason', 'Seeded with the hospital''s service lines'))
  from (values
    ('Paediatric Ward',        'PEDW', 20, 'PAED',  null::public.gender),
    ('Maternity & Gynae Ward', 'MATW', 20, 'OBGYN', 'female'::public.gender),
    ('Orthopaedic Ward',       'ORTW', 30, 'ORTHO', null),
    ('Surgical Ward',          'SURW', 30, 'GSURG', null),
    ('Medical Ward',           'MEDW', 20, 'GMED',  null)
  ) as v(name, code, capacity, line_code, gender)
  join public.service_lines sl on lower(trim(sl.code)) = lower(v.line_code)
 where not exists (
   select 1 from public.wards w where lower(trim(w.code)) = lower(v.code)
 );

-- Where a full ward's patients go next. Set only where nobody has set one.
update public.wards w
   set overflow_ward_ids = array(
         select o.id from public.wards o
          where lower(trim(o.code)) = any (v.overflow_codes))
  from (values
    ('ortw', array['surw']),
    ('surw', array['ortw']),
    ('medw', array['surw'])
  ) as v(code, overflow_codes)
 where lower(trim(w.code)) = v.code
   and w.overflow_ward_ids = '{}';

-- ---------------------------------------------------------------------------
-- 2. Outpatient clinics, Sunday to Thursday (DateTime.weekday: 7 is Sunday)
-- ---------------------------------------------------------------------------
insert into public.outpatient_clinics
  (name, code, available_days, start_time, end_time, service_line_id, history)
select v.name, v.code, array[7, 1, 2, 3, 4], '08:00', '14:00', sl.id,
       jsonb_build_array(jsonb_build_object(
         'eventId', 'seed_20261202200000_' || lower(v.code),
         'timestamp', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
         'userId', 'system', 'userName', 'System', 'action', 'create',
         'reason', 'Seeded with the hospital''s service lines'))
  from (values
    ('Paediatric Clinic',  'PEDC', 'PAED'),
    ('ANC & Gynae Clinic', 'ANCC', 'OBGYN'),
    ('Orthopaedic Clinic', 'ORTC', 'ORTHO'),
    ('Surgical Clinic',    'SURC', 'GSURG'),
    ('Medical Clinic',     'MEDC', 'GMED')
  ) as v(name, code, line_code)
  join public.service_lines sl on lower(trim(sl.code)) = lower(v.line_code)
 where not exists (
   select 1 from public.outpatient_clinics c
    where lower(trim(c.code)) = lower(v.code)
 );

-- ---------------------------------------------------------------------------
-- 3. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if (select count(*) from public.wards
       where lower(trim(code)) in ('pedw', 'matw', 'ortw', 'surw', 'medw')
         and service_line_id is not null) <> 5 then
    raise exception 'Expected the five wards, each on its line.';
  end if;
  if (select count(*) from public.outpatient_clinics
       where lower(trim(code)) in ('pedc', 'ancc', 'ortc', 'surc', 'medc')
         and service_line_id is not null) <> 5 then
    raise exception 'Expected the five clinics, each on its line.';
  end if;
end $$;
