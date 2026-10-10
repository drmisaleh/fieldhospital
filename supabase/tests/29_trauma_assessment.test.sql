-- The trauma assessment is a catalogue note type, and once signed it is the
-- visit's assessment (20261231700000); the tertiary survey is a care prompt
-- on the trauma module (20261231800000).
begin;
select plan(4);

select ok(
  (select active and clinical_module = 'trauma' and triggers = '[{"event": "manual"}]'::jsonb
     from public.checkpoint_forms where code = 'tertiary_survey'),
  'the tertiary survey is a care prompt on the trauma module, started by hand');

select ok(
  (select active and clinical_module = 'trauma' and jsonb_array_length(sections) = 7
     from public.clinical_note_types where code = 'traumaAssessment'),
  'the trauma assessment is offered, on the trauma module, with its sections');

create temp table f as
  select tests.create_user('doctor') as doctor,
         tests.create_encounter(tests.create_patient()) as enc,
         gen_random_uuid() as a;
grant select on f to authenticated;

select is(public.encounter_assessment_signed((select enc from f)), false,
          'nothing signed yet');

alter table public.clinical_entries disable trigger user;
insert into public.clinical_entries (encounter_id, patient_id, type, author_id, author_name, author_role, payload,
                                     status, signed_at, signed_by_id)
select enc, (select patient_id from public.encounters where id = enc),
       'traumaAssessment', doctor::text, 'Test', 'doctor', '{}'::jsonb, 'signed', now(), doctor from f;
alter table public.clinical_entries enable trigger user;

select is(public.encounter_assessment_signed((select enc from f)), true,
          'a signed trauma assessment is the visit''s assessment');

select * from finish();
rollback;
