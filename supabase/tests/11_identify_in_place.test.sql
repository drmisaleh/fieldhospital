-- An unknown patient is identified on their own record, after a second
-- person has checked it (20261226200000).
begin;
select plan(23);

create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('nurse') as nurse,
  tests.create_user('admin') as admin,
  tests.create_user('admin') as admin2,
  tests.create_patient() as known;
grant select on who to authenticated;
update public.patients set national_id = 'NID-KNOWN-1' where id = (select known from who);

create temp table f (k text primary key, id uuid);
grant select, insert, update on f to authenticated;

select tests.act_as((select doctor from who));
insert into f select 'unk', (public.register_unidentified_patient('male', 40)->>'patient_id')::uuid;
insert into f select 'unk2', (public.register_unidentified_patient('female', 25)->>'patient_id')::uuid;
select tests.as_owner();

select is((select identity_status from public.patients where id = (select id from f where k = 'unk')),
  'unidentified', 'a registered unknown starts unidentified');
select is((select identity_status from public.patients where id = (select known from who)),
  null, 'a patient registered by name has no identity status');

-- Editing cannot name an unknown patient, nor undo identity fields.
select tests.act_as((select doctor from who));
select throws_ok($$ update public.patients set name = 'Ahmed Hassan' where id = (select id from f where k = 'unk') $$,
  '42501', null, 'an unknown patient is not renamed by editing');
update public.patients set is_unidentified = false, identity_status = 'confirmed', unidentified_label = 'Scar on chin'
 where id = (select id from f where k = 'unk');
select tests.as_owner();
select ok((select is_unidentified and identity_status = 'unidentified' and unidentified_label = 'Scar on chin'
             from public.patients where id = (select id from f where k = 'unk')),
  'a direct edit keeps the identity fields but saves the rest');

-- Proposing.
select tests.act_as((select nurse from who));
select throws_ok($$ select public.propose_patient_identity((select id from f where k = 'unk'), 'Ahmed Hassan',
    date '1988-03-04', false, 'male', null, '{}', 'relative', '') $$,
  '22023', null, 'saying how the identity is known is required');
select throws_ok($$ select public.propose_patient_identity((select id from f where k = 'unk'), 'Ahmed Hassan',
    date '1988-03-04', false, 'male', ' nid-known-1 ', '{}', 'document', 'ID card in pocket') $$,
  '23505', null, 'a national ID another record holds is refused: that is a merge');
insert into f select 'p1', public.propose_patient_identity((select id from f where k = 'unk'), ' Ahmed Hassan ',
  date '1988-03-04', false, 'male', 'NID-777', array['0599 000 000', ' '], 'relative', 'Brother at the bedside');
select throws_ok($$ select public.propose_patient_identity((select id from f where k = 'unk'), 'Someone Else',
    date '1990-01-01', false, 'male', null, '{}', 'relative', 'x') $$,
  '55000', null, 'one identity at a time awaits a check');
select tests.as_owner();

select is((select identity_status from public.patients where id = (select id from f where k = 'unk')),
  'verification_pending', 'the patient awaits a second check');
select ok((select is_unidentified and name like 'Unknown %' from public.patients where id = (select id from f where k = 'unk')),
  'and is still unknown meanwhile');
select is((select phone_numbers from public.patient_identity_proposals where id = (select id from f where k = 'p1')),
  array['0599 000 000'], 'blank phone numbers are dropped');

-- Confirming.
select tests.act_as((select doctor from who));
select throws_ok($$ select public.confirm_patient_identity((select id from f where k = 'p1')) $$,
  '42501', null, 'confirming needs merge_patient');
select tests.as_owner();
update public.patient_identity_proposals set proposed_by = (select admin from who) where id = (select id from f where k = 'p1');
select tests.act_as((select admin from who));
select throws_ok($$ select public.confirm_patient_identity((select id from f where k = 'p1')) $$,
  '42501', null, 'the one who entered it cannot confirm it');
select tests.as_owner();

select tests.act_as((select admin2 from who));
select lives_ok($$ select public.confirm_patient_identity((select id from f where k = 'p1'), 'Checked the ID card') $$,
  'a second person confirms');
select tests.as_owner();

select ok((select name = 'Ahmed Hassan' and not is_unidentified and identity_status = 'confirmed'
                  and date_of_birth = date '1988-03-04' and not dob_is_estimated and national_id = 'NID-777'
                  and identified_by_id = (select admin2 from who) and identified_at is not null
                  and not created_via_rapid_intake
             from public.patients where id = (select id from f where k = 'unk')),
  'the same record takes the name, and joins the directory');
select isnt((select mrn from public.patients where id = (select id from f where k = 'unk')), null,
  'and keeps its MRN');
select isnt((select retired_at from public.patient_identifiers where patient_id = (select id from f where k = 'unk') and kind = 'alias'),
  null, 'the alias is retired');
select is((select status from public.patient_identity_proposals where id = (select id from f where k = 'p1')),
  'confirmed', 'the proposal is confirmed');
select is((select count(*) from public.audit_events
            where entity_id = (select id from f where k = 'unk')::text
              and action in ('patient_identity_proposed', 'patient_identified')),
  2::bigint, 'both steps are audited');

-- A stale whole-row edit cannot make them unknown again.
select tests.act_as((select doctor from who));
update public.patients set is_unidentified = true, identity_status = 'unidentified', name = 'Ahmed Hassan'
 where id = (select id from f where k = 'unk');
select tests.as_owner();
select ok((select not is_unidentified and identity_status = 'confirmed' from public.patients where id = (select id from f where k = 'unk')),
  'a stale edit does not undo the identification');

-- Rejecting, withdrawing.
select tests.act_as((select nurse from who));
insert into f select 'p2', public.propose_patient_identity((select id from f where k = 'unk2'), 'Mona Ali',
  date '2000-01-01', true, 'female', null, '{}', 'other', 'Neighbour said so');
select throws_ok($$ select public.reject_patient_identity((select id from f where k = 'p2'), '') $$,
  '22023', null, 'a reason is required');
select lives_ok($$ select public.reject_patient_identity((select id from f where k = 'p2'), 'Entered on the wrong patient') $$,
  'the proposer may withdraw it');
select tests.as_owner();
select is((select status from public.patient_identity_proposals where id = (select id from f where k = 'p2')),
  'withdrawn', 'withdrawn, not rejected');

select tests.act_as((select nurse from who));
insert into f select 'p3', public.propose_patient_identity((select id from f where k = 'unk2'), 'Mona Ali',
  date '2000-01-01', true, 'female', null, '{}', 'relative', 'Two relatives disagree');
select tests.as_owner();
select tests.act_as((select admin from who));
select public.reject_patient_identity((select id from f where k = 'p3'), 'Relatives disagree', true);
select tests.as_owner();
select ok((select is_unidentified and identity_status = 'disputed' from public.patients where id = (select id from f where k = 'unk2')),
  'a rejected identity can leave the patient disputed, still unknown');

select * from finish();
rollback;
