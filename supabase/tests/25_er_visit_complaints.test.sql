-- An ER visit registered with complaints from the list (20261231200000).
begin;
select plan(12);

create temp table f as
  select tests.create_user('doctor') as doctor,
         tests.create_patient('male') as man,
         tests.create_patient('female') as woman,
         tests.create_patient('female') as plain;
grant select on f to authenticated;

select tests.act_as((select doctor from f));
create temp table v as select
  (public.start_er_visit(jsonb_build_object(
     'patient_id', (select man from f),
     'complaints', jsonb_build_array(
       jsonb_build_object('code', 'TRAU_GSW', 'detail', 'L thigh'),
       jsonb_build_object('code', 'TRAU_SV', 'detail', 'said in confidence'),
       jsonb_build_object('detail', 'fell from a roof'),
       jsonb_build_object('code', 'NOT_A_CODE'),
       jsonb_build_object('code', 'TRAU_GSW')),
     'modules', jsonb_build_array('trauma', 'mhpss', 'maternity', 'burns')
   )) ->> 'id')::uuid as man_visit,
  (public.start_er_visit(jsonb_build_object(
     'patient_id', (select woman from f),
     'complaints', jsonb_build_array(jsonb_build_object('code', 'OBS_LABOR')),
     'modules', jsonb_build_array('maternity')
   )) ->> 'id')::uuid as woman_visit,
  (public.start_er_visit(jsonb_build_object(
     'patient_id', (select plain from f),
     'chief_complaint', 'Headache since morning'
   )) ->> 'id')::uuid as plain_visit;
select tests.as_owner();

-- The complaints, in order, an unknown code with nothing to say dropped and
-- a repeat counted once.
select is(
  (select array_agg(coalesce(complaint_code, '-') order by position)
     from public.encounter_complaints where encounter_id = (select man_visit from v)),
  array['TRAU_GSW', 'TRAU_SV', '-'],
  'the complaints are kept in the order picked');
select is(
  (select detail from public.encounter_complaints
    where encounter_id = (select man_visit from v) and complaint_code is null),
  'fell from a roof', 'a complaint the list does not have is kept as text');

-- The line the board reads, with the confidential complaint unnamed.
select is(
  (select chief_complaint from public.encounters where id = (select man_visit from v)),
  'Gunshot wound (L thigh); Confidential complaint; fell from a roof',
  'the visit''s line is composed from its complaints');
select ok(
  (select chief_complaint from public.encounters where id = (select man_visit from v))
    not like '%confidence%',
  'a confidential complaint''s detail never reaches the line');

-- The modules the complaints add, and only those.
select ok(
  (select 'trauma' = any (modules) from public.encounters where id = (select man_visit from v)),
  'a gunshot wound adds Trauma');
select is(
  (select module_sources ->> 'trauma' from public.encounters where id = (select man_visit from v)),
  'complaint', 'and says the complaint brought it');
select ok(
  (select not ('mhpss' = any (modules)) from public.encounters where id = (select man_visit from v)),
  'MHPSS is never added by a complaint');
select ok(
  (select not ('maternity' = any (modules)) and not ('burns' = any (modules))
     from public.encounters where id = (select man_visit from v)),
  'a module no complaint adds, or the patient cannot have, is left off');
select ok(
  (select 'maternity' = any (modules) from public.encounters where id = (select woman_visit from v)),
  'labour adds Maternity for a woman');
select ok(
  exists (select 1 from public.audit_events
           where entity_type = 'encounters' and entity_id = (select man_visit from v)::text
             and reason like '%Trauma (complaint)%'),
  'the audit says the complaint added it');

-- A caller that sends no complaints is unaffected.
select is(
  (select chief_complaint from public.encounters where id = (select plain_visit from v)),
  'Headache since morning', 'a visit without complaints keeps the typed line');

-- The helpers are the database's own.
select tests.act_as((select doctor from f));
select throws_ok(
  format($$ select public._write_encounter_complaints(%L, '[]'::jsonb) $$, (select man_visit from v)),
  '42501', null, 'a user cannot write complaints past the functions');
select tests.as_owner();

select * from finish();
rollback;
