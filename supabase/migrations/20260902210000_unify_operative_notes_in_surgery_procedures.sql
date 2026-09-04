-- Migration: 20260902210000_unify_operative_notes_in_surgery_procedures.sql
-- Description: Unify operative notes directly into surgery_procedures table,
-- backfill existing data, and eliminate redundant sub-record JSONB duplication in actions.details.

do $$
begin
  -- 1. Add operative notes columns to surgery_procedures
  alter table public.surgery_procedures
    add column if not exists pre_op_diagnosis text,
    add column if not exists post_op_diagnosis text,
    add column if not exists patient_position text,
    add column if not exists surgical_notes text,
    add column if not exists post_op_plan text,
    add column if not exists estimated_blood_loss_ml int;

  -- 2. Backfill existing procedure rows with operative report fields from actions.details
  update public.surgery_procedures sp
  set
    pre_op_diagnosis = coalesce(sp.pre_op_diagnosis, a.details->'operativeReport'->>'preOpDiagnosis', a.details->>'preOpDiagnosis'),
    post_op_diagnosis = coalesce(sp.post_op_diagnosis, a.details->'operativeReport'->>'postOpDiagnosis', a.details->>'postOpDiagnosis'),
    patient_position = coalesce(sp.patient_position, a.details->'operativeReport'->>'patientPosition', a.details->>'patientPosition'),
    surgical_notes = coalesce(sp.surgical_notes, a.details->'operativeReport'->>'surgicalNotes', a.details->>'surgicalNotes'),
    post_op_plan = coalesce(sp.post_op_plan, a.details->'operativeReport'->>'postOpPlan', a.details->>'postOpPlan'),
    findings = coalesce(sp.findings, a.details->'operativeReport'->>'findings', a.details->>'findings'),
    procedure_description = coalesce(sp.procedure_description, a.details->'operativeReport'->>'procedureDescription', a.details->>'procedureDescription'),
    surgeon_name = coalesce(sp.surgeon_name, a.details->'operativeReport'->>'primarySurgeon', a.details->>'operatingSurgeon'),
    assistant_name = coalesce(sp.assistant_name, a.details->'operativeReport'->>'assistantSurgeon', a.details->>'assistantSurgeon'),
    updated_at = now()
  from public.actions a
  where sp.surgery_id = a.id
    and a.category = 'surgery'
    and (
      sp.pre_op_diagnosis is null
      or sp.post_op_diagnosis is null
      or sp.findings is null
      or sp.procedure_description is null
    );

  -- 3. If any surgery action does not yet have a row in surgery_procedures, create its primary procedure
  insert into public.surgery_procedures (
    surgery_id,
    patient_id,
    encounter_id,
    procedure_name,
    anatomical_region,
    laterality,
    specialty,
    is_primary,
    surgeon_name,
    assistant_name,
    findings,
    procedure_description,
    pre_op_diagnosis,
    post_op_diagnosis,
    patient_position,
    surgical_notes,
    post_op_plan,
    created_by,
    created_at,
    updated_at
  )
  select
    a.id,
    a.patient_id,
    a.encounter_id,
    coalesce(
      a.details->>'procedureName',
      case
        when a.title ilike 'Surgical Request:%' then trim(substring(a.title from 18))
        else a.title
      end
    ),
    'abdomen',
    'na',
    'General Surgery',
    true,
    coalesce(a.details->'operativeReport'->>'primarySurgeon', a.details->>'operatingSurgeon'),
    coalesce(a.details->'operativeReport'->>'assistantSurgeon', a.details->>'assistantSurgeon'),
    coalesce(a.details->'operativeReport'->>'findings', a.details->>'findings'),
    coalesce(a.details->'operativeReport'->>'procedureDescription', a.details->>'procedureDescription'),
    coalesce(a.details->'operativeReport'->>'preOpDiagnosis', a.details->>'preOpDiagnosis'),
    coalesce(a.details->'operativeReport'->>'postOpDiagnosis', a.details->>'postOpDiagnosis'),
    coalesce(a.details->'operativeReport'->>'patientPosition', a.details->>'patientPosition'),
    coalesce(a.details->'operativeReport'->>'surgicalNotes', a.details->>'surgicalNotes'),
    coalesce(a.details->'operativeReport'->>'postOpPlan', a.details->>'postOpPlan'),
    coalesce(a.details->'operativeReport'->>'completedBy', a.requested_by, 'System'),
    a.created_at,
    a.updated_at
  from public.actions a
  where a.category = 'surgery'
    and not exists (
      select 1 from public.surgery_procedures sp where sp.surgery_id = a.id
    );

  -- 4. Backfill any missing anesthesia_records from actions.details
  insert into public.anesthesia_records (
    surgery_id,
    patient_id,
    encounter_id,
    anesthetist_name,
    primary_technique,
    created_by,
    created_at,
    updated_at
  )
  select
    a.id,
    a.patient_id,
    a.encounter_id,
    coalesce(a.details->'anesthesiaRecord'->>'providerName', a.details->>'anesthesiaDoctor', 'Unassigned'),
    coalesce(a.details->'anesthesiaRecord'->>'anesthesiaType', a.details->>'anesthesiaType', 'General Anesthesia (ETT)'),
    coalesce(a.requested_by, 'System'),
    a.created_at,
    a.updated_at
  from public.actions a
  where a.category = 'surgery'
    and (a.details ? 'anesthesiaRecord' or a.details ? 'anesthesiaDoctor')
    and not exists (
      select 1 from public.anesthesia_records ar where ar.surgery_id = a.id
    );

  -- 5. Backfill any missing perioperative_nurse_records from actions.details
  insert into public.perioperative_nurse_records (
    surgery_id,
    patient_id,
    encounter_id,
    scrub_nurse_name,
    circulating_nurse_name,
    created_by,
    created_at,
    updated_at
  )
  select
    a.id,
    a.patient_id,
    a.encounter_id,
    coalesce(a.details->'nursingRecord'->>'scrubNurse', a.details->>'scrubNurse'),
    coalesce(a.details->'nursingRecord'->>'circulatingNurse', a.details->>'circulatingNurse'),
    coalesce(a.requested_by, 'System'),
    a.created_at,
    a.updated_at
  from public.actions a
  where a.category = 'surgery'
    and (a.details ? 'nursingRecord' or a.details ? 'scrubNurse')
    and not exists (
      select 1 from public.perioperative_nurse_records nr where nr.surgery_id = a.id
    );

  -- 6. Clean up actions.details JSONB to eliminate redundant sub-records and mirror keys
  update public.actions
  set
    details = details
      - 'procedures'
      - 'operativeReport'
      - 'anesthesiaRecord'
      - 'nursingRecord'
      - 'operatingSurgeon'
      - 'assistantSurgeon'
      - 'anesthesiaDoctor'
      - 'anesthesiaTechnician'
      - 'scrubNurse'
      - 'circulatingNurse'
      - 'preOpDiagnosis'
      - 'postOpDiagnosis'
      - 'patientPosition'
      - 'procedureDescription'
      - 'findings'
      - 'surgicalNotes'
      - 'postOpPlan'
      - 'anesthesiaType'
  where category = 'surgery';

end $$;
