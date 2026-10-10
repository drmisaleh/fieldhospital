-- Migration: 20261231700000_a_trauma_assessment_is_a_note_type.sql
-- Description: The trauma assessment is a note type of its own, in the
-- order an injured patient is assessed.
--
-- 1. An injured patient's assessment was a medical history with a card
--    beside it.
--
--    The ER wrote the initial assessment for everyone: chief complaint,
--    history, past history, impression. For a trauma patient the order is
--    the other way round - the primary survey first, then the adjuncts,
--    the AMPLE history, the head-to-toe secondary survey - and the findings
--    that matter most (the survey, the injuries) lived on a card outside
--    the signed note.
--
-- 2. A catalogue type, not a ninth built-in shape.
--
--    The survey and the injuries are records of their own (primary_surveys,
--    20261231500000; injuries, 20261231600000), so the note holds
--    narrative and a snapshot of those records as the clinician inserted
--    them, plus their ids (primarySurveyIds, injuryIds). That is what a
--    catalogue type's free payload carries, and the administrator can
--    retitle its sections like any other. Its code is the key the app's
--    structured body is looked up by, and never changes.
--
-- 3. A signed trauma assessment is the visit's assessment.
--
--    encounter_assessment_signed (20261231600000), which decides when
--    taking off an injury needs a reason, counts it as it counts the
--    initial assessment.
--
-- DATABASE IMPACT
--   data   clinical_note_types: 'traumaAssessment' seeded, active, tagged
--          with the trauma module
--   func   encounter_assessment_signed   redefined (adds the trauma code)
--   breaking  none

insert into public.clinical_note_types
  (code, name, description, category, requires_cosign, is_sensitive,
   active, sort_order, sections, clinical_module)
values
  ('traumaAssessment', 'Trauma Assessment',
   'An injured patient''s assessment, in the order of the primary survey',
   'assessment', false, false, true, 15,
   '[
     {"key": "handover", "title": "Handover (MIST)",
      "hint": "Mechanism, injuries found, signs, treatment so far"},
     {"key": "primarySurvey", "title": "Primary survey"},
     {"key": "adjuncts", "title": "Adjuncts",
      "hint": "eFAST, chest and pelvis films, bloods, gas"},
     {"key": "ample", "title": "AMPLE history",
      "hint": "Allergies, medicines, past history, last meal, events"},
     {"key": "secondarySurvey", "title": "Secondary survey",
      "hint": "Head to toe, front and back"},
     {"key": "impression", "title": "Impression"},
     {"key": "plan", "title": "Plan"}
   ]'::jsonb,
   'trauma')
on conflict (code) do nothing;

create or replace function public.encounter_assessment_signed(p_encounter_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.clinical_entries c
     where c.encounter_id = p_encounter_id
       and c.type in ('initialAssessment', 'traumaAssessment')
       and c.status = 'signed');
$$;

revoke all on function public.encounter_assessment_signed(uuid) from public, anon;
grant execute on function public.encounter_assessment_signed(uuid) to authenticated;

do $$
begin
  if not exists (select 1 from public.clinical_note_types
                  where code = 'traumaAssessment' and clinical_module = 'trauma') then
    raise exception 'The trauma assessment note type was not seeded.';
  end if;
end $$;
