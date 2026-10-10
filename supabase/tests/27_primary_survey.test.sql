-- A primary survey is written once, through record_primary_survey, and a
-- wrong one is marked entered in error with a reason (20261231500000).
begin;
select plan(17);

select tests.create_role('test_chart_reader', array['view_patient_chart']);
create temp table f as
  select tests.create_user('doctor') as doctor,
         tests.create_user('test_chart_reader') as reader,
         tests.create_encounter(tests.create_patient()) as enc,
         tests.create_encounter(tests.create_patient()) as closed_enc,
         gen_random_uuid() as tq_id,
         gen_random_uuid() as calm_id;
grant select on f to authenticated;

select tests.act_as((select doctor from f));

-- 1. A tourniquet without its time is refused.
select throws_ok(
  $$ select public.record_primary_survey(jsonb_build_object(
       'encounter_id', (select enc from f),
       'catastrophic_haemorrhage', 'tourniquet')) $$,
  '23514', null, 'a tourniquet needs the time it went on');

-- 2. With its time, it is recorded, and the server calls it critical.
select lives_ok(
  $$ select public.record_primary_survey(jsonb_build_object(
       'id', (select tq_id from f),
       'encounter_id', (select enc from f),
       'catastrophic_haemorrhage', 'tourniquet',
       'tourniquet_at', now() - interval '20 minutes',
       'airway', 'patent',
       'breathing', jsonb_build_array('normal'),
       'is_critical', false)) $$,
  'a tourniquet with its time is recorded');
select is((select is_critical from public.primary_surveys where id = (select tq_id from f)),
          true, 'a tourniquet makes the survey critical, whatever the client sent');
select is((select patient_id from public.primary_surveys where id = (select tq_id from f)),
          (select patient_id from public.encounters where id = (select enc from f)),
          'the patient is the visit''s');

-- 3. A calm survey is not critical; sending it twice is one survey.
select lives_ok(
  $$ select public.record_primary_survey(jsonb_build_object(
       'id', (select calm_id from f),
       'encounter_id', (select enc from f),
       'catastrophic_haemorrhage', 'none', 'airway', 'patent', 'circulation', 'normal',
       'gcs_eye', 4, 'gcs_verbal', 5, 'gcs_motor', 6,
       'pupils', '{"left": {"mm": 3, "reactive": true}, "right": {"mm": 3, "reactive": true}}'::jsonb)) $$,
  'a calm survey is recorded');
select is(public.record_primary_survey(jsonb_build_object(
            'id', (select calm_id from f), 'encounter_id', (select enc from f))),
          (select calm_id from f), 'a resend returns the same survey');
select is((select count(*)::int from public.primary_surveys where encounter_id = (select enc from f)),
          2, 'and does not record it twice');
select is((select is_critical from public.primary_surveys where id = (select calm_id from f)),
          false, 'a calm survey is not critical');

-- 4. Intubated with a motor score of 4 is critical; so are unequal pupils.
create temp table g as
  select public.record_primary_survey(jsonb_build_object('encounter_id', (select enc from f),
           'gcs_eye', 1, 'gcs_verbal_untestable', true, 'gcs_motor', 4)) as intubated,
         public.record_primary_survey(jsonb_build_object('encounter_id', (select enc from f),
           'pupils', '{"left": {"mm": 6, "reactive": true}, "right": {"mm": 3, "reactive": true}}'::jsonb)) as pupils;
select is((select is_critical from public.primary_surveys where id = (select intubated from g)),
          true, 'intubated with motor 4 is critical');
select is((select is_critical from public.primary_surveys where id = (select pupils from g)),
          true, 'pupils more than 1 mm apart are critical');

-- 5. No writes past the functions.
select throws_ok(
  $$ insert into public.primary_surveys (patient_id, encounter_id)
     select patient_id, id from public.encounters where id = (select enc from f) $$,
  '42501', null, 'no direct insert');

-- 6. Entered in error: a reason, and once.
select throws_ok(
  $$ select public.primary_survey_entered_in_error((select tq_id from f), '  ') $$,
  '22023', null, 'entered in error needs a reason');
select lives_ok(
  $$ select public.primary_survey_entered_in_error((select tq_id from f), 'Wrong patient') $$,
  'entered in error with a reason');
select throws_ok(
  $$ select public.primary_survey_entered_in_error((select tq_id from f), 'Again') $$,
  '23514', null, 'and only once');
select tests.as_owner();

-- 7. A recorded survey does not change, even for the owner.
select throws_ok(
  $$ update public.primary_surveys set airway = 'obstructed' where id = (select calm_id from f) $$,
  '23514', null, 'a survey is not edited');

-- 8. A closed visit takes none; a reader cannot record.
select set_config('request.jwt.claims', json_build_object('sub', (select doctor from f))::text, true);
select tests.discharge((select closed_enc from f), 'dischargeHome');
select tests.act_as((select doctor from f));
select throws_ok(
  $$ select public.record_primary_survey(jsonb_build_object('encounter_id', (select closed_enc from f))) $$,
  '23514', null, 'a closed visit takes no new survey');
select tests.as_owner();

select tests.act_as((select reader from f));
select throws_ok(
  $$ select public.record_primary_survey(jsonb_build_object('encounter_id', (select enc from f))) $$,
  '42501', null, 'reading the chart is not enough to record');
select tests.as_owner();

select * from finish();
rollback;
