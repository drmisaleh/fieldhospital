-- Pre-made MCI tags carry reserved MRNs; a scanned tag registers the
-- casualty under it, once (20261228300000).
begin;
select plan(14);

create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user('admin') as admin;
grant select on who to authenticated;
update public.mci_incidents set stood_down_at = now() where stood_down_at is null;

create temp table f (k text primary key, id uuid, code text);
grant select, insert on f to authenticated;

select tests.act_as((select doctor from who));
select throws_ok($$ select public.generate_mci_tag_batch(10, 'ER store') $$, '42501', null,
  'printing tags needs declare_mci');
select tests.as_owner();

select tests.act_as((select admin from who));
select throws_ok($$ select public.generate_mci_tag_batch(0, 'ER store') $$, '22023', null, 'a batch has at least one tag');
select throws_ok($$ select public.generate_mci_tag_batch(5, ' ') $$, '22023', null, 'and a name');
insert into f select 'batch', public.generate_mci_tag_batch(3, 'ER store cupboard'), null;
select tests.as_owner();

insert into f select 't' || row_number() over (order by mrn), null, mrn
  from public.mci_tag_stock where batch_id = (select id from f where k = 'batch');

select is((select count(*) from public.mci_tag_stock where batch_id = (select id from f where k = 'batch') and status = 'available'),
  3::bigint, 'three tags, available');
select ok((select bool_and(public.mrn_is_valid(code)) from f where k like 't%'), 'each a valid MRN');

-- A scanned tag at MCI intake.
select tests.act_as((select doctor from who));
insert into f select 'cas', (r->>'patient_id')::uuid, r->>'casualty_tag'
  from (select public.mci_rapid_intake(p_tag => (select substr(code, 1, 4) || ' ' || substr(code, 5) from f where k = 't1'),
                                       p_gender => 'male', p_age_years => 30) as r) x;
select tests.as_owner();
select is((select mrn from public.patients where id = (select id from f where k = 'cas')),
  (select code from f where k = 't1'), 'the casualty''s MRN is the tag''s');
select is((select code from f where k = 'cas'), (select code from f where k = 't1'), 'and the tag is the visit''s casualty tag');
select ok((select status = 'assigned' and patient_id = (select id from f where k = 'cas')
             from public.mci_tag_stock where mrn = (select code from f where k = 't1')),
  'the tag is assigned to them');

select tests.act_as((select doctor from who));
select throws_ok($$ select public.register_unidentified_patient('female', 20, null, null, (select code from f where k = 't1')) $$,
  '23505', null, 'a tag is never used twice');
select throws_ok($$ select public.register_unidentified_patient('female', 20, null, null, '10000011') $$,
  '22023', null, 'an MRN that is not a tag is refused');
select tests.as_owner();

-- A client cannot pick an MRN, even a tag's.
select tests.act_as((select doctor from who));
insert into public.patients (name, date_of_birth, gender, national_id, mrn)
values ('Smuggled', date '1990-01-01', 'male', 'NID-SMUG', (select code from f where k = 't2'));
select tests.as_owner();
select isnt((select mrn from public.patients where name = 'Smuggled'), (select code from f where k = 't2'),
  'a sent MRN is replaced, tag or not');

-- Cancelling.
select tests.act_as((select admin from who));
select throws_ok($$ select public.cancel_mci_tags(array[(select code from f where k = 't1')], 'Lost') $$,
  '55000', null, 'a tag on a patient is not cancelled');
select is(public.cancel_mci_tags(array[(select code from f where k = 't3')], 'Torn in the store'), 1,
  'an unused one is');
select tests.as_owner();
select is((select available || '/' || assigned || '/' || cancelled from public.mci_tag_batch_summary
            where id = (select id from f where k = 'batch')),
  '1/1/1', 'the batch says what is left');

select * from finish();
rollback;
