-- Migration: 20261209200000_a_form_for_each_chronic_condition.sql
-- Description: Chronic disease gets a follow-up form per condition, and its
-- one combined form becomes the review every condition shares.
--
-- 20261203200000 gave Chronic disease a single form for diabetes,
-- hypertension, asthma/COPD, epilepsy and heart failure alike: a glucose and
-- an HbA1c, a foot check, adherence. An epileptic patient's review had
-- nowhere for a seizure count, a hypertensive one nowhere for a blood
-- pressure, and nothing in it could be reported condition by condition.
--
--   Chronic disease review    (the existing form, reshaped) the conditions
--                             on file, adherence, side effects, smoking and
--                             the next review: what every condition shares
--   Diabetes review           glucose, HbA1c, hypos, feet, eyes, urine
--   Hypertension review       blood pressure, symptoms of target-organ harm
--   Asthma / COPD review      symptom and reliever control, exacerbations,
--                             peak flow, inhaler technique, saturation
--   Epilepsy review           seizures since the last review, the last one,
--                             side effects, a rescue plan
--   Heart failure review      NYHA class, weight and its change, oedema,
--                             orthopnoea, fluid restriction
--
-- Every form is filled in by hand from the module page (a 'manual' rule):
-- none falls due on its own and none holds discharge. A patient with two
-- conditions has two forms filled, and the shared review once.
--
-- Data, not schema. A new form is added only when its code is free. The
-- combined form is reshaped only while it still holds exactly what
-- 20261203200000 gave it, so a change made in Settings is never
-- overwritten; nobody has filled it in, and a response keeps the fields it
-- was given either way.
--
-- DATABASE IMPACT
--   data   checkpoint_forms: 5 rows added; chronic_disease_follow_up
--          reshaped if unchanged
--   schema / RLS  no change

-- ---------------------------------------------------------------------------
-- 1. The review every condition shares
-- ---------------------------------------------------------------------------
update public.checkpoint_forms
   set name = 'Chronic disease review',
       description = 'What every long-term condition is reviewed for',
       sort_order = 320,
       fields = '[
         {"key": "conditions", "label": "Conditions", "type": "multi_choice",
          "required": true,
          "options": [
            {"code": "diabetes", "label": "Diabetes"},
            {"code": "hypertension", "label": "Hypertension"},
            {"code": "asthma_copd", "label": "Asthma / COPD"},
            {"code": "epilepsy", "label": "Epilepsy"},
            {"code": "heart_failure", "label": "Heart failure"},
            {"code": "other", "label": "Other"}
          ]},
         {"key": "adherence", "label": "Adherence", "type": "single_choice",
          "options": [
            {"code": "good", "label": "Good"},
            {"code": "partial", "label": "Partial"},
            {"code": "poor", "label": "Poor"}
          ]},
         {"key": "side_effects", "label": "Medication side effects", "type": "yes_no"},
         {"key": "smoking", "label": "Smoking", "type": "single_choice",
          "options": [
            {"code": "never", "label": "Never"},
            {"code": "former", "label": "Former"},
            {"code": "current", "label": "Current"}
          ]},
         {"key": "next_review", "label": "Next review", "type": "date", "allow_future": true}
       ]'::jsonb
 where code = 'chronic_disease_follow_up'
   and fields = '[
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
   ]'::jsonb;

-- ---------------------------------------------------------------------------
-- 2. A form per condition
-- ---------------------------------------------------------------------------
insert into public.checkpoint_forms
  (code, name, description, fields, triggers, required_for_discharge,
   active, sort_order, clinical_module)
