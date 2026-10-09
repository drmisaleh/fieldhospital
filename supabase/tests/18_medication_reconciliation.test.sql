-- Home medicines are reconciled at admission and discharge, each decided,
-- and one stopped is marked stopped in the history (20261229200000).
begin;
select plan(10);

create temp table who as select
  tests.create_user('nurse') as nurse,
  tests.create_user('labTech') as labtech,
  tests.create_patient() as pt;
grant select on who to authenticated;

create temp table f (k text primary key, id uuid);
grant select, insert on f to authenticated;
insert into f select 'adm', tests.create_encounter((select pt from who), 'admission');

select tests.act_as((select nurse from who));
insert into f select 'aml', public.save_patient_history_entry(null, (select pt from who), 'medications', 'Amlodipine');
insert into f select 'asp', public.save_patient_history_entry(null, (select pt from who), 'medications', 'Aspirin');
select tests.as_owner();

select tests.act_as((select labtech from who));
select throws_ok(
  $$ select public.record_medication_reconciliation((select id from f where k = 'adm'), 'admission', '[]') $$,
  '42501', null, 'reconciling needs update_patient_history');
select tests.as_owner();

select tests.act_as((select nurse from who));
select throws_ok(
  $$ select public.record_medication_reconciliation((select id from f where k = 'adm'), 'admission',
       jsonb_build_array(jsonb_build_object('entryId', (select id from f where k = 'aml'), 'decision', 'hold'))) $$,
  '22023', null, 'every home medicine is decided');
select throws_ok(
  $$ select public.record_medication_reconciliation((select id from f where k = 'adm'), 'admission',
       jsonb_build_array(
         jsonb_build_object('entryId', (select id from f where k = 'aml'), 'decision', 'resume'),
         jsonb_build_object('entryId', (select id from f where k = 'asp'), 'decision', 'stop'))) $$,
  '22023', null, 'resume is a discharge decision');
select throws_ok(
  $$ select public.record_medication_reconciliation((select id from f where k = 'adm'), 'admission',
       jsonb_build_array(
         jsonb_build_object('entryId', (select id from f where k = 'aml'), 'decision', 'hold'),
         jsonb_build_object('entryId', (select id from f where k = 'aml'), 'decision', 'hold'),
         jsonb_build_object('entryId', (select id from f where k = 'asp'), 'decision', 'stop'))) $$,
  '22023', null, 'a medicine is decided once');
select lives_ok(
  $$ select public.record_medication_reconciliation((select id from f where k = 'adm'), 'admission',
       jsonb_build_array(
         jsonb_build_object('entryId', (select id from f where k = 'aml'), 'decision', 'hold'),
         jsonb_build_object('entryId', (select id from f where k = 'asp'), 'decision', 'stop', 'note', 'GI bleed'))) $$,
  'held one, stopped the other');
select is((select status || ' / ' || status_reason from public.patient_history_entries where id = (select id from f where k = 'asp')),
  'inactive / Stopped at admission: GI bleed', 'the stopped one is stopped in the history, with why');
select is((select status from public.patient_history_entries where id = (select id from f where k = 'aml')),
  'active', 'the held one is still a home medicine');
select is((select count(*)::int from public.patient_history_reviews
            where encounter_id = (select id from f where k = 'adm') and section = 'medications'),
  1, 'reconciling reviews the medications section in the visit');
select is((select jsonb_array_length(decisions) from public.medication_reconciliations
            where encounter_id = (select id from f where k = 'adm') and kind = 'admission'),
  2, 'both decisions are kept');
select tests.as_owner();

-- A closed visit is not reconciled.
select set_config('request.jwt.claims', json_build_object('sub', (select nurse from who))::text, true);
select tests.discharge((select id from f where k = 'adm'), 'dischargeHome');
select tests.act_as((select nurse from who));
select throws_ok(
  $$ select public.record_medication_reconciliation((select id from f where k = 'adm'), 'discharge',
       jsonb_build_array(jsonb_build_object('entryId', (select id from f where k = 'aml'), 'decision', 'resume'))) $$,
  '23514', null, 'a closed visit is not reconciled');
select tests.as_owner();

select * from finish();
rollback;
