-- Single MCI declaration with one or multiple incidents (events).
-- Reverses the multi-live-incident experiment: the system keeps exactly one
-- live MCI, but that MCI can carry multiple concurrent incidents (e.g. a
-- blast plus a later road-traffic event during the same MCI).
--
-- 1. Restores the single-live-MCI guard in declare_mci_incident.
-- 2. Adds public.mci_events: child incidents belonging to the live MCI.
-- 3. RPC add_mci_event(p_name, p_incident_type, p_notes): adds an incident to
--    the live MCI; raises when no MCI is live.
-- 4. mci_rapid_intake gains p_event_id to attribute a casualty to a specific
--    incident of the live MCI (default: the MCI's most recent incident).

create or replace function public.declare_mci_incident(
  p_name text,
  p_incident_type text default 'other',
  p_notes text default null
) returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_incident_id uuid;
  v_user_id     uuid;
  v_user_name   text;
  v_prefix      text;
begin
  if not public.has_permission('declare_mci') then
    raise exception 'Permission denied: declare_mci required' using errcode = '42501';
  end if;

  if exists (select 1 from public.mci_incidents where stood_down_at is null) then
    raise exception 'A live MCI incident is already active';
  end if;

  v_user_id := auth.uid();
  select coalesce(raw_user_meta_data->>'full_name', email, 'Unknown')
    into v_user_name
    from auth.users
   where id = v_user_id;

  v_prefix := upper('MCI-' || to_char(now(), 'DDMON') || '-');

  insert into public.mci_incidents (
    name,
    incident_type,
    notes,
    tag_prefix,
    casualty_seq,
    declared_at,
    declared_by_id,
    declared_by
  ) values (
    trim(p_name),
    p_incident_type::public.mci_incident_type,
    nullif(trim(p_notes), ''),
    v_prefix,
    0,
    now(),
    v_user_id,
    coalesce(v_user_name, 'Staff')
  ) returning id into v_incident_id;

  -- The declaration's first incident is recorded as an event of the MCI.
  insert into public.mci_events (mci_incident_id, name, incident_type, notes, declared_by_id, declared_by)
  values (
    v_incident_id,
    trim(p_name),
    p_incident_type::public.mci_incident_type,
    nullif(trim(p_notes), ''),
    v_user_id,
    coalesce(v_user_name, 'Staff')
  );

  return v_incident_id;
end $$;

grant execute on function public.declare_mci_incident(text, text, text) to authenticated;

-- Child incidents (events) belonging to an MCI.
create table if not exists public.mci_events (
  id              uuid primary key default gen_random_uuid(),
  mci_incident_id uuid not null references public.mci_incidents(id) on delete cascade,
  name            text not null,
  incident_type   public.mci_incident_type not null default 'other',
  notes           text,
  declared_at     timestamptz not null default now(),
  declared_by_id  uuid references auth.users(id),
  declared_by     text not null default 'Staff'
);

create index if not exists mci_events_incident_idx on public.mci_events (mci_incident_id);

alter table public.mci_events replica identity full;
do $$ begin
  alter publication supabase_realtime add table public.mci_events;
exception
  when duplicate_object then null;
end $$;

-- RLS: read/write for authenticated users, matching mci_incidents policy style.
alter table public.mci_events enable row level security;

drop policy if exists mci_events_select on public.mci_events;
drop policy if exists mci_events_write on public.mci_events;
create policy mci_events_select on public.mci_events
  for select to authenticated using (true);
create policy mci_events_write on public.mci_events
  for all to authenticated using (true) with check (true);

-- RPC: add an incident to the live MCI.
create or replace function public.add_mci_event(
  p_name text,
  p_incident_type text default 'other',
  p_notes text default null
) returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_mci_id   uuid;
  v_user_id  uuid;
  v_user_name text;
  v_event_id uuid;
begin
  if not public.has_permission('declare_mci') then
    raise exception 'Permission denied: declare_mci required' using errcode = '42501';
  end if;

  select id into v_mci_id
    from public.mci_incidents
   where stood_down_at is null
   order by declared_at desc
   limit 1;

  if v_mci_id is null then
    raise exception 'No live MCI to add an incident to';
  end if;

  v_user_id := auth.uid();
  select coalesce(raw_user_meta_data->>'full_name', email, 'Unknown')
    into v_user_name
    from auth.users
   where id = v_user_id;

  insert into public.mci_events (mci_incident_id, name, incident_type, notes, declared_by_id, declared_by)
  values (
    v_mci_id,
    trim(p_name),
    p_incident_type::public.mci_incident_type,
    nullif(trim(p_notes), ''),
    v_user_id,
    coalesce(v_user_name, 'Staff')
  )
  returning id into v_event_id;

  return v_event_id;
end $$;

grant execute on function public.add_mci_event(text, text, text) to authenticated;

-- Attribute encounters to a specific event of their MCI.
alter table public.encounters
  add column if not exists mci_event_id uuid references public.mci_events(id) on delete set null;
create index if not exists encounters_mci_event_idx on public.encounters (mci_event_id);

-- mci_rapid_intake (latest fixed version) with per-event attribution.
-- Drop the old 14-arg overload so the new 15-arg (p_event_id) version is
-- the only one, avoiding ambiguous call resolution.
drop function if exists public.mci_rapid_intake(
  uuid, text, text, int, text, text, text, int, int, int, int, int, text, text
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
  p_injuries text default null,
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
    created_by
  ) values (
    v_patient_id,
    'er'::public.service_type,
    now(),
    v_triage,
    v_incident_id,
    v_event_id,
    v_tag,
    nullif(trim(coalesce(p_chief_complaint, '') || case when p_injuries is not null and trim(p_injuries) <> '' then ' [Injuries: ' || trim(p_injuries) || ']' else '' end), ''),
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
  uuid, text, text, int, text, text, text, int, int, int, int, int, text, text, uuid
) to authenticated;