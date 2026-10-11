-- A patient's blood group is set once, by the first grouping, and changed
-- only with a reason (20261230300000).
begin;
select plan(13);

create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('labTech') as labtech,
  tests.create_patient() as pt,
  tests.create_patient() as legacy;
grant select on who to authenticated;

-- A group carried over from before groupings were recorded.
update public.patients set blood_group = 'O+' where id = (select legacy from who);

select tests.act_as((select labtech from who));
select public.record_blood_group((select pt from who), 'b', 'positive', 'S-1');
select tests.as_owner();
select is((select blood_group from public.patients where id = (select pt from who)),
  'B+', 'the first grouping sets the group');

select tests.act_as((select labtech from who));
select public.record_blood_group((select pt from who), 'b', 'positive', 'S-2');
select tests.as_owner();
select is((select abo || rh from public.patient_confirmed_group where patient_id = (select pt from who)),
  'bpositive', 'a second agreeing sample confirms it');

select tests.act_as((select labtech from who));
select public.record_blood_group((select pt from who), 'a', 'positive', 'S-3');
select tests.as_owner();
select is((select blood_group from public.patients where id = (select pt from who)),
  'B+', 'a disagreeing grouping does not change the group');
select isnt((select blood_group_disputed_at from public.patients where id = (select pt from who)),
  null, 'it marks the group disputed');
select is((select count(*)::int from public.patient_confirmed_group where patient_id = (select pt from who)),
  0, 'and the patient has no confirmed group while it stands');

select tests.act_as((select doctor from who));
select throws_ok(
  $$ select public.change_patient_blood_group((select pt from who), 'A+', 'Tube S-1 was mislabelled') $$,
  '42501', null, 'changing it needs a laboratory or blood bank permission');
select tests.as_owner();

select tests.act_as((select labtech from who));
select throws_ok(
  $$ select public.change_patient_blood_group((select pt from who), 'A+', '  ') $$,
  '22023', null, 'a change needs a reason');
select throws_ok(
  $$ select public.change_patient_blood_group((select pt from who), 'O-', 'Patient card') $$,
  '22023', null, 'the new group must be one a grouping found');
select lives_ok(
  $$ select public.change_patient_blood_group((select pt from who), 'A+', 'S-1 and S-2 were the bed 4 patient''s tubes') $$,
  'a change with a reason, to a group a sample found');
select tests.as_owner();

select is((select blood_group || coalesce(blood_group_disputed_at::text, '') from public.patients where id = (select pt from who)),
  'A+', 'the group is changed and no longer disputed');
select is((select count(*)::int from public.patient_blood_groups
            where patient_id = (select pt from who) and voided_at is not null
              and void_reason = 'S-1 and S-2 were the bed 4 patient''s tubes'),
  2, 'the groupings it overrules are voided with its reason');
select is((select from_group || ' -> ' || to_group || ' / ' || voided_determinations
             from public.patient_blood_group_changes where patient_id = (select pt from who)),
  'B+ -> A+ / 2', 'the change is kept: from, to and what it voided');

select tests.act_as((select labtech from who));
select public.record_blood_group((select legacy from who), 'a', 'negative', 'L-1');
select tests.as_owner();
select is((select blood_group || ' disputed ' || (blood_group_disputed_at is not null)
             from public.patients where id = (select legacy from who)),
  'O+ disputed true', 'a grouping that disagrees with a carried-over group disputes it');

select * from finish();
rollback;
