-- Phase 1 schema design: clinical documentation tables.

-- ---------------------------------------------------------------------------
-- clinical_entries
-- ---------------------------------------------------------------------------
-- DESIGN DEVIATION FROM 1:1 FIELD MAPPING: Firestore's ClinicalEntry has 8
-- mutually-exclusive typed payload fields (initialAssessment, fullHxEx,
-- diagnosis, consultation, planOrders, clinicalProgress, nurseProgress,
-- genericNote) where only the one matching `type` is ever populated. Rather
-- than 8 nullable JSONB columns, this uses a single `payload jsonb` column
-- tagged by `type` — the field_inventory.md doc flagged this as "a
-- reasonable simplification to consider," and it removes 7 always-null
-- columns per row for no loss of information (Phase 2's service layer picks
-- the right Dart payload type to deserialize based on `type`, same as today).
create table public.clinical_entries (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters (id),
  patient_id uuid not null references public.patients (id),
  type public.clinical_entry_type not null,
  author_id text not null,
  author_name text not null,
  author_role text not null,
  author_department text,
  created_at timestamptz not null default now(),
  updated_at timestamptz,
  version int not null default 1,
  previous_version_id uuid references public.clinical_entries (id),
  -- Recursive/self-nesting full-snapshot history (each entry embeds prior
  -- versions of itself) — not modeled as a real version table; kept as JSONB
  -- to match existing semantics exactly rather than redesigning versioning.
  edit_history jsonb not null default '[]'::jsonb,
  payload jsonb not null
);

create index clinical_entries_encounter_id_idx on public.clinical_entries (encounter_id);
create index clinical_entries_patient_id_idx on public.clinical_entries (patient_id);
create index clinical_entries_created_at_idx on public.clinical_entries (created_at);

-- ---------------------------------------------------------------------------
-- vitals
-- ---------------------------------------------------------------------------
create table public.vitals (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients (id),
  encounter_id uuid not null references public.encounters (id),
  "timestamp" timestamptz not null,
  updated_at timestamptz,
  blood_pressure text,
  heart_rate int,
  temperature numeric,
  weight numeric,
  respiratory_rate int,
  spo2 int,
  pain_level int,
  taken_by text,
  created_by text,
  respiratory_distress text,
  oxygen_source text,
  oxygen_flow_rate numeric,
  capillary_refill text,
  conscious_level text,
  blood_glucose_level numeric,
  blood_glucose_context public.blood_glucose_context,
  urine_output numeric
);

create index vitals_patient_id_idx on public.vitals (patient_id);
create index vitals_encounter_id_idx on public.vitals (encounter_id);

-- ---------------------------------------------------------------------------
-- anthropometrics
-- ---------------------------------------------------------------------------
create table public.anthropometrics (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients (id),
  encounter_id uuid references public.encounters (id), -- nullable: not all measurements are encounter-scoped
  "timestamp" timestamptz not null,
  height numeric,
  weight numeric,
  muac numeric,
  head_circumference numeric,
  waist_circumference numeric,
  hip_circumference numeric,
  skinfold_thickness numeric,
  notes text,
  recorded_by text
  -- bmi / bmiCategory / muacCategory / waistToHipRatio are computed getters
  -- in Dart, not persisted fields — intentionally no columns here.
);

create index anthropometrics_patient_id_idx on public.anthropometrics (patient_id);
create index anthropometrics_encounter_id_idx on public.anthropometrics (encounter_id);

-- ---------------------------------------------------------------------------
-- diagnoses
-- ---------------------------------------------------------------------------
create table public.diagnoses (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients (id),
  encounter_id uuid references public.encounters (id),
  -- Was a client-side filter (`.where((d) => d.scope == chronicProblem)`
  -- applied in Dart after fetch) — now a real WHERE-able column.
  scope public.diagnosis_scope not null,
  diagnosis_name text not null,
  icd10_code text,
  icd10_title text,
  snomed_code text,
  snomed_title text,
  body_system text,
  body_site text,
  laterality text,
  severity public.diagnosis_severity not null,
  certainty public.diagnosis_certainty not null,
  stage public.diagnosis_stage not null,
  status public.diagnosis_clinical_status not null,
  priority public.diagnosis_priority not null,
  onset_date date,
  resolution_date timestamptz,
  is_primary boolean not null default false,
  associated_symptoms text[] not null default '{}',
  associated_findings text[] not null default '{}',
  differential_diagnoses text[] not null default '{}',
  complications text[] not null default '{}',
  suspected_cause text,
  related_chronic_condition_id uuid references public.diagnoses (id),
  notes text,
  diagnosed_by_id text not null,
  diagnosed_by_name text not null,
  diagnosed_by_role text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  resolved_by_id text,
  resolved_by_name text,
  resolved_at timestamptz,
  -- Append-only audit trail: {eventId,timestamp,userId,userName,userRole?,
  -- action,fromStage?,toStage?,fromStatus?,toStatus?,note?}. JSONB is
  -- appropriate for an append-only log; not worth a separate table.
  history jsonb not null default '[]'::jsonb,
  -- Cross-references into the collapsed `actions` table / medication_orders.
  -- Kept as arrays (matches Firestore) rather than a join table for Phase 1;
  -- revisit if referential integrity on these becomes a real requirement.
  linked_lab_request_ids uuid[] not null default '{}',
  linked_radiology_request_ids uuid[] not null default '{}',
  linked_medication_order_ids uuid[] not null default '{}',
  linked_procedure_ids uuid[] not null default '{}',
  linked_consultation_ids uuid[] not null default '{}',
  linked_surgical_record_ids uuid[] not null default '{}',
  linked_clinical_entry_ids uuid[] not null default '{}'
);

create index diagnoses_patient_id_idx on public.diagnoses (patient_id);
create index diagnoses_encounter_id_idx on public.diagnoses (encounter_id);
create index diagnoses_patient_scope_idx on public.diagnoses (patient_id, scope);

-- ---------------------------------------------------------------------------
-- plans
-- ---------------------------------------------------------------------------
create table public.plans (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients (id),
  encounter_id uuid not null references public.encounters (id),
  title text not null,
  plan_type public.plan_type not null,
  summary text,
  created_by text not null,
  created_by_id text,
  author_role text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  status public.plan_status not null default 'active'
);

create index plans_patient_id_idx on public.plans (patient_id);
create index plans_encounter_id_idx on public.plans (encounter_id);
