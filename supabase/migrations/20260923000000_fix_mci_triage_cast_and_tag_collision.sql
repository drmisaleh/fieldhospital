-- Migration: 20260923000000_fix_mci_triage_cast_and_tag_collision.sql
--
-- Two defects in the MCI intake path, both silent, both worst under load.
--
-- 1. Every GREEN casualty was recorded as RED.
--
--    mci_rapid_intake resolved the triage level with
--        lower(trim(p_triage_level))::public.er_triage_level
--    but the enum label is camelCase -- 'nonUrgent' (20260822193000_enums.sql:29).
--    lower() turns the client's 'nonUrgent' into 'nonurgent', which is not a
--    label, so the cast raised invalid_text_representation, the surrounding
--    `exception when others` swallowed it, and the fallback wrote 'immediate'.
--    The other four labels are already lowercase and round-tripped fine, which
--    is why it went unseen: only the minor casualties were mis-filed, and only
--    ever upward. Present in every definition since 20260919300000.
--
--    Fixed by resolving against the enum's own labels, case-insensitively, so
--    the mapping cannot drift from the type again. An unrecognised value now
--    RAISES rather than defaulting: a failed registration is visible and can be
--    retried, whereas a casualty silently filed under the wrong colour is not.
--    Same treatment for gender, which had the identical construct and would
--    have broken the moment a label was added with a capital in it.
--
--    Records already written cannot be repaired. Nothing stored the value the
--    client sent -- triage_events logs what landed in encounters.triage_level,
--    which was already 'immediate' -- so a true RED and a mis-filed GREEN are
--    indistinguishable after the fact. Any incident run before this migration
--    has to be re-triaged by a person.
--
-- 2. A single tag collision wedged auto-tagging for the rest of the incident.
--
--    The auto path incremented mci_incidents.casualty_seq and built the tag
--    from it, with no check that the tag was free. When it collided with a
--    paper tag someone had typed earlier, the insert violated
--    encounters_mci_tag_uniq (20260919100000:56) and the whole function rolled
--    back -- including the counter increment. The next call incremented to the
--    same number and produced the same colliding tag. Auto-tagging stayed dead
--    until somebody edited casualty_seq by hand, mid-incident, in SQL.
--
--    Fixed with a bounded search: bump the counter until the tag is unused, up
--    to 50 attempts, then raise. The `update ... returning` holds the row lock
--    on mci_incidents for the rest of the transaction, so concurrent auto-tag
--    callers still serialise and cannot allocate the same number.
--
--    A duplicate tag typed by hand now raises a message naming the tag instead
--    of a raw 23505. It does NOT return the existing casualty: making the call
--    idempotent would change what the RPC returns and is a separate decision.
--
-- References: docs/mci-mode-design.md

-- ---------------------------------------------------------------------------
-- Enum resolution, derived from the type rather than restated alongside it.
-- ---------------------------------------------------------------------------

-- Returns null when the text matches no label. Callers decide what that means;
-- they must not assume a default, which is how defect 1 stayed hidden.
create or replace function public.er_triage_level_from_text(p_value text)
returns public.er_triage_level
language sql
stable
as $$
  select l
    from unnest(enum_range(null::public.er_triage_level)) as l
   where lower(l::text) = lower(trim(p_value))
   limit 1;
$$;

create or replace function public.gender_from_text(p_value text)
returns public.gender
language sql
stable
as $$
  select g
    from unnest(enum_range(null::public.gender)) as g
   where lower(g::text) = lower(trim(p_value))
   limit 1;
$$;

comment on function public.er_triage_level_from_text(text) is
  'Case-insensitive lookup of an er_triage_level label. Null when unmatched. '
  'Use this rather than casting: lower(x)::er_triage_level cannot resolve the '
  'camelCase label nonUrgent and silently mis-filed every GREEN casualty as RED.';

-- ---------------------------------------------------------------------------
-- mci_rapid_intake: correct enum resolution, collision-safe tag allocation.
-- Body is otherwise unchanged from 20260920400000.
-- ---------------------------------------------------------------------------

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

-- ---------------------------------------------------------------------------
-- enroll_encounter_in_mci: same tag allocation defect, same fix.
-- Body is otherwise unchanged from 20260919800000.
-- ---------------------------------------------------------------------------

create or replace function public.enroll_encounter_in_mci(
  p_encounter_id uuid,
  p_incident_id  uuid default null,
  p_tag          text default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_incident_id uuid;
  v_tag_prefix  text;
  v_seq         int;
  v_attempts    int := 0;
  v_tag         text;
  v_encounter   record;
begin
  -- Validate caller permission
  if not (
    public.has_permission('triage_patient') or
    public.has_permission('declare_mci') or
    public.has_permission('create_encounter')
  ) then
    raise exception 'Permission denied: triage_patient, declare_mci, or create_encounter required' using errcode = '42501';
  end if;

  -- Resolve active incident if not passed. Ordered so that the row picked here
  -- is the same one mci_rapid_intake would pick, rather than whichever the
  -- planner happened to return first.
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

  if v_incident_id is null then
    raise exception 'No active MCI incident found' using errcode = 'P0002';
  end if;

  -- Lock and verify encounter
  select * into v_encounter from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % not found', p_encounter_id using errcode = 'P0002';
  end if;

  -- Tag allocation; see the header note on the wedge this loop prevents.
  -- The encounter being enrolled is excluded from the collision search, so
  -- re-enrolling one that already carries its own tag is not a clash with itself.
  if p_tag is not null and trim(p_tag) <> '' then
    v_tag := upper(trim(p_tag));
    if exists (
      select 1
        from public.encounters
       where mci_incident_id = v_incident_id
         and id <> p_encounter_id
         and upper(trim(casualty_tag)) = v_tag
    ) then
      raise exception
        'Casualty tag % is already in use in this MCI', v_tag
        using errcode = '23505';
    end if;
  else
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
           and id <> p_encounter_id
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
  end if;

  -- Update encounter with MCI UUID and disaster casualty tag
  update public.encounters
     set mci_incident_id = v_incident_id,
         casualty_tag = v_tag
   where id = p_encounter_id;

  return jsonb_build_object(
    'encounter_id', p_encounter_id,
    'incident_id', v_incident_id,
    'casualty_tag', v_tag
  );
end $$;

grant execute on function public.enroll_encounter_in_mci(uuid, uuid, text) to authenticated;

-- Notify PostgREST to reload schema cache
notify pgrst, 'reload schema';
