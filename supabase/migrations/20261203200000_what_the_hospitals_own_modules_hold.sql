-- Migration: 20261203200000_what_the_hospitals_own_modules_hold.sql
-- Description: A starter note type and checkpoint form for each module the
-- hospital added (20261201200000), tagged with it so its page has something
-- to show.
--
-- A composed module's page lists the note types, checkpoint forms and order
-- sets tagged with it (20261125200000). Gynaecology, Wound care and Chronic
-- disease were created empty; the hospital's existing note types are
-- general (Progress Note, Nursing Note...) and a type belongs to one module,
-- so none of them could be tagged. These are new, and a starting point:
-- every one is edited, renamed or switched off in Settings like any other.
--
--   Gynaecology      Gynaecology Review        Gynaecological history
--   Wound care       Wound Review              Wound assessment
--   Chronic disease  Chronic Disease Review    Chronic disease follow-up
--
-- The forms are filled in by hand from the module page (a 'manual' rule):
-- none falls due on its own and none holds discharge.
--
-- Data, not schema. Each row is added only when its code is free, so a
-- change made in Settings since is never overwritten.
--
-- DATABASE IMPACT
--   data   clinical_note_types: 3 rows; checkpoint_forms: 3 rows
--   schema / RLS  no change

-- ---------------------------------------------------------------------------
-- 1. Note types
-- ---------------------------------------------------------------------------
insert into public.clinical_note_types
  (code, name, description, category, requires_cosign, is_sensitive,
   active, sort_order, sections, clinical_module)
values
  ('gynaeReview', 'Gynaecology Review',
   'A gynaecological consultation or ward review',
   'assessment', false, false, true, 300,
   '[
     {"key": "presentingComplaint", "title": "Presenting complaint"},
     {"key": "menstrualObstetricHistory", "title": "Menstrual & obstetric history",
      "hint": "LMP, cycle, gravida and para, previous deliveries and losses"},
     {"key": "contraception", "title": "Contraception"},
     {"key": "examination", "title": "Examination",
      "hint": "Abdominal; speculum and bimanual when done, with a chaperone"},
     {"key": "investigations", "title": "Investigations"},
     {"key": "assessmentPlan", "title": "Assessment & plan"}
   ]'::jsonb,
   'gynaecology'),
  ('woundReview', 'Wound Review',
   'A wound seen at a dressing change or ward round',
   'progress', false, false, true, 310,
   '[
     {"key": "site", "title": "Site"},
     {"key": "sizeDepth", "title": "Size & depth"},
     {"key": "woundBed", "title": "Wound bed",
      "hint": "Granulation, slough, necrosis, epithelialisation"},
     {"key": "exudate", "title": "Exudate"},
     {"key": "surroundingSkin", "title": "Surrounding skin",
      "hint": "Erythema, induration, maceration, tracking"},
     {"key": "dressingApplied", "title": "Dressing applied"},
     {"key": "plan", "title": "Plan"}
   ]'::jsonb,
   'wound_care'),
  ('chronicDiseaseReview', 'Chronic Disease Review',
   'Follow-up of a long-term condition',
   'progress', false, false, true, 320,
   '[
     {"key": "conditionsControl", "title": "Conditions & control"},
     {"key": "medicationAdherence", "title": "Medication & adherence"},
     {"key": "complicationsScreen", "title": "Complications screen",
      "hint": "Feet, eyes, kidneys, cardiovascular"},
     {"key": "lifestyle", "title": "Lifestyle"},
     {"key": "planNextReview", "title": "Plan & next review"}
   ]'::jsonb,
   'chronic_disease')
on conflict (code) do nothing;

-- ---------------------------------------------------------------------------
-- 2. Checkpoint forms, filled in by hand from the module page
-- ---------------------------------------------------------------------------
insert into public.checkpoint_forms
  (code, name, description, fields, triggers, required_for_discharge,
   active, sort_order, clinical_module)
