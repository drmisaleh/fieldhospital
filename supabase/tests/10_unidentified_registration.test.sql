-- An unknown patient is registered one way and gets an alias that is never
-- issued twice; the identifiers it is given are kept (20261226100000).
begin;
select plan(19);

select tests.create_role('test_nobody', '{}');
create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('test_nobody') as nobody;
grant select on who to authenticated;

-- Intake with no live MCI names the visit after the alias.
update public.mci_incidents set stood_down_at = now() where stood_down_at is null;

create temp table reg (n int, result jsonb);
grant select, insert on reg to authenticated;

select tests.act_as((select nobody from who));
select throws_ok($$ select public.register_unidentified_patient('male', 30) $$, '42501', null,
  'registering an unknown patient needs create_encounter');
select tests.as_owner();

select tests.act_as((select doctor from who));
insert into reg values (1, public.register_unidentified_patient('male', 35, 'Tattoo on left arm'));
insert into reg values (2, public.register_unidentified_patient('other', 0));
select throws_ok($$ select public.register_unidentified_patient('male', null) $$, '22023', null,
  'an estimated age is required');
select throws_ok($$ select public.register_unidentified_patient('m', 30) $$, '22P02', null,
  'a sex the database does not know is refused, not defaulted');
select throws_ok($$ select public.issue_patient_alias(gen_random_uuid()) $$, '42501', null,
  'aliases are issued by the database, not by a user');
select throws_ok(
  $$ insert into public.patient_identifiers (patient_id, issued_to_patient_id, kind, value)
     select (result->>'patient_id')::uuid, (result->>'patient_id')::uuid, 'alias', 'UNKNOWN 9999'
       from reg where n = 1 $$,
  '42501', null, 'a user cannot write an identifier');
select is(
  (select count(*) from public.patient_identifiers i join reg on i.patient_id = (reg.result->>'patient_id')::uuid),
  2::bigint, 'the registering doctor reads both aliases');
select tests.as_owner();

select matches((select result->>'alias' from reg where n = 1), '^UNKNOWN [0-9]{4,}$',
  'the alias is UNKNOWN and at least four digits');
select isnt((select result->>'alias' from reg where n = 1), (select result->>'alias' from reg where n = 2),
  'two unknowns never share an alias');
select is(
  (select p.name from public.patients p join reg on p.id = (reg.result->>'patient_id')::uuid where n = 1),
  initcap((select result->>'alias' from reg where n = 1)),
  'the patient is named after the alias');
select is(
  (select p.mrn from public.patients p join reg on p.id = (reg.result->>'patient_id')::uuid where n = 1),
  (select result->>'mrn' from reg where n = 1),
  'the patient has its MRN from the start');
select ok(
  (select p.is_unidentified and p.dob_is_estimated and p.national_id is null
          and p.unidentified_label = 'Tattoo on left arm' and p.gender = 'male'
     from public.patients p join reg on p.id = (reg.result->>'patient_id')::uuid where n = 1),
  'unidentified, estimated age, no national ID, description kept');
select is(
  (select extract(year from age(date_trunc('year', now()), p.date_of_birth))::int
     from public.patients p join reg on p.id = (reg.result->>'patient_id')::uuid where n = 1),
  35, 'the date of birth is estimated from the age');

-- An identifier is kept: never deleted, never rewritten, but it follows a merge.
select throws_ok(
  $$ delete from public.patient_identifiers where patient_id = (select (result->>'patient_id')::uuid from reg where n = 1) $$,
  '42501', null, 'an identifier is never deleted');
select throws_ok(
  $$ update public.patient_identifiers set value = 'UNKNOWN 99999'
      where patient_id = (select (result->>'patient_id')::uuid from reg where n = 1) $$,
  '42501', null, 'nor rewritten');
select lives_ok(
  $$ update public.patient_identifiers set patient_id = (select (result->>'patient_id')::uuid from reg where n = 2)
      where patient_id = (select (result->>'patient_id')::uuid from reg where n = 1) $$,
  'but it can move to another record, as a merge moves it');

-- MCI intake goes through the same door.
select tests.act_as((select doctor from who));
insert into reg values (3, public.mci_rapid_intake(p_gender => 'female', p_age_years => 60, p_triage_level => 'urgent'));
select tests.as_owner();

select matches((select result->>'alias' from reg where n = 3), '^UNKNOWN [0-9]{4,}$',
  'an MCI casualty gets an alias too');
select is(
  (select count(*) from public.patient_identifiers i join reg on i.patient_id = (reg.result->>'patient_id')::uuid
    where n = 3 and i.kind = 'alias'),
  1::bigint, 'recorded once');
select is(
  (select e.casualty_tag from public.encounters e join reg on e.id = (reg.result->>'encounter_id')::uuid where n = 3),
  (select result->>'alias' from reg where n = 3),
  'with no live MCI and no typed tag, the alias stands in for the tag');
select is(
  (select p.gender::text from public.patients p join reg on p.id = (reg.result->>'patient_id')::uuid where n = 3),
  'female', 'and keeps the sex it was given');

select * from finish();
rollback;
