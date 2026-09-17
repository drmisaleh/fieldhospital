-- Migration: 20260918000000_lab_catalog_and_results.sql
-- Description: Normalized laboratory catalog (lab_tests, lab_test_components)
--              and atomic patient laboratory results (lab_results) with
--              active/send-out tracking, reference ranges, and auto-flagging.

-- ============================================================================
-- 1. Enums
-- ============================================================================

do $$ begin
  if not exists (select 1 from pg_type where typname = 'lab_processing_type') then
    create type public.lab_processing_type as enum ('in_house', 'send_out', 'point_of_care');
  end if;
end $$;

do $$ begin
  if not exists (select 1 from pg_type where typname = 'lab_result_flag') then
    create type public.lab_result_flag as enum (
      'normal',
      'low',
      'high',
      'critical_low',
      'critical_high',
      'abnormal'
    );
  end if;
end $$;

-- ============================================================================
-- 2. Orderable Catalog: lab_tests
-- ============================================================================

create table if not exists public.lab_tests (
  id                  uuid primary key default gen_random_uuid(),
  code                text not null,
  name                text not null,
  category            text not null,
  subcategory         text,
  specimen_type       text not null default 'Blood (EDTA)',
  is_active           boolean not null default true,
  processing_location public.lab_processing_type not null default 'in_house',
  send_out_facility   text,
  turnaround_hours    int default 2,
  is_panel            boolean not null default false,
  sort_order          int not null default 0,
  instructions        text,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),

  constraint lab_tests_code_unique unique (code),
  constraint lab_tests_name_check check (length(trim(name)) > 0)
);

create index if not exists lab_tests_category_idx on public.lab_tests (category, subcategory);
create index if not exists lab_tests_active_idx on public.lab_tests (is_active) where is_active = true;

-- ============================================================================
-- 3. Analytes & Normal Ranges: lab_test_components
-- ============================================================================

create table if not exists public.lab_test_components (
  id                  uuid primary key default gen_random_uuid(),
  lab_test_id         uuid not null references public.lab_tests (id) on delete cascade,
  code                text not null,
  name                text not null,
  unit                text,
  ref_range_low       numeric,
  ref_range_high      numeric,
  ref_range_text      text,
  ref_male_low        numeric,
  ref_male_high       numeric,
  ref_female_low      numeric,
  ref_female_high     numeric,
  critical_low        numeric,
  critical_high       numeric,
  result_type         text not null default 'numeric',
  options             text[] default null,
  decimal_places      int not null default 1,
  sort_order          int not null default 0,
  is_required         boolean not null default true,
  created_at          timestamptz not null default now(),

  constraint lab_components_unique_code unique (lab_test_id, code)
);

create index if not exists lab_components_test_idx on public.lab_test_components (lab_test_id, sort_order);

-- ============================================================================
-- 4. Result Values: lab_results
-- ============================================================================

create table if not exists public.lab_results (
  id                  uuid primary key default gen_random_uuid(),
  action_id           uuid not null references public.actions (id) on delete cascade,
  patient_id          uuid not null references public.patients (id) on delete cascade,
  encounter_id        uuid not null references public.encounters (id) on delete cascade,
  component_id        uuid references public.lab_test_components (id),
  component_code      text not null,
  component_name      text not null,
  unit                text,
  numeric_value       numeric,
  text_value          text not null,
  ref_range_low       numeric,
  ref_range_high      numeric,
  ref_range_text      text,
  flag                public.lab_result_flag not null default 'normal',
  technician_notes    text,
  status              text not null default 'final',
  reported_by         uuid references public.profiles (id),
  reported_at         timestamptz not null default now(),
  created_at          timestamptz not null default now()
);

create index if not exists lab_results_patient_trend_idx 
  on public.lab_results (patient_id, component_code, reported_at desc);

create index if not exists lab_results_action_idx 
  on public.lab_results (action_id);

create index if not exists lab_results_flag_idx 
  on public.lab_results (flag) where flag in ('critical_low', 'critical_high');

-- ============================================================================
-- 5. Auto-flagging Trigger
-- ============================================================================

