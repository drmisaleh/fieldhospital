-- Migration: 20261231800000_a_trauma_patient_has_a_tertiary_survey.sql
-- Description: The tertiary survey is a care prompt on the trauma module.
--
-- 1. Injuries are missed in the resuscitation bay.
--
--    The primary and secondary surveys are done fast, on a patient who may
--    be sedated, intubated or in pain elsewhere. The tertiary survey - the
--    head-to-toe examination repeated once the patient is stable, usually
--    within a day of admission, with every image reviewed - is where the
--    missed fracture and the second wound are found.
--
-- 2. A care prompt, started from the Trauma tab.
--
--    It is a checkpoint form (20261114100000) tagged with the trauma
--    module, so the admission's Trauma tab offers it and its responses are
--    kept, signed, amended and corrected like any other care prompt. It is
--    started by hand for now: the care prompt rules have no filter for a
--    module on the chart nor a delay after admission, and "due 24 h after
--    an admission with Trauma" waits on both (later.md).
--
-- DATABASE IMPACT
--   data   checkpoint_forms: 'tertiary_survey' seeded, active, manual,
--          on the trauma module, not required for discharge
--   breaking  none

insert into public.checkpoint_forms
  (code, name, description, fields, triggers, required_for_discharge,
   active, sort_order, clinical_module)
values
  ('tertiary_survey', 'Tertiary survey',
   'The head-to-toe examination repeated once the injured patient is stable, with every image reviewed, for injuries the first surveys missed',
   '[
     {"key": "reexamined", "label": "Head-to-toe examination repeated, front and back",
      "type": "yes_no", "required": true},
     {"key": "imaging_reviewed", "label": "All imaging reviewed", "type": "yes_no",
      "required": true},
     {"key": "new_injuries", "label": "New or missed injuries found", "type": "yes_no",
      "required": true},
     {"key": "new_injuries_detail", "label": "What was found, and where", "type": "text"},
     {"key": "tetanus", "label": "Tetanus", "type": "single_choice",
      "options": [
        {"code": "given", "label": "Given"},
        {"code": "not_needed", "label": "Not needed"},
        {"code": "outstanding", "label": "Still to give"}
      ]},
     {"key": "plan", "label": "Plan", "type": "text"}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb,
   false, true, 400, 'trauma')
on conflict (code) do nothing;

do $$
begin
  if not exists (select 1 from public.checkpoint_forms
                  where code = 'tertiary_survey' and clinical_module = 'trauma') then
    raise exception 'The tertiary survey was not seeded.';
  end if;
end $$;
