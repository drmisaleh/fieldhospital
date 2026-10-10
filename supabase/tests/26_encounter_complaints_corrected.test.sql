-- A visit's complaints corrected on the chart (20261231300000).
begin;
select plan(8);

select tests.create_role('test_nobody', '{}');
create temp table f as
  select tests.create_user('doctor') as doctor,
         tests.create_user('test_nobody') as nobody,
         tests.create_encounter(tests.create_patient('male')) as enc;
grant select on f to authenticated;

-- Trauma was taken off this chart by a clinician.
update public.encounters set module_sources = '{"trauma": "removed"}'::jsonb
 where id = (select enc from f);

select tests.act_as((select nobody from f));
select throws_ok(
  format($$ select public.set_encounter_complaints(%L, '[{"code": "SYS_FEVER"}]'::jsonb) $$, (select enc from f)),
  '42501', null, 'correcting complaints needs edit_encounter');
select tests.as_owner();

select tests.act_as((select doctor from f));
select is(
  public.set_encounter_complaints((select enc from f),
    '[{"code": "TRAU_GSW", "detail": "R arm"}, {"code": "ENV_BURN"}]'::jsonb,
    '["trauma", "burns"]'::jsonb),
  'Gunshot wound (R arm); Thermal burn',
  'the corrected line is returned');
select tests.as_owner();

select is(
  (select chief_complaint from public.encounters where id = (select enc from f)),
  'Gunshot wound (R arm); Thermal burn', 'and written on the visit');
select is(
  (select count(*)::int from public.encounter_complaints where encounter_id = (select enc from f)), 2,
  'the complaints are replaced');
select ok(
  (select 'burns' = any (modules) from public.encounters where id = (select enc from f)),
  'a module the new complaint adds goes on the chart');
select ok(
  (select not ('trauma' = any (modules)) from public.encounters where id = (select enc from f)),
  'a module a clinician took off is not put back');
select ok(
  exists (select 1 from public.audit_events
           where entity_type = 'encounters' and entity_id = (select enc from f)::text
             and action = 'complaints'),
  'the correction is in the audit trail');

-- A closed visit is not changed.
update public.encounters set discharge_date_time = now() where id = (select enc from f);
select tests.act_as((select doctor from f));
select throws_ok(
  format($$ select public.set_encounter_complaints(%L, '[{"code": "SYS_FEVER"}]'::jsonb) $$, (select enc from f)),
  '23514', null, 'a closed visit''s complaints are not changed');
select tests.as_owner();

select * from finish();
rollback;
