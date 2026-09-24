-- Migration: 20260925100000_clinical_note_type_sections.sql
-- Description: Makes a note type's sections something an administrator sets
-- on the catalogue row, instead of a list frozen into the app.
--
-- 1. The layout of a note was code.
--
--    The composer carried, per note type, the ordered list of narrative
--    fields it shows and the heading each gets. Retitling "Assessment" to
--    "Impression", or giving an operative note the sections an operative
--    note has, meant a deployment. 20260923400000 made the type itself a
--    catalogue row; this gives the row its sections.
--
-- 2. The key is the identity, the title is the label.
--
--    Each section is {key, title, hint}. A note stores, versions and
--    provenance-tracks its text under the key; the canvas shows the title.
--    An administrator renaming a heading changes what every clinician sees
--    and moves no text. Keys are lowerCamelCase for the same reason type
--    codes are: the eight built-in shapes have typed payload classes whose
--    fields are named that way, and a built-in type's sections must name
--    those fields — a key the class does not have would be dropped on the
--    next save. The app enforces that; this migration seeds to it.
--
-- 3. Seeded once, then the administrator's.
--
--    The update only touches rows whose sections are still empty, so
--    re-running this file never undoes an edit made through the panel.
--
-- DATABASE IMPACT
--   column  clinical_note_types.sections   new; jsonb array, default []
--   data    clinical_note_types            14 seeded templates where empty
--   breaking  none; a client that does not read the column is unaffected

alter table public.clinical_note_types
  add column if not exists sections jsonb not null default '[]'::jsonb;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'clinical_note_types_sections_is_array'
  ) then
    alter table public.clinical_note_types
      add constraint clinical_note_types_sections_is_array
      check (jsonb_typeof(sections) = 'array');
  end if;
end $$;

comment on column public.clinical_note_types.sections is
  'Ordered [{key, title, hint}] the composer shows for this type. The key '
  'is what a note stores its text under and never changes; the title is the '
  'heading and may. For the eight built-in codes the keys must be fields of '
  'the type''s payload class.';

-- ---------------------------------------------------------------------------
-- Seed: the eight built-in shapes, exactly as the app listed them
-- ---------------------------------------------------------------------------

update public.clinical_note_types set sections = '[
  {"key": "chiefComplaint",        "title": "Chief Complaint"},
  {"key": "hpi",                   "title": "History of Present Illness"},
  {"key": "pastMedicalHistory",    "title": "Past Medical History"},
  {"key": "allergies",             "title": "Allergies"},
  {"key": "currentMedications",    "title": "Current Medications"},
  {"key": "initialImpression",     "title": "Initial Impression"},
  {"key": "differentialDiagnosis", "title": "Differential Diagnosis"}
]'::jsonb where code = 'initialAssessment' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "chiefComplaint",        "title": "Chief Complaint"},
  {"key": "hpi",                   "title": "History of Present Illness"},
  {"key": "pastMedicalHistory",    "title": "Past Medical History"},
  {"key": "familySocialHistory",   "title": "Family & Social History"},
  {"key": "allergies",             "title": "Allergies"},
  {"key": "currentMedications",    "title": "Current Medications"},
  {"key": "rosNarrative",          "title": "Review of Systems"},
  {"key": "physicalExamNarrative", "title": "Physical Examination"},
  {"key": "clinicalImpression",    "title": "Clinical Impression"},
  {"key": "differentialDiagnosis", "title": "Differential Diagnosis"},
  {"key": "assessmentAndPlan",     "title": "Assessment & Plan"}
]'::jsonb where code = 'fullHxEx' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "diagnosisName", "title": "Diagnosis"},
  {"key": "icd10Code",     "title": "ICD-10 Code"},
  {"key": "notes",         "title": "Notes"}
]'::jsonb where code = 'diagnosis' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "specialty",             "title": "Specialty"},
  {"key": "consultantName",        "title": "Consultant"},
  {"key": "reasonForConsultation", "title": "Reason for Consultation"},
  {"key": "assessment",            "title": "Assessment"},
  {"key": "recommendations",       "title": "Recommendations"},
  {"key": "followUpDetails",       "title": "Follow-up Details"}
]'::jsonb where code = 'consultation' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "nursingInstructions",      "title": "Nursing Instructions"},
  {"key": "followUpPlan",             "title": "Follow-up Plan"},
  {"key": "admissionDispositionPlan", "title": "Admission / Disposition Plan"}
]'::jsonb where code = 'planOrders' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "subjective",       "title": "Subjective"},
  {"key": "objective",        "title": "Objective"},
  {"key": "assessment",       "title": "Assessment"},
  {"key": "plan",             "title": "Plan"},
  {"key": "patientCondition", "title": "Patient Condition"}
]'::jsonb where code = 'clinicalProgress' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "shift",               "title": "Shift"},
  {"key": "nursingAssessment",   "title": "Nursing Assessment"},
  {"key": "interventions",       "title": "Interventions"},
  {"key": "vitalSignsSummary",   "title": "Vital Signs Summary"},
  {"key": "nursingPlanHandover", "title": "Nursing Plan / Handover"},
  {"key": "patientCondition",    "title": "Patient Condition"}
]'::jsonb where code = 'nurseProgress' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "title",   "title": "Title"},
  {"key": "content", "title": "Note"}
]'::jsonb where code = 'genericNote' and sections = '[]'::jsonb;

