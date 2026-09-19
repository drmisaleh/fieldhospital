-- Move MCI body-map findings out of encounters.referral_source and into a
-- column of their own.
--
-- They were packed in as '<chief complaint> [Injuries: Region: Finding; ...]',
-- which had two problems: the whole referral_source was overwritten by the
-- injury editor, destroying the chief complaint and any real referral value
-- ('Self-referred', 'Other Hospital: X'); and the format could not survive a
-- finding containing ';' or ':'.

-- 1. The column. Null means nothing was ever recorded; '[]' means somebody
--    looked and found none.
alter table public.encounters
  add column if not exists anatomical_injuries jsonb;

comment on column public.encounters.anatomical_injuries is
  'MCI body-map findings: [{"bodyRegion": text, "isPosterior": bool, "finding": text}]. Null = never recorded, [] = none found.';

-- 2. Backfill from the legacy text, then strip it out of referral_source so
--    the remaining chief complaint or referral value stands on its own.
do $$
declare
  r           record;
  v_blob      text;
  v_part      text;
  v_region    text;
  v_finding   text;
  v_posterior boolean;
  v_colon     int;
  v_injuries  jsonb;
begin
  for r in
    select id, referral_source
      from public.encounters
     where referral_source like '%[Injuries:%'
  loop
    -- Only the labelled form. A bare bracket is matched by nothing that ever
    -- wrote injuries to this column, and treating one as injuries would
    -- fabricate findings out of a referral like 'Clinic [North]'.
    v_blob := (regexp_match(r.referral_source, '\[Injuries:([^\]]*)\]'))[1];

    continue when v_blob is null or btrim(v_blob) = '';

    v_injuries := '[]'::jsonb;
    foreach v_part in array string_to_array(v_blob, ';')
    loop
      v_part := btrim(v_part);
      continue when v_part = '';

      v_colon := position(':' in v_part);
      if v_colon > 1 then
        v_region    := btrim(substring(v_part from 1 for v_colon - 1));
        v_finding   := btrim(substring(v_part from v_colon + 1));
        v_posterior := v_region ilike '%(back)%';
        v_region    := btrim(regexp_replace(v_region, '\(back\)', '', 'gi'));
      else
        v_region    := 'General';
        v_finding   := v_part;
        v_posterior := false;
      end if;

      continue when v_finding = '';

      v_injuries := v_injuries || jsonb_build_object(
        'bodyRegion',  v_region,
        'isPosterior', v_posterior,
        'finding',     v_finding
      );
    end loop;

    continue when jsonb_array_length(v_injuries) = 0;

    update public.encounters
       set anatomical_injuries = v_injuries,
           referral_source = nullif(
             btrim(regexp_replace(r.referral_source, '\s*\[Injuries:[^\]]*\]', '', 'g')),
             ''
           )
     where id = r.id;
  end loop;
end $$;

-- 3. Rapid intake now takes structured injuries and leaves referral_source to
--    the chief complaint.
drop function if exists public.mci_rapid_intake(
  uuid, text, text, int, text, text, text, int, int, int, int, int, text, text, uuid
);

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
  p_injuries jsonb default null,
  p_event_id uuid default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_incident_id uuid;
  v_event_id    uuid;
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

  -- Resolve MCI: explicit id, else the live MCI
  v_incident_id := p_incident_id;
  if v_incident_id is null then
    select id, tag_prefix into v_incident_id, v_tag_prefix
      from public.mci_incidents
     where stood_down_at is null
     order by declared_at desc
     limit 1;
  else
    select tag_prefix into v_tag_prefix
      from public.mci_incidents
     where id = v_incident_id;
  end if;

  -- Resolve event: explicit id must belong to the resolved MCI; otherwise
  -- default to the MCI's most recently declared event.
  v_event_id := null;
  if v_incident_id is not null then
    if p_event_id is not null then
      select e.id into v_event_id
        from public.mci_events e
       where e.id = p_event_id and e.mci_incident_id = v_incident_id;
      if v_event_id is null then
        raise exception 'Event % does not belong to MCI %', p_event_id, v_incident_id;
      end if;
    else
      select e.id into v_event_id
        from public.mci_events e
       where e.mci_incident_id = v_incident_id
       order by e.declared_at desc
       limit 1;
    end if;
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
    mci_event_id,
    casualty_tag,
    referral_source,
    anatomical_injuries,
    created_by
  ) values (
    v_patient_id,
    'er'::public.service_type,
    now(),
    v_triage,
    v_incident_id,
    v_event_id,
    v_tag,
    nullif(trim(coalesce(p_chief_complaint, '')), ''),
    case
      when p_injuries is null then null
      when jsonb_typeof(p_injuries) = 'array' then p_injuries
      else null
    end,
    coalesce(v_user_id, v_user_name, 'Staff')
  ) returning id into v_encounter_id;

  -- 3. Create Vitals entry if any vital sign provided
  if p_systolic is not null and p_diastolic is not null then
    v_bp := p_systolic::text || '/' || p_diastolic::text;
  elsif p_systolic is not null then
    v_bp := p_systolic::text;
  else
    v_bp := null;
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
    'incident_id', v_incident_id,
    'event_id', v_event_id
  );
end $$;

grant execute on function public.mci_rapid_intake(
  uuid, text, text, int, text, text, text, int, int, int, int, int, text, jsonb, uuid
) to authenticated;

-- Notify PostgREST to reload schema cache
notify pgrst, 'reload schema';
