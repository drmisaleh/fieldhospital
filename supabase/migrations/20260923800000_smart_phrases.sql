-- Migration: 20260923800000_smart_phrases.sql
-- Description: Phase 3 of SmartTools clinical documentation system.
-- Persists system-curated and user-authored dot-phrases (.vitals, .soap, etc.)
-- with fine-grained RLS and dynamic realtime updates.

-- =============================================================================
-- 1. Table: public.smart_phrases
-- =============================================================================

create table if not exists public.smart_phrases (
  id uuid primary key default gen_random_uuid(),
  code text not null,
  title text not null,
  content text not null,
  category text not null default 'General',
  description text,
  is_system boolean not null default false,
  department text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.smart_phrases is
  'Reusable dot-phrases (.soap, .vitals, etc.) for clinical documentation with embedded tokens and picklists.';

comment on column public.smart_phrases.code is
  'The shortcut trigger keyword without leading dot (e.g. soap, vitals, burn).';

comment on column public.smart_phrases.is_system is
  'When true, phrase is globally curated for all hospital staff and cannot be modified by individual users.';

-- =============================================================================
-- 2. Indexes & Constraints
-- =============================================================================

-- System phrases must have unique codes across the entire installation
create unique index if not exists idx_smart_phrases_system_code
  on public.smart_phrases (lower(code))
  where is_system = true;

-- Clinicians can create custom phrases unique to their account
create unique index if not exists idx_smart_phrases_user_code
  on public.smart_phrases (lower(code), created_by)
  where is_system = false and created_by is not null;

create index if not exists idx_smart_phrases_created_by
  on public.smart_phrases (created_by);

create index if not exists idx_smart_phrases_category
  on public.smart_phrases (category);

-- =============================================================================
-- 3. Row-Level Security (RLS)
-- =============================================================================

alter table public.smart_phrases enable row level security;

-- Clinicians can read all system phrases and any phrases they personally authored
create policy "smart_phrases_select"
  on public.smart_phrases
  for select
  to authenticated
  using (is_system = true or created_by = auth.uid());

-- Clinicians can create their own personal non-system phrases
create policy "smart_phrases_insert"
  on public.smart_phrases
  for insert
  to authenticated
  with check (created_by = auth.uid() and is_system = false);

-- Clinicians can only edit their own personal non-system phrases
create policy "smart_phrases_update"
  on public.smart_phrases
  for update
  to authenticated
  using (created_by = auth.uid() and is_system = false)
  with check (created_by = auth.uid() and is_system = false);

-- Clinicians can only delete their own personal non-system phrases
create policy "smart_phrases_delete"
  on public.smart_phrases
  for delete
  to authenticated
  using (created_by = auth.uid() and is_system = false);

-- =============================================================================
-- 4. Seed Default System Phrases
-- =============================================================================

insert into public.smart_phrases (code, title, category, description, is_system, content)
values
  (
    'vitals',
    'Latest Vital Signs',
    'Vitals & Triage',
    'Pulls the most recently recorded vital signs for the patient',
    true,
    'Vitals recorded at @TIME@ (@DATE@):
@VITALS@'
  ),
  (
    'soap',
    'SOAP Progress Note',
    'General',
    'Standard Subjective, Objective, Assessment, Plan format',
    true,
    'SUBJECTIVE:
Patient is a @AGE@ @GENDER@ presenting with {acute|gradual|intermittent} symptoms.
Chief Complaint: @CHIEF_COMPLAINT@
History of Present Illness: {onset today|onset 2-3 days ago|chronic worsening}. Pain severity: {none (0/10)|mild (1-3/10)|moderate (4-6/10)|severe (7-10/10)}.
Allergies: @ALLERGIES@

OBJECTIVE:
Vitals: @VITALS@
Physical Exam: Patient is {alert and oriented|lethargic|confused|unresponsive}. Examination findings: {unremarkable|abnormal as documented below}.

ASSESSMENT:
Primary Impression: {trauma injury|acute surgical abdomen|wound infection|respiratory infection|dehydration|pain crisis}.
Triage Priority: @TRIAGE@

PLAN:
1. Resuscitation / Medication: {IV fluid resuscitation|PO analgesia|IV antibiotic therapy|wound debridement|splint immobilization}.
2. Diagnostics / Monitoring: {continuous monitoring|blood crossmatch sent|wound culture sent|observation on ward}.
3. Disposition: {discharge with prescriptions|admit to surgical ward|urgent OR transfer|transfer to intensive care}.'
  ),
  (
    'trauma',
    'ATLS Trauma Survey',
    'Trauma & Emergency',
    'Primary and secondary survey for acute trauma resuscitation',
    true,
    'ATLS PRIMARY & SECONDARY SURVEY:
A (Airway): {patent without obstruction|suctioned / oral airway placed|intubated with c-spine precautions|c-spine collar fitted}.
B (Breathing): {bilateral breath sounds clear and equal|tachypneic with accessory muscle use|diminished breath sounds on {left|right}|supplemental O2 administered} (RR: @RR@, SpO2: @SPO2@).
C (Circulation): {strong peripheral pulses|weak/thready pulses|active external bleeding controlled with pressure/tourniquet} (BP: @BP@, HR: @HR@).
D (Disability): GCS {15 (E4V5M6)|13-14 (mild)|9-12 (moderate)|<=8 (severe)}. Pupils {equal and reactive|sluggish|asymmetric/unilateral mydriasis}.
E (Exposure): Temp @TEMP@. {normothermic|active warming applied}. Secondary injury scan: {shrapnel wounds|blunt contusion|open fracture|penetrating laceration|burns}.'
  ),
  (
    'normexam',
    'Normal Physical Examination',
    'Assessment',
    'Standard comprehensive negative physical examination',
    true,
    'PHYSICAL EXAMINATION:
General: Well-nourished, @AGE@ @GENDER@, {in no acute distress|mild discomfort}, {alert and cooperative|calm}.
HEENT: Normocephalic, atraumatic. Pupils {equal, round, reactive to light}. Mucous membranes {moist|dry}.
Neck: Supple, non-tender. {no meningismus|no lymphadenopathy|trachea midline}.
Cardiovascular: Regular rate and rhythm. {normal S1/S2, no murmurs|tachycardic, no friction rub}. Peripheral pulses {2+ bilaterally|palpable}.
Pulmonary: Lungs clear to auscultation bilaterally. {no wheezes, rales, or rhonchi|symmetric chest expansion}.
Abdomen: {soft, non-tender, non-distended|no rebound or guarding|normoactive bowel sounds present}.
Extremities: {no deformities, edema, or cyanosis|full active range of motion}. Capillary refill {< 2 seconds|prolonged}.
Neurological: Alert and oriented x 3. Cranial nerves II-XII grossly intact. Sensation and motor strength symmetric in all four limbs.'
  ),
  (
    'burn',
    'Burn Injury Assessment',
    'Trauma & Emergency',
    'Burn TBSA, inhalation screening, and resuscitation protocol',
    true,
    'BURN ASSESSMENT:
TBSA Estimate: {< 10%|10-20%|20-30%|> 30%} total body surface area.
Depth: {superficial partial-thickness|deep partial-thickness|full-thickness}.
Mechanism: {flame/fire|scald/hot liquid|chemical|electrical|blast/flash}.
Inhalation Injury: {no evidence of airway compromise or soot|soot in nares/oropharynx - close airway monitoring indicated}.
Resuscitation: Parkland calculation initiated ({4 mL x kg x %TBSA}). First 8h volume: {titrated to urine output > 0.5 mL/kg/h}.
Local Care: {silver sulfadiazine dressing|sterile saline moist dressings|escharotomy evaluated}.'
  ),
  (
    'discharge',
    'Discharge Summary',
    'Discharge',
    'Standard inpatient/ward discharge summary and instructions',
    true,
    'FIELD HOSPITAL DISCHARGE SUMMARY:
Patient: @NAME@ (@AGE@ @GENDER@)
Discharge Date: @DATE@ at @TIME@
Discharge Status: {ambulatory, clinically stable|improved, tolerating oral intake|wound healing appropriately}.
Discharge Medications:
{Oral antibiotics regimen completed|Analgesic prescription provided|No new medications indicated}.
Wound Care & Instructions:
{Dressing change in 48 hours|Keep wound clean and dry|Suture removal scheduled in {5|7|10} days}.
Red Flag Warnings:
Patient instructed to return immediately if experiencing: high fever, progressive swelling, purulent discharge, or escalating pain.
Follow-up: {Return to Outpatient Clinic in 3 days|Community health team follow-up|No scheduled follow-up required}.'
  )
on conflict do nothing;

-- =============================================================================
-- 5. Realtime Publication
-- =============================================================================

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.smart_phrases;
  end if;
end;
$$;