create or replace function public.evaluate_lab_flag()
returns trigger language plpgsql as $$
begin
  if new.numeric_value is not null then
    if new.critical_low is not null and new.numeric_value <= new.critical_low then
      new.flag := 'critical_low';
    elsif new.critical_high is not null and new.numeric_value >= new.critical_high then
      new.flag := 'critical_high';
    elsif new.ref_range_low is not null and new.numeric_value < new.ref_range_low then
      new.flag := 'low';
    elsif new.ref_range_high is not null and new.numeric_value > new.ref_range_high then
      new.flag := 'high';
    else
      new.flag := 'normal';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_eval_lab_flag on public.lab_results;
create trigger trg_eval_lab_flag
  before insert or update on public.lab_results
  for each row execute function public.evaluate_lab_flag();

-- ============================================================================
-- 6. Row Level Security (RLS)
-- ============================================================================

alter table public.lab_tests enable row level security;
alter table public.lab_test_components enable row level security;
alter table public.lab_results enable row level security;

-- Read policies
drop policy if exists lab_tests_read on public.lab_tests;
create policy lab_tests_read on public.lab_tests
  for select using (public.is_active_user());

drop policy if exists lab_components_read on public.lab_test_components;
create policy lab_components_read on public.lab_test_components
  for select using (public.is_active_user());

drop policy if exists lab_results_read on public.lab_results;
create policy lab_results_read on public.lab_results
  for select using (public.is_active_user());

-- Modify catalog
drop policy if exists lab_tests_admin on public.lab_tests;
create policy lab_tests_admin on public.lab_tests
  for all using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

drop policy if exists lab_components_admin on public.lab_test_components;
create policy lab_components_admin on public.lab_test_components
  for all using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

-- Modify results: Lab technicians, doctors, or administrators
drop policy if exists lab_results_write on public.lab_results;
create policy lab_results_write on public.lab_results
  for all using (
    public.has_permission('enter_lab_results') 
    or public.has_permission('configure_facility')
  )
  with check (
    public.has_permission('enter_lab_results') 
    or public.has_permission('configure_facility')
  );

-- ============================================================================
-- 7. Realtime Publication
-- ============================================================================

do $$ begin
  alter publication supabase_realtime add table public.lab_tests;
exception when others then null;
end $$;

do $$ begin
  alter publication supabase_realtime add table public.lab_test_components;
exception when others then null;
end $$;

do $$ begin
  alter publication supabase_realtime add table public.lab_results;
exception when others then null;
end $$;

-- ============================================================================
-- 8. Seed Data: Hematology, Electrolytes, Chemistry, and Send-Outs
-- ============================================================================

-- CBC
insert into public.lab_tests (
  code, name, category, subcategory, specimen_type, 
  is_active, processing_location, is_panel, sort_order
) values (
  'CBC', 'Complete Blood Count (CBC)', 'Hematology', 'CBC', 
  'EDTA Whole Blood', true, 'in_house', true, 10
) on conflict (code) do nothing;

do $$
declare
  v_cbc_id uuid;
begin
  select id into v_cbc_id from public.lab_tests where code = 'CBC';
  if v_cbc_id is not null then
    insert into public.lab_test_components (
      lab_test_id, code, name, unit, 
      ref_range_low, ref_range_high, 
      ref_male_low, ref_male_high, 
      ref_female_low, ref_female_high, 
      critical_low, critical_high, 
      decimal_places, sort_order
    ) values
      (v_cbc_id, 'hb',   'Hemoglobin (Hb)',         'g/dL',   12.0, 17.5, 13.5, 17.5, 12.0, 15.5, 7.0,  20.0, 1, 1),
      (v_cbc_id, 'wbc',  'White Blood Cells (WBC)', '10³/µL', 4.5,  11.0, 4.5,  11.0, 4.5,  11.0, 2.0,  30.0, 1, 2),
      (v_cbc_id, 'rbc',  'Red Blood Cells (RBC)',   '10⁶/µL', 4.2,  5.9,  4.7,  6.1,  4.2,  5.4,  null, null, 2, 3),
      (v_cbc_id, 'hct',  'Hematocrit (Hct)',        '%',      37.0, 52.0, 42.0, 52.0, 37.0, 47.0, 20.0, 60.0, 1, 4),
      (v_cbc_id, 'plt',  'Platelets (PLT)',         '10³/µL', 150,  450,  150,  450,  150,  450,  50,   1000, 0, 5),
      (v_cbc_id, 'mcv',  'Mean Corpuscular Vol',    'fL',     80.0, 100.0,80.0, 100.0,80.0, 100.0,null, null, 1, 6)
    on conflict (lab_test_id, code) do nothing;
  end if;
