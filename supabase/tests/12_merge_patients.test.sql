-- Merging is merge_patient's alone, needs a reason, and leaves the record
-- that goes findable by its MRN (20261226300000).
begin;
select plan(16);

create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('admin') as admin,
  tests.create_patient() as known,
  tests.create_patient() as known2;
grant select on who to authenticated;

create temp table f (k text primary key, id uuid);
grant select, insert on f to authenticated;

select tests.act_as((select doctor from who));
insert into f select 'unk', (public.register_unidentified_patient('male', 40)->>'patient_id')::uuid;
insert into f select 'unk2', (public.register_unidentified_patient('male', 40)->>'patient_id')::uuid;
insert into f select 'enc', tests.create_encounter((select id from f where k = 'unk'));
insert into f select 'prop', public.propose_patient_identity((select id from f where k = 'unk'), 'Ahmed Hassan',
  date '1988-03-04', false, 'male', null, '{}', 'relative', 'Brother');

select throws_ok($$ select public.merge_patients((select id from f where k = 'unk'), (select known from who), 'Same man') $$,
  '42501', null, 'a doctor cannot merge: merge_patient only');
select throws_ok($$ select public.merge_mci_patient((select id from f where k = 'unk'), (select known from who), 'Same man') $$,
  '42501', null, 'nor through the old name');
select tests.as_owner();

select tests.act_as((select admin from who));
select throws_ok($$ select public.merge_patients((select id from f where k = 'unk'), (select known from who), ' ') $$,
  '22023', null, 'a reason is required');
select throws_ok($$ select public.merge_patients((select known from who), (select id from f where k = 'unk2'), 'Same man') $$,
  '22023', null, 'a known record is not merged into an unknown one');
select lives_ok($$ select public.merge_patients((select id from f where k = 'unk'), (select known from who), 'Brother identified him; ID card matches') $$,
  'the admin merges the unknown record into the known one');
select tests.as_owner();

select ok((select is_merged and merged_into_id = (select known from who) and merge_notes = 'Brother identified him; ID card matches'
             from public.patients where id = (select id from f where k = 'unk')),
  'the record that goes is closed, with the reason');
select is((select patient_id from public.encounters where id = (select id from f where k = 'enc')),
  (select known from who), 'its visit moved to the survivor');
select is((select value from public.patient_identifiers
            where patient_id = (select known from who) and kind = 'retired_mrn'),
  (select mrn from public.patients where id = (select id from f where k = 'unk')),
  'its MRN now finds the survivor');
select is((select count(*) from public.patient_identifiers
            where patient_id = (select known from who) and kind = 'alias' and retired_at is not null),
  1::bigint, 'its alias came across, retired');
select is((select status from public.patient_identity_proposals where id = (select id from f where k = 'prop')),
  'withdrawn', 'the identity awaiting a check was withdrawn');
select is((select unidentified_label from public.patients where id = (select known from who)),
  null, 'the survivor''s description is not overwritten with the old name');
select is((select changes->>'source_mrn' from public.audit_events
            where entity_id = (select id from f where k = 'unk')::text and action = 'patient_merged'),
  (select mrn from public.patients where id = (select id from f where k = 'unk')),
  'the audit names the MRN that went');

-- Two unknowns of one person; then a duplicate registration by name.
select tests.act_as((select admin from who));
select lives_ok($$ select public.merge_patients((select id from f where k = 'unk2'), (select known2 from who), 'Duplicate') $$,
  'an unknown into another record');
select public.merge_patients((select known2 from who), (select known from who), 'Registered twice');
select tests.as_owner();
select ok((select count(*) = 3 from public.patient_identifiers where patient_id = (select known from who) and kind = 'retired_mrn'),
  'every MRN that went still finds the one survivor');
select is((select count(*) from public.patient_identifiers where patient_id = (select known from who) and kind = 'previous_name'),
  case when (select lower(name) from public.patients where id = (select known2 from who))
            = (select lower(name) from public.patients where id = (select known from who)) then 0 else 1 end::bigint,
  'a known record''s other name is kept as a previous name');
select is((select count(*) from public.patient_identifiers where patient_id = (select known from who) and kind = 'alias'),
  2::bigint, 'and every alias, across two merges');

select * from finish();
rollback;
