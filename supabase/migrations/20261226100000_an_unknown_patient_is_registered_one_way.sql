-- An unknown patient is registered one way, and gets an alias that is never
-- issued twice.
--
-- Before this, the two ways in made their own temporary identities:
--
--   * MCI intake (mci_rapid_intake) named the patient after the casualty tag,
--     and with no live incident made the tag up as MCI-DDMON-<random 100-999>.
--   * The ER registration form built UND-DDMON-<millis % 900> in the app,
--     named the patient after it and wrote it into national_id. Two unknowns
--     registered in the same day could share it, and a made-up string sat in
--     the field a later search by national ID reads.
--
-- Now both call register_unidentified_patient, which creates the patient
-- (the MRN trigger issues the record number, as for anyone) and issues an
-- alias from one sequence that is never reset: UNKNOWN 0154. The alias is
-- what staff say out loud; the MRN is still what labels, tubes and blood
-- units carry. A typed casualty tag stays on the visit, where it was.
--
-- patient_identifiers keeps every identity a record has been given. Step one
-- writes aliases only; identification and merge add their own kinds later.
-- A row is never deleted and never rewritten. Its patient_id may move (a
-- merge repoints every patient_id column), issued_to_patient_id does not, so
-- an alias still says which record it was first given to.
--
-- Existing unknowns get an alias but keep their name; renaming a patient
-- mid-care is not this migration's call. Made-up UND- national IDs are
-- cleared (the same tag is on the visit as casualty_tag).

-- ---------------------------------------------------------------------------
-- Identifiers
-- ---------------------------------------------------------------------------

create table if not exists public.patient_identifiers (
  id                    uuid primary key default gen_random_uuid(),
  patient_id            uuid not null references public.patients (id),
  issued_to_patient_id  uuid not null references public.patients (id),
  kind                  text not null check (kind in ('alias')),
  value                 text not null check (trim(value) <> ''),
  issued_at             timestamptz not null default now(),
  issued_by             uuid references auth.users (id),
  retired_at            timestamptz
);

comment on table public.patient_identifiers is
  'Every identity a patient record has been given (alias, later retired MRNs '
  'and previous names). Never deleted or rewritten; patient_id follows merges, '
  'issued_to_patient_id does not.';

create unique index if not exists patient_identifiers_value_uniq
  on public.patient_identifiers (kind, upper(value));
create index if not exists patient_identifiers_patient_idx
  on public.patient_identifiers (patient_id);

alter table public.patient_identifiers enable row level security;

-- Visible with the patient: the patients policy decides.
drop policy if exists patient_identifiers_select on public.patient_identifiers;
create policy patient_identifiers_select on public.patient_identifiers
  for select to authenticated
  using (exists (select 1 from public.patients p where p.id = patient_id));

revoke all on public.patient_identifiers from anon;
revoke insert, update, delete on public.patient_identifiers from authenticated;
grant select on public.patient_identifiers to authenticated;

create or replace function public.patient_identifiers_keep()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'A patient identifier is never deleted; retire it instead'
      using errcode = '42501';
  end if;
  if new.kind is distinct from old.kind
     or new.value is distinct from old.value
     or new.issued_to_patient_id is distinct from old.issued_to_patient_id
     or new.issued_at is distinct from old.issued_at
     or new.issued_by is distinct from old.issued_by then
    raise exception 'A patient identifier is never rewritten; only its patient (on merge) and retirement change'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists patient_identifiers_keep on public.patient_identifiers;
create trigger patient_identifiers_keep
  before update or delete on public.patient_identifiers
  for each row execute function public.patient_identifiers_keep();

-- ---------------------------------------------------------------------------
-- Alias issuing
-- ---------------------------------------------------------------------------

create sequence if not exists public.patient_alias_seq start 1;
revoke all on sequence public.patient_alias_seq from public, anon, authenticated;

