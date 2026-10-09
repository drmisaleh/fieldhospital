-- Every critical alert is answered with what will be done, and asked again
-- until it is (20261225400000).
begin;
select plan(7);

create temp table f as select tests.create_user('doctor') as doctor, tests.create_patient() as patient;
alter table f add column enc uuid;
update f set enc = tests.create_encounter(patient);
update public.encounters set attending_id = (select doctor from f) where id = (select enc from f);
grant select on f to authenticated;

insert into public.vitals (patient_id, encounter_id, "timestamp", spo2, is_critical, critical_summary)
select patient, enc, now(), 78, true, 'SpO2 78%' from f;

select ok(exists (select 1 from public.notifications
                   where category = 'critical_vital' and encounter_id = (select enc from f)
                     and recipient_id = (select doctor from f)),
  'the visit''s attending is told of a critical observation');

select tests.act_as((select doctor from f));
select throws_ok(
  $$ update public.notifications set acknowledged_at = now()
      where recipient_id = (select doctor from f) and category = 'critical_vital' $$,
  '42501', null, 'a bare tap does not acknowledge it');
select throws_ok(
  $$ select public.acknowledge_critical_result(
       (select id from public.notifications where recipient_id = (select doctor from f)
         and category = 'critical_vital' limit 1), ' ') $$,
  '22023', null, 'nor an empty answer');
select tests.as_owner();

update public.notifications set created_at = now() - interval '40 minutes'
 where category = 'critical_vital' and encounter_id = (select enc from f);
select ok(public.sweep_critical_alerts() > 0, 'unanswered after 30 minutes, it is raised again');
select is(public.sweep_critical_alerts(), 0, 'once per half hour');

select tests.act_as((select doctor from f));
select lives_ok(
  $$ select public.acknowledge_critical_result(
       (select id from public.notifications where recipient_id = (select doctor from f)
         and category = 'critical_vital' order by created_at limit 1),
       'Oxygen up, reviewed at the bedside') $$,
  'answered with what will be done');
select tests.as_owner();
select is(public.sweep_critical_alerts(interval '1 minute'), 0, 'answered, it is not raised again');

select * from finish();
rollback;
