-- Two records that may be one person are flagged, dismissed with a note,
-- and closed by a merge (20261228200000).
begin;
select plan(13);

select tests.create_role('test_nobody', '{}');
create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('admin') as admin,
  tests.create_user('test_nobody') as nobody,
  tests.create_patient('male', date '1988-03-04') as known;
grant select on who to authenticated;
update public.patients set name = 'Ahmed Hassan', national_id = 'NID-AH-1' where id = (select known from who);

create temp table f (k text primary key, id uuid);
grant select, insert on f to authenticated;

select tests.act_as((select doctor from who));
insert into f select 'm40', (public.register_unidentified_patient('male', 40)->>'patient_id')::uuid;
insert into f select 'm42', (public.register_unidentified_patient('male', 42)->>'patient_id')::uuid;
insert into f select 'f41', (public.register_unidentified_patient('female', 41)->>'patient_id')::uuid;
insert into f select 'm70', (public.register_unidentified_patient('male', 70)->>'patient_id')::uuid;
select tests.as_owner();

create temp view pair as
  select c.*, a.k as ka, b.k as kb from public.identity_candidates c
    join f a on a.id = c.unknown_patient_id join f b on b.id = c.candidate_patient_id;
grant select on pair to authenticated;

select is((select count(*) from pair where kind = 'duplicate_unknown' and 'm40' in (ka, kb) and 'm42' in (ka, kb)),
  1::bigint, 'two unknown men of about the same age, registered together, are paired once');
select is((select count(*) from pair where 'f41' in (ka, kb) and ('m40' in (ka, kb) or 'm42' in (ka, kb))),
  0::bigint, 'not a woman with a man');
select is((select count(*) from pair where 'm70' in (ka, kb)), 0::bigint, 'nor a man thirty years older');
select is((select identity_status from public.patients where id = (select id from f where k = 'm40')),
  'suspected', 'a paired unknown patient is a possible match');
select is((select identity_status from public.patients where id = (select id from f where k = 'f41')),
  'unidentified', 'an unpaired one is not');
select ok((select reasons @> array['same sex'] from pair where 'm40' in (ka, kb) and 'm42' in (ka, kb)),
  'the pair says why');

-- An identity entered that matches a known record.
select tests.act_as((select doctor from who));
select public.propose_patient_identity((select id from f where k = 'm70'), 'Ahmed Hassan',
  date '1987-06-01', true, 'male', null, '{}', 'relative', 'Cousin');
select tests.as_owner();
select is((select kind from public.identity_candidates
            where unknown_patient_id = (select id from f where k = 'm70') and candidate_patient_id = (select known from who)),
  'existing_record', 'a name and birth year that match a known record raise it');

-- Dismissing.
select tests.act_as((select nobody from who));
select throws_ok($$ select public.dismiss_identity_candidate((select id from pair where 'm40' in (ka, kb) and 'm42' in (ka, kb)), 'x') $$,
  '42501', null, 'dismissing needs edit_encounter');
select tests.as_owner();
select tests.act_as((select doctor from who));
select throws_ok($$ select public.dismiss_identity_candidate((select id from pair where 'm40' in (ka, kb) and 'm42' in (ka, kb)), ' ') $$,
  '22023', null, 'a note is required');
select public.dismiss_identity_candidate((select id from pair where 'm40' in (ka, kb) and 'm42' in (ka, kb)),
  'Different tattoos; two brothers');
select is(public.find_identity_candidates((select id from f where k = 'm40')), 0,
  'looking again does not raise a dismissed pair');
select tests.as_owner();
select is((select identity_status from public.patients where id = (select id from f where k = 'm40')),
  'unidentified', 'with nothing open, back to unidentified');
select is((select count(*) from public.audit_events
            where action = 'identity_match_dismissed' and entity_id in (select id::text from f)),
  1::bigint, 'the dismissal is audited');

-- A merge closes the pairs of the record that goes.
select tests.act_as((select doctor from who));
insert into f select 'm41', (public.register_unidentified_patient('male', 41)->>'patient_id')::uuid;
select tests.as_owner();
select tests.act_as((select admin from who));
select public.merge_patients((select id from f where k = 'm41'), (select id from f where k = 'm42'), 'Same casualty');
select tests.as_owner();
select is((select count(*) from pair where status = 'open' and 'm41' in (ka, kb)), 0::bigint,
  'the merged record has no open pair');

select * from finish();
rollback;