-- ---------------------------------------------------------------------------
-- Seed: the six further types, with the sections such a note has.
--
-- These document through the generic shape today, which holds a title and
-- a narrative, so the app shows them title and narrative until the free
-- payload lands. The templates are seeded now so that when it does, an
-- operative note is born with an operative note's sections.
-- ---------------------------------------------------------------------------

update public.clinical_note_types set sections = '[
  {"key": "indication",        "title": "Indication"},
  {"key": "consent",           "title": "Consent"},
  {"key": "procedure",         "title": "Procedure"},
  {"key": "findings",          "title": "Findings"},
  {"key": "complications",     "title": "Complications"},
  {"key": "postProcedurePlan", "title": "Post-procedure Plan"}
]'::jsonb where code = 'procedureNote' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "preoperativeDiagnosis",  "title": "Pre-operative Diagnosis"},
  {"key": "postoperativeDiagnosis", "title": "Post-operative Diagnosis"},
  {"key": "procedure",              "title": "Procedure"},
  {"key": "findings",               "title": "Findings"},
  {"key": "technique",              "title": "Technique"},
  {"key": "complications",          "title": "Complications"},
  {"key": "postoperativePlan",      "title": "Post-operative Plan"}
]'::jsonb where code = 'operativeNote' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "plannedProcedure", "title": "Planned Procedure"},
  {"key": "indication",       "title": "Indication"},
  {"key": "history",          "title": "History"},
  {"key": "examination",      "title": "Examination"},
  {"key": "anaestheticRisk",  "title": "Anaesthetic Risk"},
  {"key": "plan",             "title": "Plan"}
]'::jsonb where code = 'preoperativeNote' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "procedurePerformed", "title": "Procedure Performed"},
  {"key": "condition",          "title": "Condition"},
  {"key": "analgesia",          "title": "Analgesia"},
  {"key": "instructions",       "title": "Instructions"},
  {"key": "plan",               "title": "Plan"}
]'::jsonb where code = 'postoperativeNote' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "presentingComplaint",  "title": "Presenting Complaint"},
  {"key": "hospitalCourse",       "title": "Hospital Course"},
  {"key": "diagnoses",            "title": "Diagnoses"},
  {"key": "dischargeMedications", "title": "Medications on Discharge"},
  {"key": "followUp",             "title": "Follow-up"}
]'::jsonb where code = 'dischargeSummary' and sections = '[]'::jsonb;

update public.clinical_note_types set sections = '[
  {"key": "reasonForTransfer",   "title": "Reason for Transfer"},
  {"key": "conditionAtTransfer", "title": "Condition at Transfer"},
  {"key": "treatmentGiven",      "title": "Treatment Given"},
  {"key": "outstandingTasks",    "title": "Outstanding Tasks"}
]'::jsonb where code = 'transferNote' and sections = '[]'::jsonb;

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------

do $$
declare
  v_bad int;
begin
  select count(*) into v_bad
    from public.clinical_note_types
   where active and jsonb_array_length(sections) = 0;
  if v_bad > 0 then
    raise exception '% active note types have no sections', v_bad;
  end if;

  -- Every element carries a key and a title, and no key repeats in a type.
  select count(*) into v_bad
    from public.clinical_note_types t
   cross join lateral jsonb_array_elements(t.sections) s
   where s->>'key' is null or s->>'key' = ''
      or s->>'title' is null or s->>'title' = ''
      or s->>'key' !~ '^[a-z][A-Za-z0-9]*$';
  if v_bad > 0 then
    raise exception '% note type sections lack a key or title, or have a malformed key', v_bad;
  end if;

  select count(*) into v_bad
    from (
      select t.code, s->>'key' as key, count(*) as n
        from public.clinical_note_types t
       cross join lateral jsonb_array_elements(t.sections) s
       group by t.code, s->>'key'
      having count(*) > 1
    ) d;
  if v_bad > 0 then
    raise exception '% note types repeat a section key', v_bad;
  end if;
end $$;
