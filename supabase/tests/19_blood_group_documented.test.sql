-- A patient's blood group comes from a grouping, never from what a client
-- typed (20261230200000).
begin;
select plan(5);

create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('labTech') as labtech,
  tests.create_patient() as pt;
grant select on who to authenticated;

select tests.act_as((select doctor from who));
insert into public.patients (name, date_of_birth, gender, blood_group)
values ('Registered With A Group', date '1980-01-01', 'male', 'A+');
select tests.as_owner();
select is((select blood_group from public.patients where name = 'Registered With A Group'),
  null, 'registration does not set a blood group');

select tests.act_as((select doctor from who));
update public.patients set blood_group = 'AB-' where id = (select pt from who);
select tests.as_owner();
select is((select blood_group from public.patients where id = (select pt from who)),
  null, 'nor does editing the patient');

select tests.act_as((select labtech from who));
select lives_ok(
  $$ select public.record_blood_group((select pt from who), 'b', 'positive', 'SPEC-1') $$,
  'the lab records a grouping');
select tests.as_owner();
select is((select blood_group from public.patients where id = (select pt from who)),
  'B+', 'the grouping sets the reported group');

select tests.act_as((select doctor from who));
update public.patients set name = name || ' Renamed', blood_group = 'O-'
 where id = (select pt from who);
select tests.as_owner();
select is((select blood_group from public.patients where id = (select pt from who)),
  'B+', 'a later save of the patient does not overwrite it');

select * from finish();
rollback;
