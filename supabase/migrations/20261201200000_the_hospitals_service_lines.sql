-- Migration: 20261201200000_the_hospitals_service_lines.sql
-- Description: The hospital's five service lines, the three modules it adds
-- of its own, and which line carries which.
--
-- Data, not schema: the configuration an administrator would otherwise enter
-- by hand in Settings, written once here so a rebuilt database has it too.
-- Every insert does nothing if the row is already there, so an edit made in
-- Settings since is never overwritten by re-running this.
--
--   Paediatrics        any patient, suggested 0-12   Paediatrics
--   Obs & Gyne         female                        Gynaecology (Maternity
--                                                    attaches itself whenever
--                                                    a pregnancy is on file)
--   Orthopaedics       any patient                   Orthopaedics, Physiotherapy
--   General Surgery    any patient                   Trauma (Wound care is
--                                                    added chart by chart)
--   General Medicine   any patient                   Chronic disease
--
-- Gynaecology, Wound care and Chronic disease are composed modules
-- (20261125200000): their pages list the checkpoint forms, note types and
-- order sets tagged with them, and say so until something is.
--
-- DATABASE IMPACT
--   data   clinical_modules: 3 composed rows; service_lines: 5 rows
--   schema / RLS  no change

-- ---------------------------------------------------------------------------
-- 1. The modules the hospital adds
-- ---------------------------------------------------------------------------
insert into public.clinical_modules
  (key, name, description, icon, color, services, genders, sort_order, history)
select v.key, v.name, v.description, v.icon, v.color, v.services, v.genders,
       v.sort_order,
       jsonb_build_array(jsonb_build_object(
         'eventId', 'seed_20261201200000_' || v.key,
         'timestamp', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
         'userId', 'system', 'userName', 'System', 'action', 'create',
         'reason', 'Seeded with the hospital''s service lines'))
  from (values
    ('gynaecology', 'Gynaecology',
     'Gynaecological history, examination and follow-up',
     'venus', '#DB2777', array['er', 'opd', 'admission'],
     array['female']::public.gender[], 15),
    ('wound_care', 'Wound care',
     'Dressings, drains and debridement',
     'bandage', '#0D9488', array['opd', 'admission'], '{}'::public.gender[], 45),
    ('chronic_disease', 'Chronic disease',
     'Diabetes, hypertension and other long-term follow-up',
     'heart_pulse', '#10B981', array['opd', 'admission'], '{}'::public.gender[], 95)
  ) as v(key, name, description, icon, color, services, genders, sort_order)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 2. The service lines and the modules each brings
-- ---------------------------------------------------------------------------
-- The code is unique case-blind (service_lines_code_key), so a line already
-- entered under the same code is left as it is.
insert into public.service_lines
  (name, code, eligible_genders, min_age, max_age, color, sort_order,
   capabilities, history)
select v.name, v.code, v.genders, v.min_age, v.max_age, v.color, v.sort_order,
       v.capabilities,
       jsonb_build_array(jsonb_build_object(
         'eventId', 'seed_20261201200000_' || lower(v.code),
         'timestamp', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
         'userId', 'system', 'userName', 'System', 'action', 'create',
         'reason', 'Seeded with the hospital''s service lines'))
  from (values
    ('Paediatrics', 'PAED', '{}'::public.gender[], 0, 12, '#F59E0B', 10,
     array['pediatrics']),
    ('Obs & Gyne', 'OBGYN', array['female']::public.gender[], null::int,
     null::int, '#DB2777', 20, array['gynaecology']),
    ('Orthopaedics', 'ORTHO', '{}'::public.gender[], null, null, '#2563EB', 30,
     array['orthopaedics', 'physiotherapy']),
    ('General Surgery', 'GSURG', '{}'::public.gender[], null, null, '#EF4444', 40,
     array['trauma']),
    ('General Medicine', 'GMED', '{}'::public.gender[], null, null, '#10B981', 50,
     array['chronic_disease'])
  ) as v(name, code, genders, min_age, max_age, color, sort_order, capabilities)
 where not exists (
   select 1 from public.service_lines s
    where lower(trim(s.code)) = lower(trim(v.code))
 );

-- ---------------------------------------------------------------------------
-- 3. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if (select count(*) from public.service_lines
       where lower(trim(code)) in ('paed', 'obgyn', 'ortho', 'gsurg', 'gmed')) <> 5 then
    raise exception 'Expected the five service lines.';
  end if;
  if (select count(*) from public.clinical_modules
       where key in ('gynaecology', 'wound_care', 'chronic_disease')) <> 3 then
    raise exception 'Expected the three composed modules.';
  end if;
end $$;
