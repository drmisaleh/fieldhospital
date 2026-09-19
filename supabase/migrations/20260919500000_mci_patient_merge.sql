-- Migration: 20260919500000_mci_patient_merge.sql
-- Description: Post-MCI Identity Merging & Record Reconciliation
-- References: docs/mci-mode-design.md §Phase 6

-- Add merge tracking columns to patients table
alter table public.patients
  add column if not exists is_merged boolean not null default false,
  add column if not exists merged_into_id uuid references public.patients (id),
  add column if not exists merged_at timestamptz,
  add column if not exists merged_by_id uuid references auth.users (id),
  add column if not exists merge_notes text;

create index if not exists patients_merged_into_idx
  on public.patients (merged_into_id)
  where merged_into_id is not null;

-- Atomic stored procedure to merge an MCI temporary casualty into a permanent patient profile
create or replace function public.merge_mci_patient(
  p_source_id uuid,
  p_target_id uuid,
  p_notes     text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source record;
  v_target record;
  v_user_name text;
  v_encounters_count int := 0;
  v_vitals_count int := 0;
  v_transfusions_count int := 0;
  v_surgeries_count int := 0;
  v_actions_count int := 0;
  v_effective_tag text;
begin
  -- Validate caller permission
  if not (public.has_permission('merge_patient') or public.has_permission('create_encounter')) then
    raise exception 'Permission denied: Requires merge_patient or create_encounter to merge records';
  end if;

  if p_source_id = p_target_id then
    raise exception 'Source patient and target patient must be distinct';
  end if;

  -- Lock and retrieve source and target patients
  select * into v_source from public.patients where id = p_source_id for update;
  if not found then
    raise exception 'Source patient % not found', p_source_id;
  end if;

  select * into v_target from public.patients where id = p_target_id for update;
  if not found then
    raise exception 'Target patient % not found', p_target_id;
  end if;

  if v_source.is_merged then
    raise exception 'Source patient % has already been merged into %', p_source_id, v_source.merged_into_id;
  end if;

  select coalesce(p.name, u.raw_user_meta_data->>'full_name', u.email, 'Staff')
    into v_user_name
    from auth.users u
    left join public.profiles p on p.id = u.id
   where u.id = auth.uid();
  v_user_name := coalesce(v_user_name, 'Staff');

  -- 1. Encounters
  update public.encounters
     set patient_id = p_target_id
   where patient_id = p_source_id;
  get diagnostics v_encounters_count = row_count;

  -- 2. Vitals & Anthropometrics
  update public.vitals
     set patient_id = p_target_id
   where patient_id = p_source_id;
  get diagnostics v_vitals_count = row_count;

  update public.anthropometrics
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- 3. Clinical entries, Diagnoses & Plans
  update public.clinical_entries
     set patient_id = p_target_id
   where patient_id = p_source_id;

  update public.diagnoses
     set patient_id = p_target_id
   where patient_id = p_source_id;

  update public.clinical_plans
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- 4. Actions (Labs, Imaging, Orders)
  update public.actions
     set patient_id = p_target_id
   where patient_id = p_source_id;
  get diagnostics v_actions_count = row_count;

  -- 5. Prescriptions & Administrations
  update public.prescriptions
     set patient_id = p_target_id
   where patient_id = p_source_id;

  update public.medication_administrations
     set patient_id = p_target_id
   where patient_id = p_source_id;

  if to_regclass('public.dispensings') is not null then
    execute 'update public.dispensings set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 6. Transfusions & Blood Bank links
  update public.transfusions
     set patient_id = p_target_id
   where patient_id = p_source_id;
  get diagnostics v_transfusions_count = row_count;

  if to_regclass('public.transfusion_reactions') is not null then
    execute 'update public.transfusion_reactions set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  if to_regclass('public.blood_crossmatches') is not null then
    execute 'update public.blood_crossmatches set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  if to_regclass('public.emergency_release_events') is not null then
    execute 'update public.emergency_release_events set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  if to_regclass('public.blood_units') is not null then
    execute 'update public.blood_units set reserved_for_patient_id = $1 where reserved_for_patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 7. Surgical Dossiers & Procedures
  if to_regclass('public.surgical_procedures') is not null then
    execute 'update public.surgical_procedures set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
    get diagnostics v_surgeries_count = row_count;
  end if;

  if to_regclass('public.surgical_case_dossiers') is not null then
    execute 'update public.surgical_case_dossiers set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  if to_regclass('public.who_surgical_safety_checklists') is not null then
    execute 'update public.who_surgical_safety_checklists set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  if to_regclass('public.surgical_anesthesia_records') is not null then
    execute 'update public.surgical_anesthesia_records set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  if to_regclass('public.perioperative_nurse_records') is not null then
    execute 'update public.perioperative_nurse_records set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  if to_regclass('public.pacu_recovery_records') is not null then
    execute 'update public.pacu_recovery_records set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 8. Triage events & notifications
  update public.triage_events
     set patient_id = p_target_id
   where patient_id = p_source_id;

  update public.notifications
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- 9. Preserve disaster casualty tag / label on target patient for wristband forensics
  v_effective_tag := coalesce(v_source.unidentified_label, nullif(trim(v_source.name), ''));
  if v_effective_tag is not null and (v_target.unidentified_label is null or v_target.unidentified_label = '') then
    update public.patients
       set unidentified_label = v_effective_tag,
           updated_at = now()
     where id = p_target_id;
  end if;

  -- 10. Soft-deactivate source patient as merged
  update public.patients
     set is_merged = true,
         merged_into_id = p_target_id,
         is_unidentified = false,
         merged_at = now(),
         merged_by_id = auth.uid(),
         merge_notes = p_notes,
         updated_at = now()
   where id = p_source_id;

  return jsonb_build_object(
    'success', true,
    'source_patient_id', p_source_id,
    'target_patient_id', p_target_id,
    'encounters_moved', v_encounters_count,
    'vitals_moved', v_vitals_count,
    'transfusions_moved', v_transfusions_count,
    'actions_moved', v_actions_count,
    'surgeries_moved', v_surgeries_count,
    'merged_at', now(),
    'merged_by', v_user_name
  );
end;
$$;

grant execute on function public.merge_mci_patient(uuid, uuid, text) to authenticated;
