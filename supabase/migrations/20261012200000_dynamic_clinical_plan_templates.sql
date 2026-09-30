-- Migration: 20261012200000_dynamic_clinical_plan_templates.sql
-- Description: Dynamic Clinical Plan Templates and Order Sets with multi-tier sharing,
-- RLS enforcement, and realtime replication.

-- =============================================================================
-- 1. Table: public.clinical_plan_templates
-- =============================================================================

create table if not exists public.clinical_plan_templates (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  plan_type public.plan_type not null default 'custom',
  category text not null default 'General',
  clinical_module text,
  matching_diagnoses text[] not null default '{}',
  actions jsonb not null default '[]'::jsonb,
  is_system boolean not null default false,
  shared boolean not null default false,
  created_by uuid references auth.users(id) on delete set null,
  author_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint plan_templates_title_not_empty check (length(trim(title)) > 0)
);

comment on table public.clinical_plan_templates is
  'Reusable clinical plan templates and order sets for admissions, rapid workup, and protocols.';

comment on column public.clinical_plan_templates.is_system is
  'When true, template is a curated hospital standard managed by facility configuration.';

comment on column public.clinical_plan_templates.shared is
  'When true, a personal template is shared with colleagues across the facility.';

comment on column public.clinical_plan_templates.actions is
  'JSON array of staged order definitions (labs, imaging, medications, nursing, monitoring, etc.).';

-- =============================================================================
-- 2. Indexes
-- =============================================================================

create index if not exists idx_plan_templates_created_by on public.clinical_plan_templates (created_by);
create index if not exists idx_plan_templates_is_system on public.clinical_plan_templates (is_system) where is_system;
create index if not exists idx_plan_templates_shared on public.clinical_plan_templates (shared) where shared;
create index if not exists idx_plan_templates_plan_type on public.clinical_plan_templates (plan_type);
create index if not exists idx_plan_templates_diagnoses on public.clinical_plan_templates using gin (matching_diagnoses);
create index if not exists idx_plan_templates_actions on public.clinical_plan_templates using gin (actions);

-- =============================================================================
-- 3. Trigger: Server-managed stamping & author tracking
-- =============================================================================

create or replace function public.clinical_plan_templates_stamp()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := coalesce(auth.uid(), new.created_by);
    new.created_at := now();
  else
    new.created_by := old.created_by;
    new.created_at := old.created_at;
    new.is_system := old.is_system;
  end if;
  new.updated_at := now();
  if new.is_system then
    new.shared := false;
  end if;
  new.author_name := (
    select p.name from public.profiles p where p.id = new.created_by
  );
  return new;
end;
$$;

drop trigger if exists trg_clinical_plan_templates_stamp on public.clinical_plan_templates;
create trigger trg_clinical_plan_templates_stamp
  before insert or update on public.clinical_plan_templates
  for each row execute function public.clinical_plan_templates_stamp();

-- =============================================================================
-- 4. Row-Level Security (RLS)
-- =============================================================================

alter table public.clinical_plan_templates enable row level security;

-- Select: Author sees own, active clinicians see system and shared templates
drop policy if exists "plan_templates_select" on public.clinical_plan_templates;
create policy "plan_templates_select"
  on public.clinical_plan_templates
  for select
  to authenticated
  using (
    created_by = auth.uid()
    or ((is_system or shared) and public.is_active_user())
  );

-- Insert: Authors insert personal templates; facility admins insert system templates
drop policy if exists "plan_templates_insert" on public.clinical_plan_templates;
create policy "plan_templates_insert"
  on public.clinical_plan_templates
  for insert
  to authenticated
  with check (
    (not is_system and created_by = auth.uid())
    or (is_system and public.has_permission('configure_facility'))
  );

-- Update: Author updates own templates; facility admins update system templates
drop policy if exists "plan_templates_update" on public.clinical_plan_templates;
create policy "plan_templates_update"
  on public.clinical_plan_templates
  for update
  to authenticated
  using (
    (not is_system and created_by = auth.uid())
    or (is_system and public.has_permission('configure_facility'))
  )
  with check (
    (not is_system and created_by = auth.uid())
    or (is_system and public.has_permission('configure_facility'))
  );

