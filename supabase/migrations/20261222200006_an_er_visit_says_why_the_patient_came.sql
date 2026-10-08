-- An ER visit says why the patient came.
--
-- The ER desk asked where a patient came from, how and with whom, but not
-- why: there was no chief complaint, so the board showed a list of names
-- with nothing to tell a chest pain from a sprain, and its search promised
-- complaints it could not find. Mass-casualty intake did take one, and
-- filed it as the referral source.
--
-- encounters.chief_complaint now holds it. start_er_visit and
-- mci_rapid_intake write it there; casualties registered before have it
-- moved out of the referral source, their injury list (" [Injuries: ...]")
-- left behind.

alter table public.encounters add column if not exists chief_complaint text;

update public.encounters
   set chief_complaint = nullif(trim(regexp_replace(referral_source, '\s*\[Injuries:.*\]\s*$', '')), ''),
       referral_source = null
 where mci_incident_id is not null
   and chief_complaint is null
   and referral_source is not null;

create or replace function public.start_er_visit(
  p_visit jsonb,
  p_vitals jsonb default null,
  p_measurements jsonb default null,
  p_second_visit boolean default false,
  p_request_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_prior jsonb;
  v_patient uuid := nullif(p_visit ->> 'patient_id', '')::uuid;
  v_at timestamptz := coalesce(nullif(p_visit ->> 'timestamp', '')::timestamptz, now());
  v_open public.encounters%rowtype;
  v_icrc text := nullif(trim(coalesce(p_visit ->> 'icrc_id', '')), '');
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sign in to register a patient.' using errcode = '42501';
  end if;
  if not public.has_permission('create_encounter') then
    raise exception 'Registering an ER visit requires the create_encounter permission.'
      using errcode = '42501';
  end if;

  v_prior := public._pharmacy_request(p_request_id, 'er_visit');
  if v_prior is not null then
    return (select jsonb_build_object('id', e.id, 'icrc_id', e.icrc_id)
              from public.encounters e
             where e.id = (v_prior ->> 'result')::uuid);
  end if;

  if v_patient is null or not exists (select 1 from public.patients where id = v_patient) then
    raise exception 'Choose the patient first.';
  end if;
  if v_at > now() + interval '5 minutes' then
    raise exception 'The arrival time is in the future.' using hint = 'arrival_in_future';
  end if;

  if not coalesce(p_second_visit, false) then
    select * into v_open
      from public.encounters e
     where e.patient_id = v_patient
       and e.type = 'er'
       and e.discharge_date_time is null
       and e.cancelled_at is null
       and coalesce(e.is_no_show, false) = false
     order by e."timestamp" desc
     limit 1;
    if found then
      raise exception 'This patient already has an open ER visit.'
        using hint = 'open_er_visit', detail = v_open.id::text;
    end if;
  end if;

  if p_vitals is not null and not public.has_permission('record_vitals') then
    raise exception 'Recording vitals requires the record_vitals permission: leave them for the nurse.'
      using errcode = '42501';
  end if;
  if p_measurements is not null and not public.has_permission('record_anthropometrics') then
    raise exception 'Recording measurements requires the record_anthropometrics permission.'
      using errcode = '42501';
  end if;

  v_icrc := coalesce(v_icrc, public.next_icrc_id(public.hospital_day(v_at)));

  insert into public.encounters (
    patient_id, type, "timestamp", created_by, icrc_id, triage_level,
    casualty_tag, referral_source, referring_facility, arrival_mode,
    arrival_mobility, accompanied_by, service_line_id, er_room_id,
    chief_complaint
  ) values (
    v_patient, 'er', v_at, v_uid::text, v_icrc,
    nullif(p_visit ->> 'triage_level', '')::public.er_triage_level,
    nullif(p_visit ->> 'casualty_tag', ''),
    nullif(p_visit ->> 'referral_source', ''),
    nullif(trim(coalesce(p_visit ->> 'referring_facility', '')), ''),
    nullif(p_visit ->> 'arrival_mode', ''),
    nullif(p_visit ->> 'arrival_mobility', ''),
    nullif(p_visit ->> 'accompanied_by', ''),
    nullif(p_visit ->> 'service_line_id', '')::uuid,
    nullif(p_visit ->> 'er_room_id', '')::uuid,
    nullif(trim(coalesce(p_visit ->> 'chief_complaint', '')), '')
  )
  returning id into v_id;

  if p_vitals is not null then
    insert into public.vitals (
      patient_id, encounter_id, "timestamp", temperature, heart_rate,
      blood_pressure, spo2, created_by, taken_by, is_critical, critical_summary
    ) values (
      v_patient, v_id, v_at,
      nullif(p_vitals ->> 'temperature', '')::numeric,
      nullif(p_vitals ->> 'heart_rate', '')::int,
      nullif(p_vitals ->> 'blood_pressure', ''),
      nullif(p_vitals ->> 'spo2', '')::int,
      v_uid::text, v_uid::text,
      coalesce((p_vitals ->> 'is_critical')::boolean, false),
      nullif(p_vitals ->> 'critical_summary', '')
    );
  end if;

  if p_measurements is not null then
    insert into public.anthropometrics (
      patient_id, encounter_id, "timestamp", weight, height, muac,
      recorded_by_id, created_by
    ) values (
      v_patient, v_id, v_at,
      nullif(p_measurements ->> 'weight', '')::numeric,
      nullif(p_measurements ->> 'height', '')::numeric,
      nullif(p_measurements ->> 'muac', '')::numeric,
      v_uid::text, v_uid::text
    );
  end if;

  perform public._pharmacy_request_done(p_request_id, v_id);
  return jsonb_build_object('id', v_id, 'icrc_id', v_icrc);
end;
$$;

revoke all on function public.start_er_visit(jsonb, jsonb, jsonb, boolean, uuid) from public, anon;
grant execute on function public.start_er_visit(jsonb, jsonb, jsonb, boolean, uuid) to authenticated;

create or replace function public.mci_rapid_intake(p_incident_id uuid DEFAULT NULL::uuid, p_tag text DEFAULT NULL::text, p_gender text DEFAULT 'other'::text, p_age_years integer DEFAULT 30, p_unidentified_label text DEFAULT NULL::text, p_triage_level text DEFAULT 'immediate'::text, p_chief_complaint text DEFAULT NULL::text, p_systolic integer DEFAULT NULL::integer, p_diastolic integer DEFAULT NULL::integer, p_heart_rate integer DEFAULT NULL::integer, p_respiratory_rate integer DEFAULT NULL::integer, p_spo2 integer DEFAULT NULL::integer, p_conscious_level text DEFAULT NULL::text, p_injuries jsonb DEFAULT NULL::jsonb, p_event_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_incident_id uuid;
  v_event_id    uuid;
  v_tag         text;
  v_tag_prefix  text;
  v_seq         int;
  v_attempts    int := 0;
  v_patient_id  uuid;
  v_encounter_id uuid;
  v_dob         date;
  v_gender      public.gender;
  v_triage      public.er_triage_level;
  v_user_name   text;
  v_user_id     text;
  v_bp          text;
begin
  -- This function writes public.patients and public.encounters as its owner,
  -- so neither table's insert policy is consulted. Both require
  -- create_encounter, and so does this.
  if not public.has_permission('create_encounter') then
    raise exception
      'Permission denied: registering a casualty requires the create_encounter permission'
      using errcode = '42501';
  end if;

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

  -- Tag allocation.
  if p_tag is not null and trim(p_tag) <> '' then
    -- A tag off a paper triage card. Say which tag clashed; a raw duplicate-key
    -- error tells the person holding the card nothing they can act on.
    v_tag := upper(trim(p_tag));
    if v_incident_id is not null and exists (
      select 1
        from public.encounters
       where mci_incident_id = v_incident_id
         and upper(trim(casualty_tag)) = v_tag
    ) then
      raise exception
        'Casualty tag % is already in use in this MCI', v_tag
        using errcode = '23505';
    end if;
  elsif v_incident_id is not null then
    -- Bump until the tag is free. Without the exit condition a collision with a
    -- hand-typed tag rolled the increment back and regenerated the same tag
    -- forever; the loop is what lets the counter move past an occupied number.
    loop
      update public.mci_incidents
         set casualty_seq = casualty_seq + 1
       where id = v_incident_id
       returning casualty_seq into v_seq;

      v_tag := coalesce(v_tag_prefix, 'MCI-') || lpad(v_seq::text, 3, '0');

      exit when not exists (
        select 1
          from public.encounters
         where mci_incident_id = v_incident_id
           and upper(trim(casualty_tag)) = upper(trim(v_tag))
      );

      v_attempts := v_attempts + 1;
      if v_attempts >= 50 then
        raise exception
          'Could not allocate a free casualty tag for MCI % after % attempts',
          v_incident_id, v_attempts
          using errcode = '55000';
      end if;
    end loop;
  else
    -- No incident: encounters_mci_tag_uniq is partial on mci_incident_id, so
    -- nothing is enforced here and there is no collision to search for.
    v_tag := 'MCI-' || to_char(now(), 'DDMON') || '-' || lpad(floor(random() * 900 + 100)::text, 3, '0');
  end if;

  -- Estimate DOB from age (default Jan 1st of estimated year)
  v_dob := (date_trunc('year', now()) - (coalesce(p_age_years, 30) || ' years')::interval)::date;

  -- Map gender. Unrecognised input raises rather than quietly becoming 'other'.
  if nullif(trim(coalesce(p_gender, '')), '') is null then
    v_gender := 'other'::public.gender;
  else
    v_gender := public.gender_from_text(p_gender);
    if v_gender is null then
      raise exception 'Unknown gender %; expected one of %',
        p_gender, enum_range(null::public.gender)
        using errcode = '22P02';
    end if;
  end if;

  -- Map triage level. Unrecognised input raises: defaulting is what filed every
  -- GREEN casualty as RED. An absent level means untriaged, which the board
  -- already ranks first for review.
  if nullif(trim(coalesce(p_triage_level, '')), '') is null then
    v_triage := null;
  else
    v_triage := public.er_triage_level_from_text(p_triage_level);
    if v_triage is null then
      raise exception 'Unknown triage level %; expected one of %',
        p_triage_level, enum_range(null::public.er_triage_level)
        using errcode = '22P02';
    end if;
  end if;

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
    chief_complaint,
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
end $function$;
