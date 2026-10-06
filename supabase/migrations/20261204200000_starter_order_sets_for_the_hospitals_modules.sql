-- Migration: 20261204200000_starter_order_sets_for_the_hospitals_modules.sql
-- Description: Two starter order sets for each module the hospital added
-- (20261201200000), tagged with it: offered first in the plan form on a
-- chart that carries the module, and listed on its page.
--
--   gynaecology      Acute Gynaecology Assessment
--   gynaecology      Suspected Ectopic Pregnancy
--   wound_care       Daily Wound Care
--   wound_care       Infected Wound Work-up
--   chronic_disease  Diabetes Review
--   chronic_disease  Hypertension Review
--
-- What is in them: labs (by lab-catalogue code, so each resolves to its
-- catalogue test), ultrasound, monitoring, nursing instructions, a surgical
-- consult where a surgeon decides, and the next review. What is not:
-- medicines. A dose is the prescriber's, from the formulary, at the bedside;
-- an order set that pre-fills one is a dose nobody chose.
--
-- The actions were built with the app's own order classes and written with
-- OrderSetTemplate.actionsToTemplateJson, then read back through
-- ClinicalPlanTemplate.instantiateActions: every order parses.
--
-- Hospital standards (is_system), like the four already seeded; edited or
-- removed in Settings like any other. Each is added only when no order set
-- of the same module has its title, so re-running changes nothing.
--
-- DATABASE IMPACT
--   data   clinical_plan_templates: 6 rows
--   schema / RLS  no change

insert into public.clinical_plan_templates
  (title, description, plan_type, category, clinical_module, actions, is_system)
