-- A discharged visit takes no new notes or orders (20261222200000).
begin;
select plan(3);

create temp table f as select tests.create_user('doctor') as doctor, tests.create_encounter(tests.create_patient()) as enc;
grant select on f to authenticated;
create temp table p as select tests.create_plan((select enc from f)) as id;
grant select on p to authenticated;
select set_config('request.jwt.claims', json_build_object('sub', (select doctor from f))::text, true);
select tests.discharge((select enc from f), 'dischargeHome');

select tests.act_as((select doctor from f));
select throws_ok(
  $$ insert into public.clinical_entries (encounter_id, patient_id, type, author_id, author_name, author_role, payload)
     select enc, (select patient_id from public.encounters where id = enc), 'genericNote',
            doctor::text, 'Test', 'doctor', '{}'::jsonb from f $$,
  '23514', null, 'no new note on a closed visit');
select throws_ok(
  $$ insert into public.medication_orders
       (patient_id, encounter_id, plan_id, medication_id, medication_name, dose, unit, route,
        schedule, course, start_at, status)
     select (select patient_id from public.encounters where id = enc), enc, (select id from p),
            'Paracetamol', 'Paracetamol', '1', 'g', 'PO', '{"kind": "prn"}', '{}', now(), 'active' from f $$,
  '23514', null, 'no new prescription');
select tests.as_owner();

select tests.act_as((select doctor from f));
select public.revert_encounter_discharge((select enc from f), 'Discharged in error');
select lives_ok(
  $$ insert into public.clinical_entries (encounter_id, patient_id, type, author_id, author_name, author_role, payload)
     select enc, (select patient_id from public.encounters where id = enc), 'genericNote',
            doctor::text, 'Test', 'doctor', '{}'::jsonb from f $$,
  'reopened, it takes notes again');
select tests.as_owner();

select * from finish();
rollback;