-- The database's own: issues the next alias to [p_patient_id] and returns it.
create or replace function public.issue_patient_alias(p_patient_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n     bigint;
  v_alias text;
begin
  -- A sequence never hands a number out twice; the loop only steps past a
  -- value someone inserted by hand.
  loop
    v_n := nextval('public.patient_alias_seq');
    v_alias := 'UNKNOWN ' || lpad(v_n::text, greatest(4, length(v_n::text)), '0');
    exit when not exists (
      select 1 from public.patient_identifiers
       where kind = 'alias' and upper(value) = v_alias
    );
  end loop;

  insert into public.patient_identifiers (patient_id, issued_to_patient_id, kind, value, issued_by)
  values (p_patient_id, p_patient_id, 'alias', v_alias, auth.uid());

  return v_alias;
end;
$$;

revoke execute on function public.issue_patient_alias(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- register_unidentified_patient
-- ---------------------------------------------------------------------------

create or replace function public.register_unidentified_patient(
  p_gender          text,
  p_age_years       int,
  p_description     text default null,
  p_mci_incident_id uuid default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_gender     public.gender;
  v_patient_id uuid;
  v_alias      text;
  v_mrn        text;
begin
  -- Writes public.patients as its owner; the table's insert policy asks for
  -- create_encounter, and so does this.
  if not public.has_permission('create_encounter') then
    raise exception
      'Permission denied: registering a patient requires the create_encounter permission'
      using errcode = '42501';
  end if;

  -- Sex and age are asked, never assumed (325c7bf). "Not known" is 'other'.
  v_gender := public.gender_from_text(p_gender);
  if v_gender is null then
    raise exception 'Unknown gender %; expected one of %',
      p_gender, enum_range(null::public.gender)
      using errcode = '22P02';
  end if;
  if p_age_years is null or p_age_years < 0 or p_age_years > 130 then
    raise exception 'An estimated age in years (0-130) is required, not %', p_age_years
      using errcode = '22023';
  end if;

  if p_mci_incident_id is not null
     and not exists (select 1 from public.mci_incidents where id = p_mci_incident_id) then
    raise exception 'MCI % not found', p_mci_incident_id using errcode = '23503';
  end if;

  -- The name is set once the alias is known; it must not be empty meanwhile.
  insert into public.patients (
    name, date_of_birth, national_id, gender, phone_numbers,
    is_unidentified, dob_is_estimated, unidentified_label,
    created_via_rapid_intake, mci_incident_id, created_by,
    created_at, updated_at
  ) values (
    'Unknown',
    (date_trunc('year', now()) - make_interval(years => p_age_years))::date,
    null, v_gender, '{}',
    true, true, nullif(trim(coalesce(p_description, '')), ''),
    true, p_mci_incident_id, auth.uid()::text,
    now(), now()
  ) returning id, mrn into v_patient_id, v_mrn;

  v_alias := public.issue_patient_alias(v_patient_id);

  update public.patients
     set name = initcap(v_alias)
   where id = v_patient_id;

  return jsonb_build_object(
    'patient_id', v_patient_id,
    'alias', v_alias,
    'mrn', v_mrn
  );
end;
$$;

revoke execute on function public.register_unidentified_patient(text, int, text, uuid) from public, anon;
grant execute on function public.register_unidentified_patient(text, int, text, uuid) to authenticated;

comment on function public.register_unidentified_patient(text, int, text, uuid) is
  'Creates an unidentified patient with an MRN and a never-reused alias '
  '(UNKNOWN 0154). Both the ER form and MCI intake register unknowns here.';

-- ---------------------------------------------------------------------------
-- mci_rapid_intake: the patient comes from register_unidentified_patient.
-- Otherwise unchanged from 20261222200006, except that with no live incident
-- and no typed tag the casualty tag is the alias, not a random number.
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
  v_registered  jsonb;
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
  end if;
  -- No incident and no typed tag: the alias stands in for the tag, below.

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

  -- 1. Create Patient: an empty sex is "not known", as the intake has always read it.
  v_registered := public.register_unidentified_patient(
    coalesce(nullif(trim(coalesce(p_gender, '')), ''), 'other'),
    coalesce(p_age_years, 30),
    p_unidentified_label,
    v_incident_id
  );
  v_patient_id := (v_registered->>'patient_id')::uuid;
  v_tag := coalesce(v_tag, v_registered->>'alias');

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
    'alias', v_registered->>'alias',
    'incident_id', v_incident_id,
    'event_id', v_event_id
  );
end $$;

revoke execute on function public.mci_rapid_intake(
  uuid, text, text, int, text, text, text, int, int, int, int, int, text, jsonb, uuid
) from public, anon;
grant execute on function public.mci_rapid_intake(
  uuid, text, text, int, text, text, text, int, int, int, int, int, text, jsonb, uuid
) to authenticated;

-- ---------------------------------------------------------------------------
-- Backfill
-- ---------------------------------------------------------------------------

-- Every unknown still awaiting identification gets an alias, oldest first.
do $$
declare
  r record;
begin
  for r in
    select p.id
      from public.patients p
     where p.is_unidentified
       and not p.is_merged
       and not exists (
         select 1 from public.patient_identifiers i
          where i.patient_id = p.id and i.kind = 'alias'
       )
     order by p.created_at, p.id
  loop
    perform public.issue_patient_alias(r.id);
  end loop;
end $$;

-- The ER form wrote its made-up tag into national_id. The tag is on the
-- visit as casualty_tag; the national ID was never known.
update public.patients
   set national_id = null,
       updated_at = now()
 where national_id ~ '^UND-'
   and (is_unidentified or is_merged or created_via_rapid_intake);

notify pgrst, 'reload schema';
