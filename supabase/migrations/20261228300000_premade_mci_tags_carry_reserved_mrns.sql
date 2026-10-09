-- Pre-made MCI tags carry MRNs reserved when they are printed, so the tag
-- on a casualty's wrist is their record number from the first second.
--
-- Before an MCI the hospital prints a batch of tags. Each carries an MRN
-- taken from patient_mrn_seq like any other (next_patient_mrn), with its
-- check digit, held in mci_tag_stock as available. When a casualty arrives
-- the tag is scanned; mci_rapid_intake (or the ER form) registers them
-- through register_unidentified_patient with that MRN, and the tag becomes
-- assigned to them. Labs, the blood bank and pharmacy scan the tag as they
-- scan any band, with nothing typed.
--
-- The MRN trigger still issues every other MRN. It keeps a client-sent one
-- only when the registering function has vouched for it in this
-- transaction (app.reserved_mrn) and it is an available tag in stock.
--
-- A tag is never reused. An unused one that is lost or damaged is
-- cancelled, with a reason; its number is a gap, as serials without a check
-- digit already are. A damaged tag on a patient is not swapped for another
-- number: print a band, which carries the same MRN.
--
-- Stock is read by whoever opens the MCI portal; batches are generated and
-- tags cancelled by whoever may declare an MCI.

create table if not exists public.mci_tag_batches (
  id               uuid primary key default gen_random_uuid(),
  label            text not null check (trim(label) <> ''),
  tag_count        int not null check (tag_count between 1 and 1000),
  created_by       uuid references auth.users (id),
  created_by_name  text,
  created_at       timestamptz not null default now()
);

create table if not exists public.mci_tag_stock (
  mrn              text primary key check (public.mrn_is_valid(mrn)),
  batch_id         uuid not null references public.mci_tag_batches (id),
  status           text not null default 'available' check (status in ('available', 'assigned', 'cancelled')),
  patient_id       uuid references public.patients (id),
  assigned_at      timestamptz,
  assigned_by      uuid references auth.users (id),
  cancelled_at     timestamptz,
  cancelled_by     uuid references auth.users (id),
  cancel_reason    text,
  check ((status = 'assigned') = (patient_id is not null))
);

create index if not exists mci_tag_batches_created_by_idx on public.mci_tag_batches (created_by);
create index if not exists mci_tag_stock_batch_idx on public.mci_tag_stock (batch_id);
create index if not exists mci_tag_stock_patient_idx on public.mci_tag_stock (patient_id);
create index if not exists mci_tag_stock_assigned_by_idx on public.mci_tag_stock (assigned_by);
create index if not exists mci_tag_stock_cancelled_by_idx on public.mci_tag_stock (cancelled_by);

alter table public.mci_tag_batches enable row level security;
alter table public.mci_tag_stock enable row level security;

drop policy if exists mci_tag_batches_select on public.mci_tag_batches;
create policy mci_tag_batches_select on public.mci_tag_batches
  for select to authenticated
  using ((select public.has_permission('access_er_portal')) or (select public.has_permission('declare_mci')));

drop policy if exists mci_tag_stock_select on public.mci_tag_stock;
create policy mci_tag_stock_select on public.mci_tag_stock
  for select to authenticated
  using ((select public.has_permission('access_er_portal')) or (select public.has_permission('declare_mci')));

revoke all on public.mci_tag_batches, public.mci_tag_stock from anon;
revoke insert, update, delete on public.mci_tag_batches, public.mci_tag_stock from authenticated;
grant select on public.mci_tag_batches, public.mci_tag_stock to authenticated;

create or replace view public.mci_tag_batch_summary
with (security_invoker = true) as
select b.id, b.label, b.tag_count, b.created_by_name, b.created_at,
       count(*) filter (where s.status = 'available') as available,
       count(*) filter (where s.status = 'assigned') as assigned,
       count(*) filter (where s.status = 'cancelled') as cancelled
  from public.mci_tag_batches b
  left join public.mci_tag_stock s on s.batch_id = b.id
 group by b.id;

grant select on public.mci_tag_batch_summary to authenticated;
revoke all on public.mci_tag_batch_summary from anon;

-- ---------------------------------------------------------------------------
-- The MRN trigger keeps a reserved tag's number, and only that.
-- ---------------------------------------------------------------------------

create or replace function public.patients_issue_mrn()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if new.mrn is not null
     and new.mrn = nullif(current_setting('app.reserved_mrn', true), '')
     and exists (select 1 from public.mci_tag_stock s where s.mrn = new.mrn and s.status = 'available') then
    return new;
  end if;
  new.mrn := public.next_patient_mrn();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Generating and cancelling
-- ---------------------------------------------------------------------------

