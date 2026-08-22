-- Phase 1 schema design: enum types.
--
-- Labels are spelled exactly as the corresponding Dart enum's `.name`
-- getter would serialize them (lowerCamelCase, case-sensitive), so Phase 2's
-- data service can pass `.name` straight through without a translation layer.
-- Source: lib/data/models/*.dart (grepped directly, not inferred).
--
-- Enums that only ever appear inside a JSONB payload (e.g. DiagnosisStatus /
-- ConsultationStatus inside clinical_entries' nested `diagnosis`/`consultation`
-- objects, ScheduleKind/CourseKind inside medication_orders.schedule/course)
-- are intentionally NOT created here — they stay as plain strings inside
-- JSONB, since they are never a real table column.

create extension if not exists pgcrypto;

create type public.gender as enum ('male', 'female', 'other');

create type public.service_type as enum ('opd', 'er', 'admission');

create type public.discharge_type as enum (
  'dischargeHome',
  'referToHospital',
  'scheduleOpd',
  'scheduledAdmission',
  'proceededToAdmission'
);

create type public.er_triage_level as enum (
  'nonUrgent',
  'urgent',
  'immediate',
  'expectant',
  'deceased'
);

create type public.clinical_entry_type as enum (
  'initialAssessment',
  'fullHxEx',
  'diagnosis',
  'consultation',
  'planOrders',
  'clinicalProgress',
  'nurseProgress',
  'genericNote'
);

create type public.diagnosis_scope as enum ('encounter', 'chronicProblem');

create type public.diagnosis_severity as enum ('mild', 'moderate', 'severe', 'critical');

create type public.diagnosis_certainty as enum ('suspected', 'probable', 'confirmed');

create type public.diagnosis_stage as enum (
  'working',
  'differential',
  'confirmed',
  'chronicCondition',
  'complication',
  'discharge',
  'finalDiagnosis',
  'ruledOut'
);

create type public.diagnosis_clinical_status as enum (
  'active',
  'improving',
  'resolved',
  'cancelled',
  'ruledOut'
);

create type public.diagnosis_priority as enum ('primary', 'secondary');

create type public.plan_type as enum (
  'initialManagement',
  'consultantPlan',
  'wardRoundPlan',
  'icuPlan',
  'postOpPlan',
  'dischargePlan',
  'followUpPlan',
  'custom'
);

create type public.plan_status as enum ('active', 'draft', 'completed', 'revised', 'cancelled');

create type public.medication_schedule_type as enum ('scheduled', 'prn', 'stat', 'continuous');

-- Shared by medication_orders.priority and actions.priority (both derive
-- from the same ClinicalAction/ActionPriority family in Dart).
create type public.action_priority as enum ('routine', 'urgent', 'stat', 'emergency');

create type public.medication_order_status as enum (
  'draft', 'active', 'onHold', 'discontinued', 'completed', 'cancelled'
);

create type public.administration_status as enum (
  'scheduled', 'given', 'missed', 'delayed', 'held', 'refused', 'notAvailable'
);

create type public.dose_occurrence_status as enum (
  'scheduled', 'due', 'administered', 'held', 'refused', 'omitted',
  'notGiven', 'cancelled', 'expired'
);

create type public.medication_order_action_type as enum (
  'start', 'adjust', 'hold', 'resume', 'stop', 'autoComplete', 'prnOverride'
);

create type public.fluid_direction as enum ('input', 'output');

create type public.fluid_category as enum (
  'oral', 'ivFluid', 'bloodProduct', 'enteralFeeding', 'parenteralNutrition',
  'medicationFluid', 'urine', 'nasogastric', 'drain', 'stoma', 'vomitus',
  'stool', 'other'
);

create type public.fluid_record_status as enum ('active', 'cancelled', 'amended');

create type public.user_role as enum ('admin', 'doctor', 'nurse', 'xrayTech', 'labTech');

create type public.blood_glucose_context as enum (
  'fasting', 'preMeal', 'postMeal', 'random', 'bedtime', 'other'
);

-- The 12-way ActionCategory collapse target (see docs/supabase_migration/field_inventory.md).
create type public.action_category as enum (
  'laboratory', 'radiology', 'medication', 'procedure', 'bedsideIntervention',
  'consultation', 'surgery', 'monitoring', 'nursingInstruction', 'followUp',
  'referral', 'disposition'
);

-- actions.status and medication_orders.status use a shared *closed* set only
-- for medication (medication_order_status above). For the other 11
-- ActionCategory kinds, status vocabulary is category-specific and
-- historically free-text in Firestore (see field_inventory.md) — kept as
-- `text` on the actions table rather than a native enum, so a new category
-- vocabulary doesn't require a migration to add. Revisit if/when the app
-- settles on one shared status vocabulary across categories.
