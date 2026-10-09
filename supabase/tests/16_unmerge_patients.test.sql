-- A merge writes a ledger and an administrator can undo it from there
-- (20261228400000).
begin;
select plan(13);

create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('admin') as admin,
  tests.create_patient() as known;
grant select on who to authenticated;
update public.patients set phone_numbers = '{0599-1}' where id = (select known from who);

create temp table f (k text primary key, id uuid);
grant select, insert on f to authenticated;

select tests.act_as((select doctor from who));
insert into f select 'unk', (public.register_unidentified_patient('male', 40)->>'patient_id')::uuid;
insert into f select 'enc', tests.create_encounter((select id from f where k = 'unk'));
select tests.as_owner();
update public.patients set phone_numbers = '{0599-2}', blood_group = 'O+' where id = (select id from f where k = 'unk');

select tests.act_as((select admin from who));
insert into f select 'merge', (public.merge_patients((select id from f where k = 'unk'), (select known from who), 'Same man')->>'merge_id')::uuid;
-- Recorded on the survivor after the merge: stays there.
insert into f select 'after', tests.create_encounter((select known from who));
select tests.as_owner();

select ok((select count(*) > 0 from public.patient_merge_moves where merge_id = (select id from f where k = 'merge')
            and table_name = 'encounters' and row_key = (select id::text from f where k = 'enc')),
  'the merge wrote down the visit it moved');
select is((select blood_group from public.patients where id = (select known from who)), 'O+',
  'the survivor took the blood group it lacked');

select tests.act_as((select doctor from who));
select throws_ok($$ select public.unmerge_patients((select id from f where k = 'merge'), 'Wrong man') $$,
  '42501', null, 'undoing a merge is an administrator''s');
select tests.as_owner();

select tests.act_as((select admin from who));
select throws_ok($$ select public.unmerge_patients((select id from f where k = 'merge'), ' ') $$,
  '22023', null, 'with a reason');
select lives_ok($$ select public.unmerge_patients((select id from f where k = 'merge'), 'Brother was wrong; not him') $$,
  'the administrator undoes it');
select throws_ok($$ select public.unmerge_patients((select id from f where k = 'merge'), 'Again') $$,
  '55000', null, 'once');
select tests.as_owner();

select ok((select not is_merged and merged_into_id is null and is_unidentified
             from public.patients where id = (select id from f where k = 'unk')),
  'the record that went is open again, still unknown');
select is((select patient_id from public.encounters where id = (select id from f where k = 'enc')),
  (select id from f where k = 'unk'), 'its visit is back');
select is((select patient_id from public.encounters where id = (select id from f where k = 'after')),
  (select known from who), 'what was recorded on the survivor since stays there');
select is((select blood_group from public.patients where id = (select known from who)), null,
  'the survivor''s filled-in blood group is taken back');
select is((select phone_numbers from public.patients where id = (select known from who)), array['0599-1'],
  'and its phone numbers');
select is((select patient_id from public.find_patients_by_code((select mrn from public.patients where id = (select id from f where k = 'unk')))),
  (select id from f where k = 'unk'), 'its MRN finds it again, not the survivor');
select is((select status from public.patient_merges where id = (select id from f where k = 'merge')), 'undone',
  'the merge is marked undone');

select * from finish();
rollback;
