-- Each injury is a row; encounters.anatomical_injuries is kept from the
-- rows; a removal is recorded, with a reason where one is owed
-- (20261231600000).
begin;
select plan(20);

select tests.create_role('test_chart_reader', array['view_patient_chart']);
create temp table f as
  select tests.create_user('doctor') as doctor,
         tests.create_user('nurse') as nurse,
         tests.create_user('test_chart_reader') as reader,
         tests.create_encounter(tests.create_patient()) as enc,
         tests.create_encounter(tests.create_patient()) as signed_enc,
         tests.create_encounter(tests.create_patient()) as closed_enc,
         gen_random_uuid() as a, gen_random_uuid() as b, gen_random_uuid() as c;
grant select on f to authenticated;

-- 1. The lists already on file are their rows.
select is(
  (select count(*)::int from public.encounters e
    where e.anatomical_injuries is not null
      and jsonb_typeof(e.anatomical_injuries) = 'array'
      and jsonb_array_length(e.anatomical_injuries)
          <> (select count(*) from public.injuries i
               where i.encounter_id = e.id and i.removed_at is null)),
  0, 'every list on file matches its rows');

-- 2. The doctor records two injuries.
select tests.act_as((select doctor from f));
select lives_ok(
  $$ select public.set_encounter_injuries((select enc from f), jsonb_build_array(
       jsonb_build_object('id', (select a from f), 'bodyRegion', 'Left thigh',
                          'regionCode', 'anterior.thigh.left', 'finding', 'GSW entry'),
       jsonb_build_object('id', (select b from f), 'bodyRegion', 'Chest',
                          'finding', 'Shrapnel', 'isPosterior', true))) $$,
  'two injuries are recorded');
select is((select count(*)::int from public.injuries where encounter_id = (select enc from f)),
          2, 'as two rows');
select is((select source from public.injuries where id = (select a from f)),
          'er', 'recorded in the ER');
select is((select anatomical_injuries -> 0 ->> 'id' from public.encounters where id = (select enc from f)),
          (select a::text from f), 'the cache carries each injury''s id, in order');
select is((select (anatomical_injuries -> 1 ->> 'isPosterior')::boolean from public.encounters where id = (select enc from f)),
          true, 'and what it says');

-- 3. Sent again, nothing changes; a changed finding is an update.
select public.set_encounter_injuries((select enc from f), jsonb_build_array(
  jsonb_build_object('id', (select a from f), 'bodyRegion', 'Left thigh',
                     'regionCode', 'anterior.thigh.left', 'finding', 'GSW entry'),
  jsonb_build_object('id', (select b from f), 'bodyRegion', 'Chest',
                     'finding', 'Shrapnel, two pieces', 'isPosterior', true)));
select is((select count(*)::int from public.injuries where encounter_id = (select enc from f)),
          2, 'a resend adds nothing');
select ok((select updated_at is null from public.injuries where id = (select a from f)),
          'an unchanged injury is not touched');
select is((select finding from public.injuries where id = (select b from f)),
          'Shrapnel, two pieces', 'a changed finding is updated');

-- 4. The doctor takes their own injury off without a reason.
select lives_ok(
  $$ select public.set_encounter_injuries((select enc from f), jsonb_build_array(
       jsonb_build_object('id', (select a from f), 'bodyRegion', 'Left thigh',
                          'finding', 'GSW entry'))) $$,
  'one''s own injury comes off without a reason');
select ok((select removed_at is not null and removed_reason is null
             from public.injuries where id = (select b from f)),
          'it stays, marked removed');
select is(jsonb_array_length((select anatomical_injuries from public.encounters where id = (select enc from f))),
          1, 'and leaves the cache');
select tests.as_owner();

-- 5. The nurse taking the doctor's injury off is asked why.
select tests.act_as((select nurse from f));
select throws_ok(
  $$ select public.set_encounter_injuries((select enc from f), '[]'::jsonb) $$,
  'TR001', null, 'someone else''s injury needs a reason');
select lives_ok(
  $$ select public.set_encounter_injuries((select enc from f), '[]'::jsonb, 'Recorded on the wrong patient') $$,
  'with a reason it comes off');
select tests.as_owner();

-- 6. Once the assessment is signed, even one's own needs a reason.
select tests.act_as((select doctor from f));
select public.set_encounter_injuries((select signed_enc from f), jsonb_build_array(
  jsonb_build_object('id', (select c from f), 'bodyRegion', 'Head', 'finding', 'Laceration')));
select tests.as_owner();
alter table public.clinical_entries disable trigger user;
insert into public.clinical_entries (encounter_id, patient_id, type, author_id, author_name, author_role, payload,
                                     status, signed_at, signed_by_id)
select signed_enc, (select patient_id from public.encounters where id = signed_enc),
       'initialAssessment', doctor::text, 'Test', 'doctor', '{}'::jsonb, 'signed', now(), doctor from f;
alter table public.clinical_entries enable trigger user;
select tests.act_as((select doctor from f));
select throws_ok(
  $$ select public.set_encounter_injuries((select signed_enc from f), '[]'::jsonb) $$,
  'TR001', null, 'after signing, a removal needs a reason');
select tests.as_owner();

-- 7. A direct write to the column is ignored.
update public.encounters set anatomical_injuries = '[]'::jsonb where id = (select signed_enc from f);
select is(jsonb_array_length((select anatomical_injuries from public.encounters where id = (select signed_enc from f))),
          1, 'the cache follows the rows, not a write to it');

-- 8. An encounter inserted with injuries has them as rows.
create temp table g as
  select tests.create_patient() as patient;
insert into public.encounters (patient_id, type, "timestamp", modules, anatomical_injuries)
select patient, 'er', now(), '{}',
       '[{"bodyRegion": "Right arm", "finding": "Burn"}]'::jsonb from g;
select is((select count(*)::int from public.injuries i
             join public.encounters e on e.id = i.encounter_id
            where e.patient_id = (select patient from g)),
          1, 'an encounter inserted with injuries has them as rows');

-- 9. No direct writes, no reader writes, no closed visit.
select tests.act_as((select doctor from f));
select throws_ok(
  $$ insert into public.injuries (patient_id, encounter_id, source)
     select patient_id, id, 'er' from public.encounters where id = (select enc from f) $$,
  '42501', null, 'no direct insert');
select tests.as_owner();

select tests.act_as((select reader from f));
select throws_ok(
  $$ select public.set_encounter_injuries((select enc from f), '[]'::jsonb) $$,
  '42501', null, 'reading the chart is not enough to record');
select tests.as_owner();

select set_config('request.jwt.claims', json_build_object('sub', (select doctor from f))::text, true);
select tests.discharge((select closed_enc from f), 'dischargeHome');
select tests.act_as((select doctor from f));
select throws_ok(
  $$ select public.set_encounter_injuries((select closed_enc from f), '[]'::jsonb) $$,
  '23514', null, 'a closed visit''s injuries do not change');
select tests.as_owner();

select * from finish();
rollback;