end $$;

-- Electrolytes Panel
insert into public.lab_tests (
  code, name, category, subcategory, specimen_type, 
  is_active, processing_location, is_panel, sort_order
) values (
  'LYTES', 'Electrolytes Panel', 'Electrolytes', 'Electrolytes', 
  'Serum / Plasma (Heparin)', true, 'in_house', true, 20
) on conflict (code) do nothing;

do $$
declare
  v_lytes_id uuid;
begin
  select id into v_lytes_id from public.lab_tests where code = 'LYTES';
  if v_lytes_id is not null then
    insert into public.lab_test_components (
      lab_test_id, code, name, unit, 
      ref_range_low, ref_range_high, 
      critical_low, critical_high, 
      decimal_places, sort_order
    ) values
      (v_lytes_id, 'na',   'Sodium (Na+)',        'mmol/L', 135.0, 145.0, 120.0, 160.0, 1, 1),
      (v_lytes_id, 'k',    'Potassium (K+)',      'mmol/L', 3.5,   5.0,   2.8,   6.2,   2, 2),
      (v_lytes_id, 'cl',   'Chloride (Cl-)',      'mmol/L', 96.0,  106.0, 80.0,  125.0, 1, 3),
      (v_lytes_id, 'hco3', 'Bicarbonate (HCO3-)', 'mmol/L', 22.0,  29.0,  12.0,  38.0,  1, 4)
    on conflict (lab_test_id, code) do nothing;
  end if;
end $$;

-- Chemistry: Blood Glucose
insert into public.lab_tests (
  code, name, category, subcategory, specimen_type, 
  is_active, processing_location, is_panel, sort_order
) values (
  'GLUC', 'Random Blood Sugar (RBS)', 'Chemistry', 'Glucose', 
  'Whole Blood / Fluoride Oxalate', true, 'in_house', false, 30
) on conflict (code) do nothing;

do $$
declare
  v_gluc_id uuid;
begin
  select id into v_gluc_id from public.lab_tests where code = 'GLUC';
  if v_gluc_id is not null then
    insert into public.lab_test_components (
      lab_test_id, code, name, unit, 
      ref_range_low, ref_range_high, 
      critical_low, critical_high, 
      decimal_places, sort_order
    ) values
      (v_gluc_id, 'glucose', 'Glucose', 'mg/dL', 70.0, 140.0, 50.0, 400.0, 0, 1)
    on conflict (lab_test_id, code) do nothing;
  end if;
end $$;

-- Send-Out Test: Blood Culture & Sensitivity
insert into public.lab_tests (
  code, name, category, subcategory, specimen_type, 
  is_active, processing_location, send_out_facility, turnaround_hours, is_panel, sort_order
) values (
  'BCX_EXT', 'Blood Culture & Sensitivity (Send-Out)', 'Microbiology', 'Bacteriology', 
  'Blood Culture Bottles', true, 'send_out', 'ICRC Regional Reference Lab', 72, false, 40
) on conflict (code) do nothing;

-- Send-Out Test: Histopathology & Biopsy
insert into public.lab_tests (
  code, name, category, subcategory, specimen_type, 
  is_active, processing_location, send_out_facility, turnaround_hours, is_panel, sort_order
) values (
  'HISTO_EXT', 'Histopathology & Biopsy (Send-Out)', 'Pathology', 'Anatomic Pathology', 
  'Formalin Fixed Tissue', true, 'send_out', 'External Referral Pathology Center', 120, false, 50
) on conflict (code) do nothing;
