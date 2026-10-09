-- A patient's history is recorded and reviewed through its functions, by
-- whoever takes a history, and is merged with the patient (20261229100000).
begin;
select plan(19);

create temp table who as select
  tests.create_user('nurse') as nurse,
  tests.create_user('labTech') as labtech,
  tests.create_user('admin') as admin,
  tests.create_patient() as pt,
  tests.create_patient() as other;
grant select on who to authenticated;

create temp table f (k text primary key, id uuid);
grant select, insert on f to authenticated;
insert into f select 'enc', tests.create_encounter((select pt from who));
insert into f select 'other_enc', tests.create_encounter((select other from who));

-- Nobody writes the tables directly.
select tests.act_as((select nurse from who));
select throws_ok(
  $$ insert into public.patient_history_entries (patient_id, section, summary)
     select pt, 'pastSurgical', 'Appendicectomy' from who $$,
  '42501', null, 'the table is not written directly');
select tests.as_owner();

-- Without the permission, no entry.
select tests.act_as((select labtech from who));
select throws_ok(
  $$ select public.save_patient_history_entry(null, (select pt from who), 'pastSurgical', 'Appendicectomy') $$,
  '42501', null, 'recording history needs update_patient_history');
select tests.as_owner();

select tests.act_as((select nurse from who));
insert into f select 'surg', public.save_patient_history_entry(
  null, (select pt from who), 'pastSurgical', 'Appendicectomy',
  '{"place": "District hospital"}'::jsonb, date '2015-01-01', 'year', null, 'patient', 'active',
  null, null, (select id from f where k = 'enc'));
select ok((select id from f where k = 'surg') is not null, 'a nurse records a reported operation');
select is((select count(*)::int from public.patient_history_entries where patient_id = (select pt from who)),
  1, 'and reads it back with the chart');
select throws_ok(
  $$ select public.save_patient_history_entry(null, (select pt from who), 'pastSurgical', 'Hernia repair',
       '{}'::jsonb, null, null, null, 'patient', 'active', null, null, (select id from f where k = 'other_enc')) $$,
  '22023', null, 'an entry is not tied to another patient''s visit');
select throws_ok(
  $$ select public.save_patient_history_entry(null, (select pt from who), 'pastSurgical', 'Hernia repair',
       '{}'::jsonb, null, 'year') $$,
  '23514', null, 'a precision needs a date');

select lives_ok(
  $$ select public.save_patient_history_entry((select id from f where k = 'surg'), (select pt from who),
       'pastSurgical', 'Open appendicectomy', '{"place": "District hospital"}'::jsonb, date '2015-01-01', 'year') $$,
  'the entry is changed');
select is((select jsonb_array_length(history) from public.patient_history_entries where id = (select id from f where k = 'surg')),
  2, 'keeping what it was');
select throws_ok(
  $$ select public.save_patient_history_entry((select id from f where k = 'surg'), (select pt from who),
       'family', 'Open appendicectomy') $$,
  '22023', null, 'an entry stays in its section');

-- Nothing to report is refused while there is something.
select throws_ok(
  $$ select public.review_patient_history((select pt from who), array['pastSurgical'], null, array['pastSurgical']) $$,
  '22023', null, 'no "nothing to report" over a recorded operation');
select throws_ok(
  $$ select public.strike_patient_history_entry((select id from f where k = 'surg'), ' ') $$,
  '22023', null, 'striking out needs a reason');
select lives_ok(
  $$ select public.strike_patient_history_entry((select id from f where k = 'surg'), 'Wrong patient') $$,
  'the entry is struck out');
select lives_ok(
  $$ select public.review_patient_history((select pt from who), array['pastSurgical', 'transfusions', 'allergies'],
       (select id from f where k = 'enc'), array['pastSurgical', 'transfusions']) $$,
  'then reviewed: no operations, never transfused, allergies checked');
select is((select count(*)::int from public.patient_history_reviews
            where patient_id = (select pt from who) and nothing_to_report),
  2, 'two sections say nothing to report');
select tests.as_owner();
select ok((select allergy_reviewed_at is not null from public.patients where id = (select pt from who)),
  'the allergy review is stamped on the patient');

-- A reported condition is on the problem list.
select tests.act_as((select nurse from who));
insert into f select 'dx', public.add_reported_condition((select pt from who), 'Type 2 diabetes', 'E11',
  'Type 2 diabetes mellitus', null, false, 'referral');
select is((select scope::text || '/' || reported_source from public.diagnoses where id = (select id from f where k = 'dx')),
  'chronicProblem/referral', 'a reported condition goes on the problem list, marked reported');
select throws_ok(
  $$ select public.review_patient_history((select pt from who), array['pastMedical'], null, array['pastMedical']) $$,
  '22023', null, 'no "nothing to report" over the problem list');
select tests.as_owner();

-- Only whoever configures the facility sets the intervals.
select tests.act_as((select nurse from who));
select throws_ok($$ select public.set_history_review_days('{"medications": 30}') $$,
  '42501', null, 'a nurse does not set the review intervals');
select tests.as_owner();
select tests.act_as((select admin from who));
select lives_ok($$ select public.set_history_review_days('{"medications": 30}') $$,
  'the admin does');
select tests.as_owner();

select * from finish();
rollback;
