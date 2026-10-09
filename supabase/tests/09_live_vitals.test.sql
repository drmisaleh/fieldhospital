-- The vitals in play: every open visit's, and any from the last 48 hours,
-- read whole rather than capped at 1000 (20261225200002).
begin;
select plan(4);

create temp table f as select tests.create_user('doctor') as doctor,
  tests.create_encounter(tests.create_patient()) as open_visit,
  tests.create_encounter(tests.create_patient()) as closed_visit;
grant select on f to authenticated;
insert into public.vitals (patient_id, encounter_id, "timestamp", heart_rate)
select (select patient_id from public.encounters where id = open_visit), open_visit, now() - interval '10 days', 71 from f
union all
select (select patient_id from public.encounters where id = closed_visit), closed_visit, now() - interval '10 days', 72 from f
union all
select (select patient_id from public.encounters where id = closed_visit), closed_visit, now() - interval '1 hour', 73 from f;
select set_config('request.jwt.claims', json_build_object('sub', (select doctor from f))::text, true);
select tests.discharge((select closed_visit from f), 'dischargeHome');

select tests.act_as((select doctor from f));
select ok(exists (select 1 from public.live_vitals() where heart_rate = 71), 'an open visit''s reading of ten days ago');
select ok(exists (select 1 from public.live_vitals() where heart_rate = 73), 'a closed visit''s reading of an hour ago');
select ok(not exists (select 1 from public.live_vitals() where heart_rate = 72), 'not a closed visit''s old reading');
select tests.as_owner();

select tests.act_as_anon();
select throws_ok($$ select count(*) from public.live_vitals() $$, '42501', null, 'not for anon');
select tests.as_owner();

select * from finish();
rollback;
