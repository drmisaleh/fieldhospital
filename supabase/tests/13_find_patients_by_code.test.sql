-- A patient is found by any code they carry, and a merged record's codes
-- lead to the survivor (20261228100000).
begin;
select plan(9);

select tests.create_role('test_nobody', '{}');
create temp table who as select
  tests.create_user('admin') as admin,
  tests.create_user('test_nobody') as nobody,
  tests.create_patient() as known;
grant select on who to authenticated;
update public.mci_incidents set stood_down_at = now() where stood_down_at is null;

create temp table f (k text primary key, id uuid, code text);
grant select, insert on f to authenticated;

select tests.act_as((select admin from who));
insert into f select 'unk', (r->>'patient_id')::uuid, r->>'alias'
  from (select public.register_unidentified_patient('male', 40) as r) x;
insert into f select 'tagged', (r->>'patient_id')::uuid, r->>'casualty_tag'
  from (select public.mci_rapid_intake(p_tag => 'mkt-77', p_gender => 'female', p_age_years => 20) as r) x;
select tests.as_owner();
update f set code = (select mrn from public.patients where id = f.id) where k = 'unk';
insert into f select 'unk_alias', id, (select value from public.patient_identifiers where patient_id = f.id and kind = 'alias')
  from f where k = 'unk';

select tests.act_as((select admin from who));
select is((select patient_id from public.find_patients_by_code((select code from f where k = 'unk'))),
  (select id from f where k = 'unk'), 'by MRN');
select is((select matched_by from public.find_patients_by_code(
            ' ' || substr((select code from f where k = 'unk'), 1, 4) || '-' || substr((select code from f where k = 'unk'), 5) || ' ')),
  'mrn', 'an MRN typed with a hyphen and spaces');
select is((select patient_id from public.find_patients_by_code((select code from f where k = 'unk_alias'))),
  (select id from f where k = 'unk'), 'by alias');
select is((select patient_id from public.find_patients_by_code(
            'unknown-' || ltrim(substring((select code from f where k = 'unk_alias') from '[0-9]+$'), '0'))),
  (select id from f where k = 'unk'), 'by alias typed loosely');
select is((select patient_id from public.find_patients_by_code('MKT-77')),
  (select id from f where k = 'tagged'), 'by casualty tag');
select is((select count(*) from public.find_patients_by_code('  ')), 0::bigint, 'an empty code finds nobody');

select public.merge_patients((select id from f where k = 'unk'), (select known from who), 'Same person');
select is((select patient_id from public.find_patients_by_code((select code from f where k = 'unk'))),
  (select known from who), 'a merged record''s MRN leads to the survivor');
select is((select matched_by from public.find_patients_by_code((select code from f where k = 'unk'))),
  'retired_mrn', 'and says it is a retired MRN');
select tests.as_owner();

select tests.act_as((select nobody from who));
select is((select count(*) from public.find_patients_by_code((select code from f where k = 'unk'))),
  0::bigint, 'someone who may not see the patient finds nobody');
select tests.as_owner();

select * from finish();
rollback;
