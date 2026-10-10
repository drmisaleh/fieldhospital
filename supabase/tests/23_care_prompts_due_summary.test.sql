-- A due care prompt says since when, and a board asks what many visits owe
-- at once (20261230700000).
begin;
select plan(6);

select tests.create_role('tests_no_chart', array['edit_encounter']);

create temp table f as
  select tests.create_user('doctor') as doctor,
         tests.create_user('tests_no_chart') as outsider,
         tests.create_encounter(tests.create_patient()) as enc,
         tests.create_encounter(tests.create_patient()) as quiet;
grant select on f to authenticated;

update public.encounters set "timestamp" = now() - interval '3 hours'
 where id = (select enc from f);

insert into public.checkpoint_forms (code, name, fields, triggers, required_for_discharge)
values ('tests_arrival', 'ER arrival audit',
        '[{"key": "note", "label": "Note", "type": "text"}]',
        '[{"event": "arrival", "service_types": ["er"]}]', true),
       ('tests_optional', 'ER arrival extras',
        '[{"key": "note", "label": "Note", "type": "text"}]',
        '[{"event": "arrival", "service_types": ["er"]}]', false);
-- Only the first visit is an ER arrival.
update public.encounters set type = 'opd', is_admission_scheduled = true
 where id = (select quiet from f);

select tests.act_as((select doctor from f));
select is(
  (select due_since from public.checkpoint_forms_due((select enc from f))
    where form_code = 'tests_arrival'),
  (select "timestamp" from public.encounters where id = (select enc from f)),
  'an arrival prompt is due since the visit began');
select results_eq(
  $$ select to_fill, holding from public.checkpoint_forms_due_summary(
       array[(select enc from f), (select quiet from f)]) $$,
  $$ values (2, 1) $$,
  'two to fill in on the arrival, one holding discharge; nothing for the quiet visit');

select public.save_checkpoint_form_response(
  (select id from public.checkpoint_forms where code = 'tests_arrival'),
  (select enc from f), '{"note": "Done"}', true);
select results_eq(
  $$ select to_fill, holding from public.checkpoint_forms_due_summary(
       array[(select enc from f)]) $$,
  $$ values (1, 0) $$,
  'a signed prompt is no longer counted');
select is(
  (select due_since from public.checkpoint_forms_due_summary(array[(select enc from f)])),
  (select "timestamp" from public.encounters where id = (select enc from f)),
  'the summary is due since the oldest left');
select tests.as_owner();

select tests.act_as((select outsider from f));
select throws_ok(
  $$ select * from public.checkpoint_forms_due_summary(array[(select enc from f)]) $$,
  '42501', null, 'a reader without the chart is refused');
select tests.as_owner();

select tests.act_as_anon();
select throws_ok(
  $$ select * from public.checkpoint_forms_due_summary(array[gen_random_uuid()]) $$,
  '42501', null, 'anon may not call it');
select tests.as_owner();

select * from finish();
rollback;
