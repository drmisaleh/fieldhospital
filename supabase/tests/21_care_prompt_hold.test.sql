-- A care prompt holds only the dispositions it names, never a death or a
-- patient leaving against advice; a rule takes only the filters its event
-- reads (20261230500000).
begin;
select plan(8);

create temp table f as
  select tests.create_user('doctor') as doctor,
         tests.create_encounter(tests.create_patient()) as home,
         tests.create_encounter(tests.create_patient()) as died,
         tests.create_encounter(tests.create_patient()) as lama,
         tests.create_encounter(tests.create_patient()) as referred;

-- Due on every ER arrival, required before discharge, with the default
-- dispositions (home, OPD follow-up, referral).
insert into public.checkpoint_forms (code, name, triggers, required_for_discharge)
values ('tests_er_arrival', 'ER arrival audit',
        '[{"event": "arrival", "service_types": ["er"]}]', true);

select set_config('request.jwt.claims', json_build_object('sub', (select doctor from f))::text, true);

select throws_ok(
  $$ select tests.discharge((select home from f), 'dischargeHome') $$,
  '22023', 'Sign the required care prompts first: ER arrival audit.',
  'an unsigned required prompt holds a discharge home');
select lives_ok(
  $$ select tests.discharge((select died from f), 'deceased') $$,
  'a death is never held');
select lives_ok(
  $$ select tests.discharge((select lama from f), 'leftAgainstMedicalAdvice') $$,
  'leaving against advice is never held');

-- Narrowed to admission only, it no longer holds a referral.
update public.checkpoint_forms
   set holds_dispositions = '{inpatientAdmission}'
 where code = 'tests_er_arrival';
select lives_ok(
  $$ select tests.discharge((select referred from f), 'referToHospital') $$,
  'a referral the prompt does not name is not held');

select throws_ok(
  $$ update public.checkpoint_forms set holds_dispositions = '{deceased}'
      where code = 'tests_er_arrival' $$,
  '23514', null, 'a death cannot be listed as held');
select throws_ok(
  $$ update public.checkpoint_forms set holds_dispositions = '{}'
      where code = 'tests_er_arrival' $$,
  '23514', null, 'a prompt that holds discharge names at least one disposition');

select throws_ok(
  $$ insert into public.checkpoint_forms (code, name, triggers)
     values ('tests_arrival_ortho', 'Ortho arrival',
             '[{"event": "arrival", "specialties": ["orthopaedics"]}]') $$,
  '22023', null, 'an arrival rule cannot be narrowed by specialty');
select lives_ok(
  $$ insert into public.checkpoint_forms (code, name, triggers)
     values ('tests_op_ortho', 'Ortho operation',
             '[{"event": "operation_signed", "specialties": ["orthopaedics"], "keywords": ["nail"]}]') $$,
  'an operation rule may be');

select * from finish();
rollback;
