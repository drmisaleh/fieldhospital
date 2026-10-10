-- The complaint list and a visit's complaints (20261231100000).
begin;
select plan(13);

select tests.create_role('test_configurer', array['configure_facility']);
select tests.create_role('test_nobody', '{}');
create temp table f as
  select tests.create_user('test_configurer') as configurer,
         tests.create_user('test_nobody') as nobody,
         tests.create_user('doctor') as doctor,
         tests.create_encounter(tests.create_patient()) as enc;
grant select on f to authenticated;

-- The list is seeded, with the corrections the design doc names.
select ok((select count(*) from public.presenting_complaints) >= 187, 'the list is seeded');
select ok(not exists (select 1 from public.presenting_complaints where code like 'MSK_FEVER'),
  'systemic complaints are not filed under MSK_');
select is((select confidential from public.presenting_complaints where code = 'TRAU_SV'), true,
  'sexual violence is confidential');

-- A code is an identity.
select throws_ok($$ update public.presenting_complaints set code = 'TRAU_GUNSHOT' where code = 'TRAU_GSW' $$,
  '23514', null, 'a code never changes');
select throws_ok($$ delete from public.presenting_complaints where code = 'TRAU_GSW' $$,
  '23503', null, 'a complaint is retired, never deleted');

-- MHPSS is offered, never attached.
select throws_ok($$ update public.presenting_complaint_modules set mode = 'attach'
                     where complaint_code = 'NEUR_SUICIDE' and module_key = 'mhpss' $$,
  '23514', null, 'a complaint never attaches MHPSS');

-- A visit's complaint is coded or described.
select throws_ok(format($$ insert into public.encounter_complaints (encounter_id, position)
                            values (%L, 0) $$, (select enc from f)),
  '23514', null, 'an empty complaint is refused');

-- Only whoever configures the facility edits the list, and the edit is audited.
select tests.act_as((select nobody from f));
select throws_ok($$ insert into public.presenting_complaints (code, name, group_name)
                     values ('TEST_X', 'Test', 'Test') $$,
  '42501', null, 'the list is not everyone''s to edit');
select tests.as_owner();

select tests.act_as((select configurer from f));
select lives_ok($$ update public.presenting_complaints set name = 'Gunshot wound (any)'
                    where code = 'TRAU_GSW' $$, 'configure_facility edits the list');
select lives_ok($$ insert into public.presenting_complaint_modules (complaint_code, module_key, mode)
                    values ('TRAU_CUT', 'trauma', 'offer') $$, 'and what a complaint brings');
select tests.as_owner();
select is((select count(*)::int from public.audit_events
            where entity_type = 'presenting_complaints' and entity_id in ('TRAU_GSW', 'TRAU_CUT')
              and user_id = (select configurer from f)::text), 2,
  'both edits are in the audit trail');

-- A visit's complaints are the chart, written only through its functions.
insert into public.encounter_complaints (encounter_id, complaint_code, position)
  values ((select enc from f), 'TRAU_SV', 0);
select tests.act_as((select nobody from f));
select is((select count(*)::int from public.encounter_complaints), 0,
  'without the chart permission no complaint is read');
select tests.as_owner();
select tests.act_as((select doctor from f));
select throws_ok(format($$ insert into public.encounter_complaints (encounter_id, detail)
                            values (%L, 'x') $$, (select enc from f)),
  '42501', null, 'a visit''s complaints are not written directly');
select tests.as_owner();

select * from finish();
rollback;
