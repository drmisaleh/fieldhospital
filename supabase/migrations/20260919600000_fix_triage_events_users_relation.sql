-- Fix relation "public.users" does not exist in triage_events trigger and patient merge RPC.
-- In this schema, user profiles live in public.profiles (keyed to auth.users).

create or replace function public.log_triage_event()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_user_name text;
  v_reason    text;
begin
  if new.triage_level is null then
    return new;
  end if;

  if tg_op = 'UPDATE' and new.triage_level is not distinct from old.triage_level then
    return new;
  end if;

  select coalesce(p.name, u.raw_user_meta_data->>'full_name', u.email, 'Staff')
    into v_user_name
    from auth.users u
    left join public.profiles p on p.id = u.id
   where u.id = auth.uid();

  v_user_name := coalesce(v_user_name, 'Staff');

  -- Read optional reason passed via session config
  v_reason := nullif(trim(current_setting('app.triage_reason', true)), '');

  insert into public.triage_events (
    encounter_id,
    patient_id,
    mci_incident_id,
    level,
    previous_level,
    reason,
    recorded_at,
    recorded_by_id,
    recorded_by
  ) values (
    new.id,
    new.patient_id,
    new.mci_incident_id,
    new.triage_level,
    case when tg_op = 'UPDATE' then old.triage_level else null end,
    v_reason,
    now(),
    auth.uid(),
    v_user_name
  );

  return new;
end;
$$;

create or replace function public.merge_patients(
  p_source_id uuid,
  p_target_id uuid,
  p_reason    text default 'Duplicate casualty registered during MCI'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source           public.patients%rowtype;
  v_target           public.patients%rowtype;
  v_user_name        text;
  v_encounters_count int := 0;
  v_vitals_count     int := 0;
  v_presc_count      int := 0;
begin
  if not public.has_permission('merge_patient') then
    raise exception 'Merging patient records requires the merge_patient permission';
  end if;

  if p_source_id = p_target_id then
    raise exception 'Cannot merge a patient into themselves';
  end if;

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

  -- 4. Medication orders & Prescriptions
  update public.medication_prescriptions
     set patient_id = p_target_id
   where patient_id = p_source_id;
  get diagnostics v_presc_count = row_count;

  update public.medication_administrations
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- 5. Lab Orders
  update public.lab_orders
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- 6. Transfusions
  update public.blood_transfusions
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- 7. Triage Events
  update public.triage_events
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- 8. Target profile enhancement: backfill blanks if source had them
  update public.patients
     set blood_group = coalesce(v_target.blood_group, v_source.blood_group),
         allergies = case
           when v_target.allergies is null or trim(v_target.allergies) = '' then v_source.allergies
           when v_source.allergies is not null and trim(v_source.allergies) <> '' and v_target.allergies not like '%' || v_source.allergies || '%'
             then v_target.allergies || '; ' || v_source.allergies
           else v_target.allergies
         end,
         phone_numbers = array(
           select distinct unnest(v_target.phone_numbers || v_source.phone_numbers)
         ),
         updated_at = now()
   where id = p_target_id;

  -- 9. Mark source patient as merged
  update public.patients
     set is_merged = true,
         merged_into_id = p_target_id,
         merged_at = now(),
         merged_by_id = auth.uid(),
         merge_reason = p_reason,
         updated_at = now()
   where id = p_source_id;

  -- 10. Audit event
  insert into public.audit_events (
    action,
    entity_type,
    entity_id,
    user_id,
    user_name,
    timestamp,
    reason,
    before_state,
    after_state
  ) values (
    'patient_merged',
    'patient',
    p_source_id,
    auth.uid(),
    v_user_name,
    now(),
    p_reason,
    jsonb_build_object(
      'source_id', p_source_id,
      'source_name', v_source.name,
      'target_id', p_target_id,
      'target_name', v_target.name
    ),
    jsonb_build_object(
      'merged_into', p_target_id,
      'encounters_reassigned', v_encounters_count,
      'vitals_reassigned', v_vitals_count,
      'prescriptions_reassigned', v_presc_count
    )
  );

  return jsonb_build_object(
    'success', true,
    'source_id', p_source_id,
    'target_id', p_target_id,
    'encounters_reassigned', v_encounters_count,
    'vitals_reassigned', v_vitals_count,
    'prescriptions_reassigned', v_presc_count
  );
end;
$$;
