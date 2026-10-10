-- What may happen to a care prompt response (20261230600000): a save based
-- on an older version is refused, an amendment says why, a waiver releases
-- the hold, a closed visit finishes only what it owed, an error is marked,
-- the catalogue guard sees every answer, and a confidential episode stays
-- sealed.
begin;
select plan(20);

select tests.create_role('tests_prompt_builder', array['manage_checkpoint_forms']);

create temp table f as
  select tests.create_user('doctor') as doctor,
         tests.create_user('tests_prompt_builder') as builder,
         tests.create_encounter(tests.create_patient()) as enc,
         tests.create_encounter(tests.create_patient()) as waived,
         tests.create_encounter(tests.create_patient()) as died;
grant select on f to authenticated;

insert into public.checkpoint_forms (code, name, fields, triggers, required_for_discharge)
values ('tests_arrival', 'ER arrival audit',
        '[{"key": "note", "label": "Note", "type": "text", "required": true},
          {"key": "gcs", "label": "GCS", "type": "integer"}]',
        '[{"event": "arrival", "service_types": ["er"]}]', true);

create temp table r (id uuid, at timestamptz);
grant select, insert, update, delete on r to authenticated;

select tests.act_as((select doctor from f));

-- A first save; then one that has not seen it is refused.
-- The row is read in a statement of its own: the one that creates it
-- cannot see it.
insert into r (id)
  select public.save_checkpoint_form_response(
           (select id from public.checkpoint_forms where code = 'tests_arrival'),
           (select enc from f), '{"note": "Arrived by ambulance"}');
update r set at = (select updated_at from public.checkpoint_form_responses
                    where id = r.id);
select isnt((select id from r), null, 'a first draft is saved');
select throws_ok(
  $$ select public.save_checkpoint_form_response(
       (select id from public.checkpoint_forms where code = 'tests_arrival'),
       (select enc from f), '{"note": "Walked in"}') $$,
  '40001', null, 'a save that has not seen the draft is refused');
select lives_ok(
  $$ select public.save_checkpoint_form_response(
       (select id from public.checkpoint_forms where code = 'tests_arrival'),
       (select enc from f), '{"note": "Arrived by ambulance", "gcs": 14}', true,
       p_based_on => (select at from r)) $$,
  'a save based on the latest version signs it');

delete from r;
insert into r select id, updated_at from public.checkpoint_form_responses
  where encounter_id = (select enc from f);

select throws_ok(
  $$ select public.save_checkpoint_form_response(
       (select id from public.checkpoint_forms where code = 'tests_arrival'),
       (select enc from f), '{"note": "Arrived by ambulance", "gcs": 13}', true,
       p_based_on => (select at from r)) $$,
  '22023', 'Say why the care prompt is amended.', 'an amendment says why');
select lives_ok(
  $$ select public.save_checkpoint_form_response(
       (select id from public.checkpoint_forms where code = 'tests_arrival'),
       (select enc from f), '{"note": "Arrived by ambulance", "gcs": 13}', true,
       p_based_on => (select at from r), p_reason => 'GCS miscounted') $$,
  'with a reason it is amended');
select is(
  (select history -> 0 ->> 'replaced_reason'
     from public.checkpoint_form_responses where id = (select id from r)),
  'GCS miscounted', 'the replaced version keeps why it was replaced');
select is(
  (select history -> 0 -> 'form_snapshot' ->> 'name'
     from public.checkpoint_form_responses where id = (select id from r)),
  'ER arrival audit', 'and the form as it was asked');

delete from r;
insert into r select id, updated_at from public.checkpoint_form_responses
  where encounter_id = (select enc from f);
select public.save_checkpoint_form_response(
  (select id from public.checkpoint_forms where code = 'tests_arrival'),
  (select enc from f), '{"note": "Arrived by ambulance", "gcs": 13}', true,
  p_based_on => (select at from r), p_reason => 'Signed again');
select is(
  (select jsonb_array_length(history)
     from public.checkpoint_form_responses where id = (select id from r)),
  1, 'signing again with nothing changed records nothing');