create or replace function public.generate_mci_tag_batch(p_count int, p_label text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_batch uuid;
begin
  if not public.has_permission('declare_mci') then
    raise exception 'Permission denied: printing MCI tags requires the declare_mci permission'
      using errcode = '42501';
  end if;
  if p_count is null or p_count < 1 or p_count > 1000 then
    raise exception 'A batch is 1 to 1000 tags, not %', p_count using errcode = '22023';
  end if;
  if nullif(trim(coalesce(p_label, '')), '') is null then
    raise exception 'Name the batch (where the tags will be kept)' using errcode = '22023';
  end if;

  insert into public.mci_tag_batches (label, tag_count, created_by, created_by_name)
  values (trim(p_label), p_count, auth.uid(), public.identity_actor_name())
  returning id into v_batch;

  insert into public.mci_tag_stock (mrn, batch_id)
  select public.next_patient_mrn(), v_batch from generate_series(1, p_count);

  return v_batch;
end;
$$;

create or replace function public.cancel_mci_tags(p_mrns text[], p_reason text)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n int;
begin
  if not public.has_permission('declare_mci') then
    raise exception 'Permission denied: cancelling MCI tags requires the declare_mci permission'
      using errcode = '42501';
  end if;
  if nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'Say why the tags are cancelled' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.mci_tag_stock
     where status = 'assigned'
       and mrn = any (array(select regexp_replace(x, '[\s-]', '', 'g') from unnest(p_mrns) x))
  ) then
    raise exception 'A tag on a patient is not cancelled; print that patient a band instead'
      using errcode = '55000';
  end if;
  update public.mci_tag_stock
     set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason = trim(p_reason)
   where status = 'available'
     and mrn = any (array(select regexp_replace(x, '[\s-]', '', 'g') from unnest(p_mrns) x));
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke execute on function public.generate_mci_tag_batch(int, text) from public, anon;
revoke execute on function public.cancel_mci_tags(text[], text) from public, anon;
grant execute on function public.generate_mci_tag_batch(int, text) to authenticated;
grant execute on function public.cancel_mci_tags(text[], text) to authenticated;

-- ---------------------------------------------------------------------------
-- register_unidentified_patient takes a reserved MRN. Otherwise unchanged
-- from 20261226100000. The four-argument form is dropped so there is one.
-- ---------------------------------------------------------------------------

drop function if exists public.register_unidentified_patient(text, int, text, uuid);

create or replace function public.register_unidentified_patient(
  p_gender          text,
  p_age_years       int,
  p_description     text default null,
  p_mci_incident_id uuid default null,
  p_reserved_mrn    text default null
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
  v_tag        record;
  v_reserved   text := nullif(regexp_replace(coalesce(p_reserved_mrn, ''), '[\s-]', '', 'g'), '');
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

  -- A pre-made tag: its MRN, reserved when the batch was printed, becomes
  -- this patient's. Only an available tag; an assigned one names its patient.
  if v_reserved is not null then
    select s.*, p.name as patient_name into v_tag
      from public.mci_tag_stock s left join public.patients p on p.id = s.patient_id
     where s.mrn = v_reserved
     for update of s;
    if not found then
      raise exception 'Tag % is not a pre-made tag of this hospital', v_reserved using errcode = '22023';
    end if;
    if v_tag.status = 'assigned' then
      raise exception 'Tag % is already on %', v_reserved, v_tag.patient_name using errcode = '23505';
    end if;
    if v_tag.status <> 'available' then
      raise exception 'Tag % was %; use another', v_reserved, v_tag.status using errcode = '55000';
    end if;
    perform set_config('app.reserved_mrn', v_reserved, true);
  end if;

  -- The name is set once the alias is known; it must not be empty meanwhile.
  insert into public.patients (
    mrn, name, date_of_birth, national_id, gender, phone_numbers,
    is_unidentified, dob_is_estimated, unidentified_label,
    created_via_rapid_intake, mci_incident_id, created_by,
    created_at, updated_at
  ) values (
    v_reserved, 'Unknown',
    (date_trunc('year', now()) - make_interval(years => p_age_years))::date,
    null, v_gender, '{}',
    true, true, nullif(trim(coalesce(p_description, '')), ''),
    true, p_mci_incident_id, auth.uid()::text,
    now(), now()
  ) returning id, mrn into v_patient_id, v_mrn;

  perform set_config('app.reserved_mrn', '', true);

  if v_reserved is not null then
    update public.mci_tag_stock
       set status = 'assigned', patient_id = v_patient_id, assigned_at = now(), assigned_by = auth.uid()
     where mrn = v_reserved;
  end if;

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

revoke execute on function public.register_unidentified_patient(text, int, text, uuid, text) from public, anon;
grant execute on function public.register_unidentified_patient(text, int, text, uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- mci_rapid_intake: a scanned pre-made tag registers the casualty under its
-- MRN. Otherwise unchanged from 20261226100000.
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
  v_reserved    text;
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

  -- A pre-made tag scanned at the door: its reserved MRN is the patient's,
  -- and the tag is the visit's casualty tag.
  select mrn into v_reserved from public.mci_tag_stock
   where mrn = regexp_replace(coalesce(p_tag, ''), '[\s-]', '', 'g');

  -- Tag allocation.
  if p_tag is not null and trim(p_tag) <> '' then
    -- A tag off a paper triage card. Say which tag clashed; a raw duplicate-key
    -- error tells the person holding the card nothing they can act on.
    v_tag := coalesce(v_reserved, upper(trim(p_tag)));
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
    v_incident_id,
    v_reserved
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

notify pgrst, 'reload schema';