values
  ('diabetes_review', 'Diabetes review',
   'Glycaemic control and the complications screen',
   '[
     {"key": "diabetes_type", "label": "Type", "type": "single_choice",
      "options": [
        {"code": "type1", "label": "Type 1"},
        {"code": "type2", "label": "Type 2"},
        {"code": "other", "label": "Other"}
      ]},
     {"key": "on_insulin", "label": "On insulin", "type": "yes_no"},
     {"key": "random_glucose", "label": "Random glucose", "type": "number", "unit": "mmol/L", "min": 0, "max": 50},
     {"key": "fasting_glucose", "label": "Fasting glucose", "type": "number", "unit": "mmol/L", "min": 0, "max": 50},
     {"key": "hba1c", "label": "HbA1c", "type": "number", "unit": "%", "min": 3, "max": 20},
     {"key": "hypos", "label": "Hypoglycaemia since the last review", "type": "yes_no"},
     {"key": "foot_exam", "label": "Foot examination", "type": "single_choice",
      "options": [
        {"code": "normal", "label": "Normal"},
        {"code": "at_risk", "label": "At risk (neuropathy or poor pulses)"},
        {"code": "ulcer", "label": "Ulcer"},
        {"code": "not_done", "label": "Not done"}
      ]},
     {"key": "eye_check_this_year", "label": "Eyes checked in the last year", "type": "yes_no"},
     {"key": "urine_protein", "label": "Urine protein", "type": "single_choice",
      "options": [
        {"code": "negative", "label": "Negative"},
        {"code": "trace", "label": "Trace"},
        {"code": "positive", "label": "Positive"},
        {"code": "not_done", "label": "Not done"}
      ]}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb, false, true, 321, 'chronic_disease'),

  ('hypertension_review', 'Hypertension review',
   'Blood pressure control and target-organ harm',
   '[
     {"key": "systolic", "label": "Systolic", "type": "integer", "unit": "mmHg", "min": 50, "max": 300, "required": true},
     {"key": "diastolic", "label": "Diastolic", "type": "integer", "unit": "mmHg", "min": 30, "max": 200, "required": true},
     {"key": "home_readings", "label": "Home or pharmacy readings brought", "type": "yes_no"},
     {"key": "target_organ_symptoms", "label": "Symptoms", "type": "multi_choice",
      "options": [
        {"code": "none", "label": "None"},
        {"code": "chest_pain", "label": "Chest pain"},
        {"code": "breathlessness", "label": "Breathlessness"},
        {"code": "headache_visual", "label": "Headache or visual change"},
        {"code": "weakness", "label": "Weakness or numbness"},
        {"code": "oedema", "label": "Swollen ankles"}
      ]},
     {"key": "urine_protein", "label": "Urine protein", "type": "single_choice",
      "options": [
        {"code": "negative", "label": "Negative"},
        {"code": "trace", "label": "Trace"},
        {"code": "positive", "label": "Positive"},
        {"code": "not_done", "label": "Not done"}
      ]}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb, false, true, 322, 'chronic_disease'),

  ('respiratory_review', 'Asthma / COPD review',
   'Symptom control, exacerbations and inhaler use',
   '[
     {"key": "condition", "label": "Condition", "type": "single_choice", "required": true,
      "options": [
        {"code": "asthma", "label": "Asthma"},
        {"code": "copd", "label": "COPD"}
      ]},
     {"key": "daytime_symptoms", "label": "Daytime symptoms", "type": "single_choice",
      "options": [
        {"code": "none", "label": "None"},
        {"code": "up_to_twice_weekly", "label": "Up to twice a week"},
        {"code": "more_than_twice_weekly", "label": "More than twice a week"},
        {"code": "daily", "label": "Daily"}
      ]},
     {"key": "night_waking", "label": "Woken at night by symptoms", "type": "yes_no"},
     {"key": "reliever_use", "label": "Reliever inhaler use", "type": "single_choice",
      "options": [
        {"code": "none", "label": "None"},
        {"code": "up_to_twice_weekly", "label": "Up to twice a week"},
        {"code": "more_than_twice_weekly", "label": "More than twice a week"},
        {"code": "daily", "label": "Daily"}
      ]},
     {"key": "exacerbations", "label": "Exacerbations since the last review", "type": "integer", "min": 0, "max": 50},
     {"key": "peak_flow", "label": "Peak flow", "type": "integer", "unit": "L/min", "min": 50, "max": 900},
     {"key": "spo2", "label": "Oxygen saturation", "type": "integer", "unit": "%", "min": 50, "max": 100},
     {"key": "inhaler_technique", "label": "Inhaler technique", "type": "single_choice",
      "options": [
        {"code": "good", "label": "Good"},
        {"code": "corrected", "label": "Needed correcting"},
        {"code": "not_checked", "label": "Not checked"}
      ]}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb, false, true, 323, 'chronic_disease'),

  ('epilepsy_review', 'Epilepsy review',
   'Seizure control and the treatment that keeps it',
   '[
     {"key": "seizures_since_last", "label": "Seizures since the last review", "type": "integer", "min": 0, "max": 1000, "required": true},
     {"key": "last_seizure", "label": "Last seizure", "type": "date"},
     {"key": "seizure_type", "label": "Seizure type", "type": "single_choice",
      "options": [
        {"code": "generalised", "label": "Generalised"},
        {"code": "focal", "label": "Focal"},
        {"code": "unknown", "label": "Unknown"}
      ]},
     {"key": "status_or_injury", "label": "Prolonged seizure or injury since the last review", "type": "yes_no"},
     {"key": "drug_side_effects", "label": "Side effects of the anti-seizure medicine", "type": "yes_no"},
     {"key": "rescue_plan", "label": "Rescue plan given to the family", "type": "yes_no"}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb, false, true, 324, 'chronic_disease'),

  ('heart_failure_review', 'Heart failure review',
   'Function, fluid and weight',
   '[
     {"key": "nyha_class", "label": "NYHA class", "type": "single_choice", "required": true,
      "options": [
        {"code": "class_1", "label": "I - no limitation"},
        {"code": "class_2", "label": "II - breathless on ordinary activity"},
        {"code": "class_3", "label": "III - breathless on less than ordinary activity"},
        {"code": "class_4", "label": "IV - breathless at rest"}
      ]},
     {"key": "weight_kg", "label": "Weight", "type": "number", "unit": "kg", "min": 2, "max": 300},
     {"key": "weight_change", "label": "Weight since the last review", "type": "single_choice",
      "options": [
        {"code": "stable", "label": "Stable"},
        {"code": "up_2kg", "label": "Up 2 kg or more"},
        {"code": "down_2kg", "label": "Down 2 kg or more"}
      ]},
     {"key": "oedema", "label": "Oedema", "type": "single_choice",
      "options": [
        {"code": "none", "label": "None"},
        {"code": "ankle", "label": "To the ankle"},
        {"code": "knee", "label": "To the knee"},
        {"code": "above_knee", "label": "Above the knee"}
      ]},
     {"key": "orthopnoea", "label": "Breathless lying flat", "type": "yes_no"},
     {"key": "fluid_restriction_kept", "label": "Fluid restriction kept", "type": "yes_no"}
   ]'::jsonb,
   '[{"event": "manual"}]'::jsonb, false, true, 325, 'chronic_disease')
on conflict (code) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if (select count(*) from public.checkpoint_forms
       where clinical_module = 'chronic_disease'
         and code in ('diabetes_review', 'hypertension_review', 'respiratory_review',
                      'epilepsy_review', 'heart_failure_review')) <> 5 then
    raise exception 'Expected a Chronic disease form for each of the five conditions.';
  end if;
end $$;
