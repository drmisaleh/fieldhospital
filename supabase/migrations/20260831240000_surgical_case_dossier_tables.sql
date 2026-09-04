-- Migration: 20260831240000_surgical_case_dossier_tables.sql
-- Description: Create dedicated tables for WHO Surgical Safety Checklist,
-- Anesthesia Records, Perioperative Nursing/Counts, and PACU Recovery Records.

do $$
begin
  -- ---------------------------------------------------------------------------
  -- 1. WHO Surgical Safety Checklist Table
  -- ---------------------------------------------------------------------------
  create table if not exists public.who_surgical_checklists (
    id uuid primary key default gen_random_uuid(),
    surgery_id uuid not null references public.actions (id) on delete cascade,
    patient_id uuid not null references public.patients (id) on delete cascade,
    encounter_id uuid not null references public.encounters (id) on delete cascade,

    -- Phase Checklists (Stored as structured JSONB for rich checklist criteria)
    sign_in jsonb not null default '{}'::jsonb,
    time_out jsonb not null default '{}'::jsonb,
    sign_out jsonb not null default '{}'::jsonb,

    -- Completion Flags
    sign_in_completed boolean not null default false,
    time_out_completed boolean not null default false,
    sign_out_completed boolean not null default false,

    -- Audit metadata
    completed_by text not null default 'System',
    completed_by_id uuid references public.profiles (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  create index if not exists idx_who_checklists_surgery_id on public.who_surgical_checklists (surgery_id);
  create index if not exists idx_who_checklists_patient_id on public.who_surgical_checklists (patient_id);
  create index if not exists idx_who_checklists_encounter_id on public.who_surgical_checklists (encounter_id);

  alter table public.who_surgical_checklists enable row level security;

  if not exists (select 1 from pg_policies where tablename = 'who_surgical_checklists' and policyname = 'who_checklists_select') then
    create policy who_checklists_select on public.who_surgical_checklists for select using (auth.uid() is not null);
  end if;

  if not exists (select 1 from pg_policies where tablename = 'who_surgical_checklists' and policyname = 'who_checklists_insert') then
    create policy who_checklists_insert on public.who_surgical_checklists for insert with check (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'who_surgical_checklists' and policyname = 'who_checklists_update') then
    create policy who_checklists_update on public.who_surgical_checklists for update using (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'who_surgical_checklists' and policyname = 'who_checklists_delete') then
    create policy who_checklists_delete on public.who_surgical_checklists for delete using (public.is_admin() or public.is_clinician());
  end if;

  -- ---------------------------------------------------------------------------
  -- 2. Anesthesia Record Table
  -- ---------------------------------------------------------------------------
  create table if not exists public.anesthesia_records (
    id uuid primary key default gen_random_uuid(),
    surgery_id uuid not null references public.actions (id) on delete cascade,
    patient_id uuid not null references public.patients (id) on delete cascade,
    encounter_id uuid not null references public.encounters (id) on delete cascade,

    -- Pre-anesthesia Assessment
    asa_grade text not null default 'ASA I',
    is_emergency boolean not null default false,
    mallampati_class text not null default 'Class I',
    npo_hours_solids int,
    npo_hours_liquids int,
    pre_op_notes text,

    -- Anesthesia Technique & Airway
    primary_technique text not null default 'General Anesthesia (ETT)',
    secondary_technique text,
    airway_device text not null default 'Endotracheal Tube',
    airway_size text,
    intubation_attempts int not null default 1,
    difficult_airway boolean not null default false,

    -- Intra-operative Timing & Agents
    anesthetist_name text,
    anesthetist_id uuid references public.profiles (id) on delete set null,
    induction_time timestamptz,
    intubation_time timestamptz,
    extubation_time timestamptz,
    anesthesia_end_time timestamptz,
    maintenance_agents text,

    -- Fluid & Blood Balance
    crystalloids_ml int not null default 0,
    colloids_ml int not null default 0,
    blood_products_ml int not null default 0,
    estimated_blood_loss_ml int not null default 0,
    urine_output_ml int not null default 0,

    -- Anesthesia Clinical Notes
    intra_op_events text,
    post_anesthesia_plan text,

    -- Audit
    created_by text not null default 'System',
    created_by_id uuid references public.profiles (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  create index if not exists idx_anesthesia_records_surgery_id on public.anesthesia_records (surgery_id);
  create index if not exists idx_anesthesia_records_patient_id on public.anesthesia_records (patient_id);
  create index if not exists idx_anesthesia_records_encounter_id on public.anesthesia_records (encounter_id);

  alter table public.anesthesia_records enable row level security;

  if not exists (select 1 from pg_policies where tablename = 'anesthesia_records' and policyname = 'anesthesia_records_select') then
    create policy anesthesia_records_select on public.anesthesia_records for select using (auth.uid() is not null);
  end if;

  if not exists (select 1 from pg_policies where tablename = 'anesthesia_records' and policyname = 'anesthesia_records_insert') then
    create policy anesthesia_records_insert on public.anesthesia_records for insert with check (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'anesthesia_records' and policyname = 'anesthesia_records_update') then
    create policy anesthesia_records_update on public.anesthesia_records for update using (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'anesthesia_records' and policyname = 'anesthesia_records_delete') then
    create policy anesthesia_records_delete on public.anesthesia_records for delete using (public.is_admin() or public.is_clinician());
  end if;

  -- ---------------------------------------------------------------------------
  -- 3. Perioperative Nursing & Count Verification Table
  -- ---------------------------------------------------------------------------
  create table if not exists public.perioperative_nurse_records (
    id uuid primary key default gen_random_uuid(),
    surgery_id uuid not null references public.actions (id) on delete cascade,
    patient_id uuid not null references public.patients (id) on delete cascade,
    encounter_id uuid not null references public.encounters (id) on delete cascade,

    -- Nursing Team
    scrub_nurse_name text,
    scrub_nurse_id uuid references public.profiles (id) on delete set null,
    circulating_nurse_name text,
    circulating_nurse_id uuid references public.profiles (id) on delete set null,

    -- Patient Safety & Positioning
    patient_position text not null default 'Supine',
    pressure_area_protection text,
    skin_prep_solution text not null default 'Chlorhexidine 2% in Alcohol',
    urinary_catheter boolean not null default false,
    electrosurgical_pad_site text,

    -- Safety Counts (Sponges, Needles, Blades, Instruments)
    counts_correct boolean not null default true,
    counts_data jsonb not null default '[]'::jsonb,
    counts_discrepancy_note text,

    -- Wound & Drains
    wound_classification text not null default 'Class I (Clean)',
    drains_placed jsonb not null default '[]'::jsonb,
    specimens_collected jsonb not null default '[]'::jsonb,
    dressing_applied text,

    -- Nursing Intra-op Notes
    nurse_notes text,

    -- Audit
    created_by text not null default 'System',
    created_by_id uuid references public.profiles (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  create index if not exists idx_nurse_records_surgery_id on public.perioperative_nurse_records (surgery_id);
  create index if not exists idx_nurse_records_patient_id on public.perioperative_nurse_records (patient_id);
  create index if not exists idx_nurse_records_encounter_id on public.perioperative_nurse_records (encounter_id);

  alter table public.perioperative_nurse_records enable row level security;

  if not exists (select 1 from pg_policies where tablename = 'perioperative_nurse_records' and policyname = 'nurse_records_select') then
    create policy nurse_records_select on public.perioperative_nurse_records for select using (auth.uid() is not null);
  end if;

  if not exists (select 1 from pg_policies where tablename = 'perioperative_nurse_records' and policyname = 'nurse_records_insert') then
    create policy nurse_records_insert on public.perioperative_nurse_records for insert with check (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'perioperative_nurse_records' and policyname = 'nurse_records_update') then
    create policy nurse_records_update on public.perioperative_nurse_records for update using (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'perioperative_nurse_records' and policyname = 'nurse_records_delete') then
    create policy nurse_records_delete on public.perioperative_nurse_records for delete using (public.is_admin() or public.is_clinician());
  end if;

  -- ---------------------------------------------------------------------------
  -- 4. PACU Post-Anesthesia Recovery Record Table
  -- ---------------------------------------------------------------------------
  create table if not exists public.pacu_records (
    id uuid primary key default gen_random_uuid(),
    surgery_id uuid not null references public.actions (id) on delete cascade,
    patient_id uuid not null references public.patients (id) on delete cascade,
    encounter_id uuid not null references public.encounters (id) on delete cascade,

    -- Staff & Timing
    pacu_nurse_name text,
    pacu_nurse_id uuid references public.profiles (id) on delete set null,
    admission_time timestamptz,
    discharge_time timestamptz,

    -- Aldrete Recovery Scores (Scores 0 to 2 each; Total 0 to 10)
    initial_aldrete_score int not null default 0,
    discharge_aldrete_score int not null default 0,
    aldrete_details jsonb not null default '{}'::jsonb,

    -- Recovery Parameters & Pain
    airway_patency text not null default 'Clear / Spontaneous',
    oxygen_therapy text not null default 'Room Air',
    pain_score int not null default 0,
    nausea_vomiting boolean not null default false,
    shivering boolean not null default false,

    -- Handover & Discharge
    discharge_destination text not null default 'Surgical Ward',
    handover_nurse_name text,
    discharge_criteria_met boolean not null default false,
    pacu_clinical_notes text,

    -- Audit
    created_by text not null default 'System',
    created_by_id uuid references public.profiles (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  create index if not exists idx_pacu_records_surgery_id on public.pacu_records (surgery_id);
  create index if not exists idx_pacu_records_patient_id on public.pacu_records (patient_id);
  create index if not exists idx_pacu_records_encounter_id on public.pacu_records (encounter_id);

  alter table public.pacu_records enable row level security;

  if not exists (select 1 from pg_policies where tablename = 'pacu_records' and policyname = 'pacu_records_select') then
    create policy pacu_records_select on public.pacu_records for select using (auth.uid() is not null);
  end if;

  if not exists (select 1 from pg_policies where tablename = 'pacu_records' and policyname = 'pacu_records_insert') then
    create policy pacu_records_insert on public.pacu_records for insert with check (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'pacu_records' and policyname = 'pacu_records_update') then
    create policy pacu_records_update on public.pacu_records for update using (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'pacu_records' and policyname = 'pacu_records_delete') then
    create policy pacu_records_delete on public.pacu_records for delete using (public.is_admin() or public.is_clinician());
  end if;

  -- ---------------------------------------------------------------------------
  -- 5. Enable Supabase Realtime
  -- ---------------------------------------------------------------------------
  begin
    alter publication supabase_realtime add table
      public.who_surgical_checklists,
      public.anesthesia_records,
      public.perioperative_nurse_records,
      public.pacu_records;
  exception when others then
    null;
  end;
end $$;
