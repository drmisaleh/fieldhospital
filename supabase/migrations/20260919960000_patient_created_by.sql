-- Migration: Add created_by column to patients table and capture auth user in mci_rapid_intake
-- Description: Adds created_by (text) to public.patients table.
--              Updates public.mci_rapid_intake to populate created_by on the newly created patient record.

-- 1. Add created_by column to patients
alter table public.patients
  add column if not exists created_by text;

-- Index for auditing / filtering by author
create index if not exists idx_patients_created_by on public.patients(created_by);

-- 2. Update mci_rapid_intake RPC to stamp created_by on patient
create or replace function public.mci_rapid_intake(
  p_incident_id uuid default null,
  p_tag text default null,
  p_gender text default 'other',
  p_age_years int default 30,
  p_unidentified_label text default null,
  p_triage_level text default 'immediate',
  p_chief_complaint text default null,
  p_systolic int default null,
  p_diastolic int default null,
  p_heart_rate int default null,
  p_respiratory_rate int default null,
  p_spo2 int default null,
  p_conscious_level text default null,
  p_injuries text default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_incident_id uuid;
  v_tag         text;
  v_tag_prefix  text;
  v_seq         int;
  v_patient_id  uuid;
  v_encounter_id uuid;
  v_dob         date;
  v_gender      public.gender;
  v_triage      public.er_triage_level;
  v_user_name   text;
  v_user_id     text;
  v_bp          text;
begin
  -- Resolve caller user ID and display name
  v_user_id := auth.uid()::text;
  select coalesce(p.name, u.raw_user_meta_data->>'full_name', u.email, 'Staff')
    into v_user_name
    from auth.users u
    left join public.profiles p on p.id = u.id
   where u.id = auth.uid();

  v_user_name := coalesce(v_user_name, 'Staff');

  -- Resolve active incident if not passed
  v_incident_id := p_incident_id;
  if v_incident_id is null then
    select id, tag_prefix into v_incident_id, v_tag_prefix
      from public.mci_incidents
     where stood_down_at is null
     limit 1;
  else
    select tag_prefix into v_tag_prefix
      from public.mci_incidents
     where id = v_incident_id;
  end if;

  -- Generate tag if not provided
  if p_tag is not null and trim(p_tag) <> '' then
    v_tag := upper(trim(p_tag));
  else
    if v_incident_id is not null then
      update public.mci_incidents
         set casualty_seq = casualty_seq + 1
       where id = v_incident_id
       returning casualty_seq into v_seq;
      v_tag := coalesce(v_tag_prefix, 'MCI-') || lpad(v_seq::text, 3, '0');
    else
      v_tag := 'MCI-' || to_char(now(), 'DDMON') || '-' || lpad(floor(random() * 900 + 100)::text, 3, '0');
    end if;
  end if;

  -- Estimate DOB from age (default Jan 1st of estimated year)
  v_dob := (date_trunc('year', now()) - (coalesce(p_age_years, 30) || ' years')::interval)::date;

  -- Map gender safely
  begin
    v_gender := lower(trim(p_gender))::public.gender;
  exception when others then
    v_gender := 'other'::public.gender;
  end;

  -- Map triage level safely
  begin
    v_triage := lower(trim(p_triage_level))::public.er_triage_level;
  exception when others then
    v_triage := 'immediate'::public.er_triage_level;
  end;

  -- 1. Create Patient (flagged created_via_rapid_intake, with created_by stamped)
  insert into public.patients (
    name,
    date_of_birth,
    national_id,
    gender,
    phone_numbers,
    is_unidentified,
    dob_is_estimated,
    unidentified_label,
    created_via_rapid_intake,
    mci_incident_id,
    created_at,
    updated_at,
    created_by
  ) values (
    'Unidentified ' || v_tag,
    v_dob,
    null,
    v_gender,
    '{}',
    true,
    true,
    nullif(trim(p_unidentified_label), ''),
    true,
    v_incident_id,
    now(),
    now(),
    coalesce(v_user_id, v_user_name, 'Staff')
  ) returning id into v_patient_id;

  -- 2. Create ER Encounter (created_by is set to the authenticated user UUID)
  insert into public.encounters (
    patient_id,
    type,
    "timestamp",
    triage_level,
    mci_incident_id,
    casualty_tag,
    referral_source,
    created_by
  ) values (
    v_patient_id,
    'er'::public.service_type,
    now(),
    v_triage,
    v_incident_id,
    v_tag,
    'MCI Rapid Intake (' || coalesce(v_tag, 'Disaster Casualty') || ')',
    coalesce(v_user_id, v_user_name, 'Staff')
  ) returning id into v_encounter_id;

  -- 3. Record Initial Triage Event for Audit Trail
  insert into public.triage_events (
    patient_id,
    encounter_id,
    mci_incident_id,
    casualty_tag,
    triage_level,
    triage_officer_id,
    triage_officer_name,
    location,
    notes
  ) values (
    v_patient_id,
    v_encounter_id,
    v_incident_id,
    v_tag,
    v_triage,
    auth.uid(),
    v_user_name,
    'MCI Triage Sieve Gate',
    coalesce(p_chief_complaint, 'Rapid intake at triage sieve')
  );

  -- 4. Record Vitals if systolic, heart_rate, or spo2 provided
  if p_systolic is not null or p_heart_rate is not null or p_spo2 is not null or p_respiratory_rate is not null then
    if p_systolic is not null and p_diastolic is not null then
      v_bp := p_systolic::text || '/' || p_diastolic::text;
    elsif p_systolic is not null then
      v_bp := p_systolic::text;
    else
      v_bp := null;
    end if;

    insert into public.vitals (
      patient_id,
      encounter_id,
      timestamp,
      blood_pressure,
      heart_rate,
      respiratory_rate,
      spo2,
      created_by
    ) values (
      v_patient_id,
      v_encounter_id,
      now(),
      v_bp,
      p_heart_rate,
      p_respiratory_rate,
      p_spo2,
      coalesce(v_user_id, v_user_name, 'Staff')
    );
  end if;

  -- 5. Record Clinical Entry with Chief Complaint, conscious level, injuries
  if p_chief_complaint is not null or p_conscious_level is not null or p_injuries is not null then
    insert into public.clinical_entries (
      patient_id,
      encounter_id,
      created_at,
      recorded_by_id,
      recorded_by_name,
      chief_complaint,
      general_appearance,
      assessment
    ) values (
      v_patient_id,
      v_encounter_id,
      now(),
      auth.uid()::text,
      v_user_name,
      p_chief_complaint,
      p_conscious_level,
      p_injuries
    );
  end if;

  return jsonb_build_object(
    'success', true,
    'patient_id', v_patient_id,
    'encounter_id', v_encounter_id,
    'tag', v_tag,
    'incident_id', v_incident_id,
    'triage_level', v_triage
  );
end;
$$;
