-- Migration: Set created_by in encounters created via mci_rapid_intake to auth user UUID
-- Description: Updates public.mci_rapid_intake to store auth.uid()::text in encounters.created_by,
--              ensuring user attribution and avatar/name resolution work consistently across views.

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

  -- 1. Create Patient (flagged created_via_rapid_intake to hide from routine patient directory)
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
    nullif(trim(coalesce(p_chief_complaint, '') || case when p_injuries is not null and trim(p_injuries) <> '' then ' [Injuries: ' || trim(p_injuries) || ']' else '' end), ''),
    coalesce(v_user_id, v_user_name, 'Staff')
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
      blood_pressure,
      heart_rate,
      respiratory_rate,
      spo2,
      conscious_level,
      created_by
    ) values (
      v_patient_id,
      v_encounter_id,
      now(),
      v_bp,
      p_heart_rate,
      p_respiratory_rate,
      p_spo2,
      nullif(trim(p_conscious_level), ''),
      coalesce(v_user_id, v_user_name, 'Staff')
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

-- Backfill existing rapid intake encounters if created_by was populated with display name or 'Staff'
update public.encounters e
   set created_by = te.recorded_by_id::text
  from public.triage_events te
 where te.encounter_id = e.id
   and e.casualty_tag is not null
   and te.recorded_by_id is not null
   and (e.created_by is null or e.created_by in ('Staff', 'Triage Officer') or e.created_by !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