-- Not applicable releases the hold.
select throws_ok(
  $$ select public.waive_checkpoint_form(
       (select id from public.checkpoint_forms where code = 'tests_arrival'),
       (select waived from f), ' ') $$,
  '22023', 'Say why the care prompt does not apply.', 'a waiver says why');
select lives_ok(
  $$ select public.waive_checkpoint_form(
       (select id from public.checkpoint_forms where code = 'tests_arrival'),
       (select waived from f), 'Transferred straight to theatre') $$,
  'a due prompt is marked not applicable');
select tests.as_owner();
select set_config('request.jwt.claims', json_build_object('sub', (select doctor from f))::text, true);
select lives_ok(
  $$ select tests.discharge((select waived from f), 'dischargeHome') $$,
  'a prompt marked not applicable does not hold discharge');

-- A death leaves the prompt open; the closed visit finishes it, late, and
-- takes nothing new.
select tests.discharge((select died from f), 'deceased');
insert into public.checkpoint_forms (code, name, fields, triggers, required_for_discharge)
values ('tests_later', 'Added after the death',
        '[{"key": "note", "label": "Note", "type": "text"}]',
        '[{"event": "arrival", "service_types": ["er"]}]', true);
select tests.act_as((select doctor from f));
select is(
  (select count(*)::int from public.checkpoint_forms_due((select died from f))),
  1, 'a closed visit owes what it owed at discharge, not a prompt added since');
select lives_ok(
  $$ select public.save_checkpoint_form_response(
       (select id from public.checkpoint_forms where code = 'tests_arrival'),
       (select died from f), '{"note": "Arrested on arrival"}', true) $$,
  'what a closed visit still owed is finished');
select ok(
  (select after_close from public.checkpoint_form_responses
    where encounter_id = (select died from f)),
  'and marked as finished after the visit closed');
select throws_ok(
  $$ select public.save_checkpoint_form_response(
       (select id from public.checkpoint_forms where code = 'tests_later'),
       (select died from f), '{"note": "Too late"}', true) $$,
  '23514', null, 'a closed visit takes no new prompt');

delete from r;
insert into r select id, updated_at from public.checkpoint_form_responses
  where encounter_id = (select died from f);
select throws_ok(
  $$ select public.save_checkpoint_form_response(
       (select id from public.checkpoint_forms where code = 'tests_arrival'),
       (select died from f), '{"note": "Changed"}', true,
       p_based_on => (select at from r), p_reason => 'Second thoughts') $$,
  '23514', null, 'nor is a finished one amended once closed');
select lives_ok(
  $$ select public.mark_checkpoint_form_response_in_error(
       (select id from r), 'Filed on the wrong patient', (select at from r)) $$,
  'but one filed in error is marked so');
select is(
  (select response_status from public.checkpoint_forms_due((select died from f))),
  'entered_in_error', 'and the prompt is owed again');
select tests.as_owner();

-- The catalogue guard sees answers its editor may not read.
select tests.act_as((select builder from f));
select throws_ok(
  $$ update public.checkpoint_forms
        set fields = '[{"key": "note", "label": "Note", "type": "text", "required": true}]'
      where code = 'tests_arrival' $$,
  '22023', null, 'an answered field is not removed by an editor without the chart');
select tests.as_owner();

-- A confidential episode is sealed from a doctor without read_mhpss_note.
create temp table m as
  select gen_random_uuid() as id,
         (select patient_id from public.encounters where id = (select enc from f)) as patient;
grant select on m to authenticated;
insert into public.mhpss_episodes (id, patient_id, opened_encounter_id, is_confidential)
  select id, patient, (select enc from f), true from m;
insert into public.checkpoint_forms (code, name, fields, triggers)
values ('tests_mhpss', 'MHPSS intake',
        '[{"key": "note", "label": "Note", "type": "text"}]',
        '[{"event": "pathway_started", "pathway_kinds": ["mhpss"]}]');
select tests.act_as((select doctor from f));
select is(
  (select count(*)::int from public.checkpoint_forms_due((select enc from f)) d
    where d.form_code = 'tests_mhpss'),
  0, 'a prompt on a confidential episode is not listed for a reader without the seal');
select tests.as_owner();

select * from finish();
rollback;
