-- Theatre, triage and blood records are read with the chart or the portal
-- that works on them, not by any active user (20261225500000).
begin;
select plan(6);

create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('labTech') as lab,
  tests.create_user('xrayTech') as xray,
  tests.create_patient() as patient;
grant select on who to authenticated;
create temp table enc as select tests.create_encounter((select patient from who)) as id;
grant select on enc to authenticated;

insert into public.triage_events (encounter_id, patient_id, level, recorded_by)
select (select id from enc), patient, 'urgent', 'test' from who;
alter table public.patient_blood_groups disable trigger user;
insert into public.patient_blood_groups (patient_id, abo, rh, specimen_id, determined_by)
select patient, 'o', 'positive', 'S1', 'test' from who;
alter table public.patient_blood_groups enable trigger user;

create function pg_temp.count_as(p_user uuid, p_table text) returns bigint language plpgsql as $$
declare n bigint; begin
  perform tests.act_as(p_user);
  execute format('select count(*) from public.%I where patient_id = $1', p_table)
    into n using (select patient from who);
  perform tests.as_owner();
  return n;
end $$;

select is(pg_temp.count_as((select doctor from who), 'triage_events'), 1::bigint, 'a doctor reads the triage history');
select is(pg_temp.count_as((select lab from who), 'triage_events'), 0::bigint, 'a lab technician does not');
select is(pg_temp.count_as((select xray from who), 'triage_events'), 0::bigint, 'nor an X-ray technician');
select is(pg_temp.count_as((select doctor from who), 'patient_blood_groups'), 1::bigint, 'a doctor reads the blood group');
select is(pg_temp.count_as((select lab from who), 'patient_blood_groups'), 1::bigint, 'the blood bank does too');
select is(pg_temp.count_as((select xray from who), 'patient_blood_groups'), 0::bigint, 'an X-ray technician does not');

select * from finish();
rollback;