select v.title, v.description, v.plan_type, v.category, v.clinical_module,
       v.actions, true
  from (values
  ('Acute Gynaecology Assessment',
   'Pelvic pain or abnormal bleeding: pregnancy first, then the cause',
   'initialManagement'::public.plan_type, 'Gynaecology', 'gynaecology',
   $orders$[
  {
    "requestedBy": "Clinician",
    "priority": "urgent",
    "status": "requested",
    "actionCategory": "laboratory",
    "tests": [
      "UPT",
      "CBC",
      "UA",
      "ABORH"
    ],
    "testResults": {},
    "attachments": []
  },
  {
    "requestedBy": "Clinician",
    "priority": "urgent",
    "status": "requested",
    "actionCategory": "radiology",
    "modality": "Ultrasound",
    "bodySite": "Pelvis",
    "clinicalIndication": "Pelvic pain / abnormal bleeding",
    "contrast": false,
    "tests": [
      "Ultrasound Pelvis"
    ],
    "attachments": []
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "active",
    "actionCategory": "monitoring",
    "parameter": "Vital signs",
    "frequency": "4-hourly",
    "instructions": "Escalate a pulse over 110 or a systolic under 90."
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Pad count and estimated blood loss each shift"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "A female chaperone present for any pelvic examination"
  }
]$orders$::jsonb),
  ('Suspected Ectopic Pregnancy',
   'A positive test with pain or bleeding is treated as ectopic until shown otherwise',
   'initialManagement'::public.plan_type, 'Gynaecology', 'gynaecology',
   $orders$[
  {
    "requestedBy": "Clinician",
    "priority": "stat",
    "status": "requested",
    "actionCategory": "laboratory",
    "tests": [
      "BHCG",
      "CBC",
      "ABORH",
      "XM"
    ],
    "testResults": {},
    "attachments": []
  },
  {
    "requestedBy": "Clinician",
    "priority": "stat",
    "status": "requested",
    "actionCategory": "radiology",
    "modality": "Ultrasound",
    "bodySite": "Pelvis (transvaginal)",
    "clinicalIndication": "Locate the pregnancy; free fluid",
    "contrast": false,
    "tests": [
      "Ultrasound Pelvis (transvaginal)"
    ],
    "attachments": []
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "active",
    "actionCategory": "monitoring",
    "parameter": "Vital signs",
    "frequency": "Hourly",
    "instructions": "Call the surgeon on call at once for a rising pulse, falling blood pressure or worsening pain: rupture."
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Two large-bore IV cannulae; nil by mouth until reviewed"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "requested",
    "actionCategory": "consultation",
    "specialty": "General Surgery",
    "reason": "Possible ectopic pregnancy: review and theatre readiness",
    "urgency": "urgent"
  }
]$orders$::jsonb),
  ('Daily Wound Care',
   'Dressings on schedule, pain covered, every wound assessed the same way',
   'wardRoundPlan'::public.plan_type, 'Wound care', 'wound_care',
   $orders$[
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Dressing change daily, and whenever soaked or loose, with clean technique"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Give the prescribed analgesia 30 minutes before each dressing change"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "active",
    "actionCategory": "monitoring",
    "parameter": "Wound assessment",
    "frequency": "At each dressing change",
    "instructions": "On the Wound assessment form: size, bed, exudate, signs of infection."
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Elevate the limb when the wound is on a limb"
  }
]$orders$::jsonb),
  ('Infected Wound Work-up',
   'Culture before antibiotics, mark the spread, and a surgeon to judge debridement',
   'initialManagement'::public.plan_type, 'Wound care', 'wound_care',
   $orders$[
  {
    "requestedBy": "Clinician",
    "priority": "urgent",
    "status": "requested",
    "actionCategory": "laboratory",
    "tests": [
      "WSCS",
      "CBC",
      "CRP",
      "GLUC"
    ],
    "testResults": {},
    "attachments": []
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "active",
    "actionCategory": "monitoring",
    "parameter": "Temperature",
    "frequency": "4-hourly",
    "instructions": "Escalate over 38.5 °C, or with spreading redness."
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Mark the edge of the redness with a skin pen and date it"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "requested",
    "actionCategory": "consultation",
    "specialty": "General Surgery",
    "reason": "Infected wound: assessment for debridement",
    "urgency": "urgent"
  }
]$orders$::jsonb),
  ('Diabetes Review',
   'Control, kidneys, lipids and feet, with the next review booked',
   'followUpPlan'::public.plan_type, 'Chronic disease', 'chronic_disease',
   $orders$[
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "requested",
    "actionCategory": "laboratory",
    "tests": [
      "HBA1C",
      "RFT",
      "LIPID",
      "UA"
    ],
    "testResults": {},
    "attachments": []
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "active",
    "actionCategory": "monitoring",
    "parameter": "Blood pressure",
    "frequency": "Every visit"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Foot examination: pulses, monofilament sensation, ulcers"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Teach and check: recognising hypoglycaemia, foot care, sick-day rules"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "followUp",
    "followUpTitle": "Diabetes review in 3 months",
    "reminderNotes": "HbA1c, feet and blood pressure"
  }
]$orders$::jsonb),
  ('Hypertension Review',
   'Kidneys, electrolytes and lipids, a proper blood pressure, and the next review booked',
   'followUpPlan'::public.plan_type, 'Chronic disease', 'chronic_disease',
   $orders$[
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "requested",
    "actionCategory": "laboratory",
    "tests": [
      "RFT",
      "LYTES",
      "UA",
      "LIPID"
    ],
    "testResults": {},
    "attachments": []
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "active",
    "actionCategory": "monitoring",
    "parameter": "Blood pressure",
    "frequency": "Every visit",
    "instructions": "Seated after 5 minutes rest; both arms at the first visit."
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "nursingInstruction",
    "instruction": "Teach: salt reduction, taking medicines daily, warning symptoms"
  },
  {
    "requestedBy": "Clinician",
    "priority": "routine",
    "status": "ordered",
    "actionCategory": "followUp",
    "followUpTitle": "Hypertension review in 3 months",
    "reminderNotes": "Blood pressure and adherence"
  }
]$orders$::jsonb)
  ) as v(title, description, plan_type, category, clinical_module, actions)
 where not exists (
   select 1 from public.clinical_plan_templates t
    where t.clinical_module = v.clinical_module
      and lower(trim(t.title)) = lower(trim(v.title))
 );

do $$
begin
  if (select count(*) from public.clinical_plan_templates
       where clinical_module in ('gynaecology', 'wound_care', 'chronic_disease')) < 6 then
    raise exception 'Expected two order sets for each of the three modules.';
  end if;
end $$;
