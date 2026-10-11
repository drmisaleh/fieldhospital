-- A visit's number is the visit ID, nothing in the database is still named
-- for one organisation, and the facility has a name whoever configures it
-- sets (20270101100000, 20270101200000).
begin;
select plan(9);

select is(
  (select string_agg(x, ', ') from (
     select table_name || '.' || column_name as x from information_schema.columns
      where table_schema = 'public' and (column_name ilike '%icrc%' or table_name ilike '%icrc%')
     union all
     select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and (p.proname ilike '%icrc%' or p.prosrc ilike '%icrc%')
     union all
     select tgname from pg_trigger where not tgisinternal and tgname ilike '%icrc%'
     union all
     select indexname from pg_indexes where schemaname = 'public' and indexname ilike '%icrc%'
   ) s),
  null, 'nothing in the database is named for the ICRC any more');

select has_column('public', 'encounters', 'visit_id', 'a visit has a visit_id');
select has_table('public', 'visit_day_counters', 'the day counters are visit_day_counters');
select has_function('public', 'next_visit_id', array['date'], 'next_visit_id numbers a visit');

create temp table who as select
  tests.create_user('doctor') as doctor,
  tests.create_user(tests.create_role('test_configurer', array['configure_facility'])) as configurer,
  tests.create_patient() as pt;
grant select on who to authenticated;

-- A visit registered without a number takes the day's next.
select tests.act_as((select doctor from who));
insert into public.encounters (patient_id, type, "timestamp", created_by)
values ((select pt from who), 'er', now(), (select doctor from who)::text);
select tests.as_owner();
select matches(
  (select visit_id from public.encounters where patient_id = (select pt from who) order by "timestamp" desc limit 1),
  '^\d\d\.\d\d\.\d\d\.\d{3,}$', 'a registered visit takes a visit ID');

-- The facility's name.
select is((select facility_name from public.hospital_settings), 'Field Hospital', 'the facility is "Field Hospital" until named');

select tests.act_as((select doctor from who));
select throws_ok($$ select public.set_facility_name('Riverside District Hospital') $$, '42501', null,
  'a doctor does not name the facility');

select tests.act_as((select configurer from who));
select lives_ok($$ select public.set_facility_name('  Riverside District Hospital ') $$, 'configure_facility names it');
select tests.as_owner();
select is((select facility_name from public.hospital_settings), 'Riverside District Hospital', 'the name is kept trimmed');

select * from finish();
rollback;
