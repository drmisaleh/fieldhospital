-- Migration: 20260919700000_mci_patient_directory_filter.sql
-- Description: Add rapid intake and MCI tracking columns to patients, update mci_rapid_intake RPC, and backfill existing data.

-- 1. Add rapid intake and incident FK to public.patients
alter table public.patients
  add column if not exists created_via_rapid_intake boolean not null default false,
  add column if not exists mci_incident_id uuid references public.mci_incidents (id) on delete set null;

-- Partial index to optimize queries for non-MCI routine patients in directory
create index if not exists patients_non_mci_idx
  on public.patients (created_via_rapid_intake)
  where created_via_rapid_intake is false;

create index if not exists patients_mci_incident_idx
  on public.patients (mci_incident_id)
  where mci_incident_id is not null;

-- 2. Backfill existing rapid intake records
update public.patients
   set created_via_rapid_intake = true
 where is_unidentified = true
   and (
     name like 'Unidentified MCI%'
     or exists (
       select 1 from public.encounters e
        where e.patient_id = patients.id
          and (e.mci_incident_id is not null or e.casualty_tag is not null)
     )
   );

-- 3. Update mci_rapid_intake RPC to stamp created_via_rapid_intake and mci_incident_id on patient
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
  v_bp          text;
begin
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

  select coalesce(raw_user_meta_data->>'full_name', email, 'Triage Officer')
    into v_user_name
    from auth.users
   where id = auth.uid();

  -- 1. Create Patient (flagged created_via_rapid_intake to hide from patient directory)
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
    updated_at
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
    now()
  ) returning id into v_patient_id;

  -- 2. Create ER Encounter (stamped with active mci_incident_id)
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
    nullif(trim(coalesce(p_chief_complaint, '') || case when p_injuries is not null and trim(p_injuries) <> '' then ' [Injuries: ' || trim(p_injuries) || ']' else '' end), ''),
    coalesce(v_user_name, 'Staff')
  ) returning id into v_encounter_id;

  -- 3. Create Vitals entry if any vital sign provided
  if p_systolic is not null and p_diastolic is not null then
    v_bp := p_systolic::text || '/' || p_diastolic::text;
  end if;

  if v_bp is not null or p_heart_rate is not null or p_respiratory_rate is not null or p_spo2 is not null or p_conscious_level is not null then
    insert into public.vitals (
      patient_id,
      encounter_id,
      "timestamp",
      systolic,
      diastolic,
      heart_rate,
      respiratory_rate,
      spo2,
      conscious_level,
      recorded_by
    ) values (
      v_patient_id,
      v_encounter_id,
      now(),
      p_systolic,
      p_diastolic,
      p_heart_rate,
      p_respiratory_rate,
      p_spo2,
      nullif(trim(p_conscious_level), ''),
      coalesce(v_user_name, 'Staff')
    );
  end if;

  return jsonb_build_object(
    'patient_id', v_patient_id,
    'encounter_id', v_encounter_id,
    'casualty_tag', v_tag,
    'incident_id', v_incident_id
  );
end $$;

grant execute on function public.mci_rapid_intake(
  uuid, text, text, int, text, text, text, int, int, int, int, int, text, text
) to authenticated;