-- Delete: Author deletes own templates; facility admins delete system templates
drop policy if exists "plan_templates_delete" on public.clinical_plan_templates;
create policy "plan_templates_delete"
  on public.clinical_plan_templates
  for delete
  to authenticated
  using (
    (not is_system and created_by = auth.uid())
    or (is_system and public.has_permission('configure_facility'))
  );

-- =============================================================================
-- 5. Realtime & Replica Identity
-- =============================================================================

alter table public.clinical_plan_templates replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'clinical_plan_templates'
  ) then
    alter publication supabase_realtime add table public.clinical_plan_templates;
  end if;
end $$;

-- =============================================================================
-- 6. Initial Seed Data (Hospital Standard Order Sets)
-- =============================================================================

insert into public.clinical_plan_templates (
  id,
  title,
  description,
  plan_type,
  category,
  matching_diagnoses,
  actions,
  is_system,
  shared
) values
(
  'a1111111-1111-1111-1111-111111111101',
  'Acute Appendicitis Bundle',
  'Comprehensive initial workup, hydration, antibiotics, and surgical consult.',
  'initialManagement',
  'General Surgery',
  array['appendicitis', 'acute appendicitis', 'right lower quadrant pain'],
  '[
    {"actionCategory": "laboratory", "title": "Pre-op Appendicitis Labs", "priority": "stat", "tests": ["CBC", "CRP", "RFT", "Electrolytes", "Coagulation Profile"]},
    {"actionCategory": "radiology", "title": "Abdomen CT", "priority": "urgent", "modality": "CT", "bodySite": "Abdomen & Pelvis", "clinicalIndication": "Rule out acute appendicitis", "contrast": true},
    {"actionCategory": "medication", "title": "Normal Saline Rehydration", "priority": "urgent", "orderType": "start", "medication": "IV Normal Saline 0.9%", "dose": "1000 mL", "route": "IV", "frequency": "125 mL/hr", "indication": "Rehydration"},
    {"actionCategory": "medication", "title": "Empiric Antibiotics", "priority": "urgent", "orderType": "start", "medication": "Ceftriaxone", "dose": "1g", "route": "IV", "frequency": "q24h", "indication": "Empiric coverage"},
    {"actionCategory": "medication", "title": "Metronidazole Coverage", "priority": "urgent", "orderType": "start", "medication": "Metronidazole", "dose": "500 mg", "route": "IV", "frequency": "q8h", "indication": "Anaerobic coverage"},
    {"actionCategory": "consultation", "title": "Urgent Surgery Consult", "priority": "urgent", "specialty": "general_surgery", "urgency": "urgent", "reason": "Surgical evaluation for appendectomy"}
  ]'::jsonb,
  true,
  false
),
(
  'a1111111-1111-1111-1111-111111111102',
  'Diabetic Ketoacidosis (DKA) Resuscitation',
  'Critical fluid replacement, regular insulin infusion, and hourly capillary monitoring.',
  'icuPlan',
  'Endocrine / Critical Care',
  array['dka', 'diabetic ketoacidosis', 'hyperglycemia', 'metabolic acidosis'],
  '[
    {"actionCategory": "laboratory", "title": "Serial DKA Panel", "priority": "stat", "tests": ["VBG", "Electrolytes", "Blood Glucose", "Serum Ketones", "RFT", "Urine Ketones"]},
    {"actionCategory": "medication", "title": "Resuscitation Saline", "priority": "stat", "orderType": "start", "medication": "IV Normal Saline 0.9%", "dose": "1000 mL", "route": "IV", "frequency": "STAT over 1 hr", "indication": "DKA resuscitation"},
    {"actionCategory": "medication", "title": "Regular Insulin Infusion", "priority": "stat", "orderType": "start", "medication": "Regular Insulin IV", "dose": "0.1 units/kg/hr", "route": "IV", "frequency": "continuous", "indication": "DKA management"},
    {"actionCategory": "monitoring", "title": "Hourly CBG Monitoring", "priority": "urgent", "parameter": "Capillary Blood Glucose (CBG)", "frequency": "q1h", "instructions": "Notify physician if glucose drops below 250 mg/dL or declines > 100 mg/dL/hr."},
    {"actionCategory": "monitoring", "title": "Strict Fluid Balance", "priority": "urgent", "parameter": "Strict Fluid Balance / Urine Output", "frequency": "q1h", "instructions": "Maintain hourly urine output > 0.5 mL/kg/h."}
  ]'::jsonb,
  true,
  false
),
(
  'a1111111-1111-1111-1111-111111111103',
  'Polytrauma Resuscitation Bundle',
  'Emergency trauma pan-workup, TXA, massive transfusion readiness, and spinal precautions.',
  'initialManagement',
  'Trauma / ER',
  array['trauma', 'polytrauma', 'gunshot wound', 'blast injury', 'motor vehicle collision', 'stab wound'],
  '[
    {"actionCategory": "laboratory", "title": "Trauma Emergency Bloods", "priority": "stat", "tests": ["CBC", "Crossmatch (4 units PRBC)", "PT/INR", "aPTT", "Fibrinogen", "VBG / Lactate"]},
    {"actionCategory": "radiology", "title": "Portable Trauma X-rays", "priority": "stat", "modality": "X-ray", "bodySite": "Chest & Pelvis (Portable)", "clinicalIndication": "Trauma survey rule out hemo/pneumothorax and pelvic fracture"},
    {"actionCategory": "radiology", "title": "eFAST Bedside Ultrasound", "priority": "stat", "modality": "Ultrasound", "bodySite": "eFAST (Abdomen & Thorax)", "clinicalIndication": "Free intraperitoneal or pericardial fluid"},
    {"actionCategory": "medication", "title": "Tranexamic Acid (TXA)", "priority": "stat", "orderType": "start", "medication": "Tranexamic Acid (TXA)", "dose": "1g", "route": "IV", "frequency": "STAT over 10 min", "indication": "Major hemorrhage trauma protocol"},
    {"actionCategory": "nursingInstruction", "title": "Spinal & Trauma Precautions", "priority": "stat", "instruction": "Strict cervical collar in situ, log roll only with 4 persons, keep warm (prevent hypothermia)."}
  ]'::jsonb,
  true,
  false
),
(
  'a1111111-1111-1111-1111-111111111104',
  'Surviving Sepsis 1-Hour Bundle',
  'Lactate measurement, blood cultures prior to broad-spectrum antibiotics, and 30 mL/kg crystalloid bolus.',
  'initialManagement',
  'Infectious Disease / Critical Care',
  array['sepsis', 'septic shock', 'severe sepsis', 'bacteremia'],
  '[
    {"actionCategory": "laboratory", "title": "Sepsis Workup", "priority": "stat", "tests": ["Lactate", "Blood Cultures x2 sets", "CBC", "CRP", "Urinalysis & Urine Culture"]},
    {"actionCategory": "medication", "title": "Empiric Broad Spectrum Antibiotics", "priority": "stat", "orderType": "start", "medication": "Ceftriaxone 2g IV + Metronidazole 500mg IV", "dose": "STAT", "route": "IV", "frequency": "STAT", "indication": "Sepsis empiric coverage within 1 hour"},
    {"actionCategory": "medication", "title": "Crystalloid Fluid Bolus", "priority": "stat", "orderType": "start", "medication": "Ringer''s Lactate", "dose": "30 mL/kg", "route": "IV", "frequency": "Rapid infusion", "indication": "Hypotension or lactate >= 4 mmol/L"},
    {"actionCategory": "monitoring", "title": "Frequent Vitals & MAP", "priority": "urgent", "parameter": "Blood Pressure & MAP", "frequency": "q15m", "instructions": "Target MAP >= 65 mmHg; notify physician if inotropes/vasopressors required."}
  ]'::jsonb,
  true,
  false
)
on conflict (id) do nothing;

notify pgrst, 'reload schema';