values
  ('gynae_history', 'Gynaecological history',
   'The facts a gynaecology review starts from',
   '[
     {"key": "lmp", "label": "Last menstrual period", "type": "date"},
     {"key": "cycle_regular", "label": "Cycle regular", "type": "yes_no"},
     {"key": "gravida", "label": "Gravida", "type": "integer", "min": 0, "max": 30},
     {"key": "para", "label": "Para", "type": "integer", "min": 0, "max": 30},
     {"key": "contraception", "label": "Contraception", "type": "single_choice",
      "options": [
        {"code": "none", "label": "None"},
        {"code": "pill", "label": "Pill"},
        {"code": "injection", "label": "Injection"},
        {"code": "implant", "label": "Implant"},
        {"code": "iud", "label": "IUD"},
        {"code": "condom", "label": "Condom"},
        {"code": "other", "label": "Other"}
      ]},
     {"key": "pregnancy_test", "label": "Pregnancy test", "type": "single_choice",
      "options": [
        {"code": "not_done", "label": "Not done"},
        {"code": "negative", "label": "Negative"},
        {"code": "positive", "label": "Positive"}
      ]}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb,
   false, true, 300, 'gynaecology'),
  ('wound_assessment', 'Wound assessment',
   'A wound measured and described, so its course can be followed',
   '[
     {"key": "site", "label": "Site", "type": "text", "required": true},
     {"key": "length_cm", "label": "Length", "type": "number", "unit": "cm", "min": 0, "max": 100},
     {"key": "width_cm", "label": "Width", "type": "number", "unit": "cm", "min": 0, "max": 100},
     {"key": "depth_cm", "label": "Depth", "type": "number", "unit": "cm", "min": 0, "max": 30},
     {"key": "tissue", "label": "Tissue in the wound bed", "type": "multi_choice",
      "options": [
        {"code": "granulation", "label": "Granulation"},
        {"code": "slough", "label": "Slough"},
        {"code": "necrotic", "label": "Necrotic"},
        {"code": "epithelial", "label": "Epithelial"}
      ]},
     {"key": "exudate", "label": "Exudate", "type": "single_choice",
      "options": [
        {"code": "none", "label": "None"},
        {"code": "low", "label": "Low"},
        {"code": "moderate", "label": "Moderate"},
        {"code": "high", "label": "High"}
      ]},
     {"key": "infection_signs", "label": "Signs of infection", "type": "yes_no"},
     {"key": "dressing", "label": "Dressing used", "type": "text"},
     {"key": "next_dressing", "label": "Next dressing", "type": "date", "allow_future": true}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb,
   false, true, 310, 'wound_care'),
  ('chronic_disease_follow_up', 'Chronic disease follow-up',
   'Control, adherence and screening at each review',
   '[
     {"key": "conditions", "label": "Conditions", "type": "multi_choice",
      "options": [
        {"code": "diabetes", "label": "Diabetes"},
        {"code": "hypertension", "label": "Hypertension"},
        {"code": "asthma_copd", "label": "Asthma / COPD"},
        {"code": "epilepsy", "label": "Epilepsy"},
        {"code": "heart_failure", "label": "Heart failure"},
        {"code": "other", "label": "Other"}
      ]},
     {"key": "random_glucose", "label": "Random glucose", "type": "number", "unit": "mmol/L", "min": 0, "max": 50},
     {"key": "hba1c", "label": "HbA1c", "type": "number", "unit": "%", "min": 3, "max": 20},
     {"key": "adherence", "label": "Adherence", "type": "single_choice",
      "options": [
        {"code": "good", "label": "Good"},
        {"code": "partial", "label": "Partial"},
        {"code": "poor", "label": "Poor"}
      ]},
     {"key": "foot_exam_done", "label": "Foot examination done", "type": "yes_no"},
     {"key": "next_review", "label": "Next review", "type": "date", "allow_future": true}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb,
   false, true, 320, 'chronic_disease')
on conflict (code) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if (select count(*) from public.clinical_note_types
       where clinical_module in ('gynaecology', 'wound_care', 'chronic_disease')) < 3 then
    raise exception 'Expected a note type for each of the three modules.';
  end if;
  if (select count(*) from public.checkpoint_forms
       where clinical_module in ('gynaecology', 'wound_care', 'chronic_disease')) < 3 then
    raise exception 'Expected a checkpoint form for each of the three modules.';
  end if;
end $$;
