-- A visit's medicines go with the patient when it ends, and come back when
-- the discharge is reverted (20261225300000).
begin;
select plan(8);

create temp table f as select
  tests.create_user('doctor') as doctor,
  tests.create_encounter(tests.create_patient()) as er;
alter table f add column admission uuid, add column active_order uuid;
update f set admission = tests.create_encounter((select patient_id from public.encounters where id = er), 'admission');
update public.encounters set parent_encounter_id = (select er from f) where id = (select admission from f);
update f set active_order = tests.create_med_order(er);
grant select on f to authenticated;

-- Admitted from the ER: the order follows the patient.
select set_config('request.jwt.claims', json_build_object('sub', (select doctor from f))::text, true);
select tests.discharge((select er from f), 'inpatientAdmission', (select admission from f));
select is((select encounter_id from public.medication_orders where id = (select active_order from f)),
  (select admission from f), 'admitted: the order moves to the admission''s chart');
select is((select status::text from public.medication_orders where id = (select active_order from f)),
  'active', 'still active there');
select is((select p.kind from public.medication_orders m join public.plans p on p.id = m.plan_id
            where m.id = (select active_order from f)),
  'orders', 'under the admission''s list of orders outside a plan');

-- Reverted: it comes back.
select tests.act_as((select doctor from f));
select public.revert_encounter_discharge((select er from f), 'Admitted in error');
select tests.as_owner();
select is((select encounter_id from public.medication_orders where id = (select active_order from f)),
  (select er from f), 'a reverted admission brings the order back to the visit');
select is((select count(*) from public.encounters where id = (select admission from f)), 0::bigint,
  'and the admission goes');

-- Discharged home: the order is stopped, and a revert resumes it.
select set_config('request.jwt.claims', json_build_object('sub', (select doctor from f))::text, true);
select tests.discharge((select er from f), 'dischargeHome');
select is((select status::text || ' / ' || discontinue_reason from public.medication_orders
            where id = (select active_order from f)),
  'discontinued / Patient discharged', 'discharged home: the order is stopped, with why');
select tests.act_as((select doctor from f));
select public.revert_encounter_discharge((select er from f), 'Not going home yet');
select tests.as_owner();
select is((select status::text from public.medication_orders where id = (select active_order from f)),
  'active', 'a reverted discharge resumes it');
select is((select discontinue_reason from public.medication_orders where id = (select active_order from f)),
  null, 'with the stop undone');

select * from finish();
rollback;
