-- Migration: 20261231200000_an_er_visit_names_its_complaints.sql
-- Description: The ER desk registers a visit with complaints from the list,
-- and the modules they add go on the chart at once
-- (docs/presenting-complaints-design.md, phase 3).
--
-- 1. start_er_visit takes p_visit.complaints, in order, the first the main
--    one: [{"code": "TRAU_GSW", "detail": "L thigh, 2 h ago"},
--          {"detail": "fell from a roof"}]. A row is a coded complaint with
--    optional detail, or free text alone. An unknown code is kept as its
--    detail, or dropped when it has none: registration never fails over the
--    list. Without complaints the call behaves as before and keeps
--    p_visit.chief_complaint as typed.
--
-- 2. encounters.chief_complaint is composed from those rows, so the board
--    and its search read what they always read:
--    "Gunshot wound (L thigh, 2 h ago); fell from a roof". A confidential
--    complaint is written "Confidential complaint", without its detail:
--    encounters is read by every bench that names the patient, the
--    complaint rows only with the chart permission.
--
-- 3. p_visit.modules lists the modules the desk kept ticked. Each must be
--    one a picked complaint adds ('attach', never MHPSS), switched on, used
--    in the ER and open to this patient (the gender gate); anything else is
--    dropped silently, never refused. They are added after the insert, so
--    the service line's modules and Maternity from a pregnancy still
--    resolve as before, with module source 'complaint'.
--
-- 4. The module audit names the new source: "Added Trauma (complaint)".
--
-- Two internal helpers do 1-3, so the correction function of phase 4
-- writes complaints the same way. Neither is callable by a user.
--
-- DATABASE IMPACT
--   func    _write_encounter_complaints   new; definer, revoked from users
--   func    _add_complaint_modules        new; definer, revoked from users
--   func    start_er_visit                redefined from 20261222200006
--   func    encounters_audit_modules      redefined from 20261207200000
--   schema / RLS  no change
--   breaking  none; an old caller sends no complaints and is unaffected

-- ---------------------------------------------------------------------------
-- 1. A visit's complaints and the line they make
-- ---------------------------------------------------------------------------
create or replace function public._write_encounter_complaints(
  p_encounter uuid,
  p_complaints jsonb
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid  uuid := auth.uid();
  v_line text;
begin
  delete from public.encounter_complaints where encounter_id = p_encounter;

  with given as (
    select nullif(trim(coalesce(e ->> 'code', '')), '') as code,
           nullif(trim(coalesce(e ->> 'detail', '')), '') as detail,
           ord
      from jsonb_array_elements(
             case when jsonb_typeof(p_complaints) = 'array' then p_complaints else '[]'::jsonb end
           ) with ordinality as x(e, ord)
  ),
  known as (
    -- An unknown code keeps its detail as free text.
    select case when pc.code is not null then g.code end as code, g.detail, g.ord
      from given g
      left join public.presenting_complaints pc on pc.code = g.code
  ),
  kept as (
    -- A complaint picked twice counts once, where it was first picked.
    select distinct on (coalesce(code, 'free:' || ord)) code, detail, ord
      from known
     where code is not null or detail is not null
     order by coalesce(code, 'free:' || ord), ord
  )
  insert into public.encounter_complaints
    (encounter_id, complaint_code, detail, position, created_by)
  select p_encounter, code, detail, (row_number() over (order by ord) - 1)::smallint, v_uid
    from kept;

  select string_agg(part, '; ' order by first_position)
    into v_line
    from (
      select part, min(ec.position) as first_position
        from public.encounter_complaints ec
        left join public.presenting_complaints pc on pc.code = ec.complaint_code
        cross join lateral (
          select case
                   when pc.confidential then 'Confidential complaint'
                   when pc.code is null then ec.detail
                   else pc.name || coalesce(' (' || ec.detail || ')', '')
                 end as part
        ) p
       where ec.encounter_id = p_encounter
       group by part
    ) parts;

  return v_line;
end;
$$;

comment on function public._write_encounter_complaints(uuid, jsonb) is
  'Replaces a visit''s complaints with the given [{code, detail}] and returns '
  'the one-line summary for encounters.chief_complaint. Internal.';

-- ---------------------------------------------------------------------------
-- 2. The modules the complaints add
-- ---------------------------------------------------------------------------
create or replace function public._add_complaint_modules(
  p_encounter uuid,
  p_modules jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc     public.encounters%rowtype;
  v_gender  public.gender;
  v_add     text[];
  v_sources jsonb;
  v_key     text;
begin
  select * into v_enc from public.encounters where id = p_encounter;
  if not found then
    return;
  end if;
  select gender into v_gender from public.patients where id = v_enc.patient_id;

  select coalesce(array_agg(distinct m.key), '{}')
    into v_add
    from jsonb_array_elements_text(
           case when jsonb_typeof(p_modules) = 'array' then p_modules else '[]'::jsonb end
         ) as asked(key)
    join public.clinical_modules m on m.key = asked.key
   where m.is_active
     and v_enc.type::text = any (m.services)
     and (cardinality(m.genders) = 0
          or v_gender = any (m.genders)
          or v_gender = 'other')
     and m.key <> 'mhpss'
     and exists (
       select 1
         from public.encounter_complaints ec
         join public.presenting_complaint_modules pcm
           on pcm.complaint_code = ec.complaint_code
        where ec.encounter_id = p_encounter
          and pcm.module_key = m.key
          and pcm.mode = 'attach'
     )
     and not (m.key = any (coalesce(v_enc.modules, '{}')));

  if cardinality(v_add) = 0 then
    return;
  end if;

  v_sources := coalesce(v_enc.module_sources, '{}'::jsonb);
  foreach v_key in array v_add loop
    v_sources := v_sources || jsonb_build_object(v_key, 'complaint');
  end loop;

  update public.encounters
     set modules = coalesce(modules, '{}') || v_add,
         module_sources = v_sources
   where id = p_encounter;
end;
$$;

comment on function public._add_complaint_modules(uuid, jsonb) is
  'Adds the asked modules a visit''s complaints add (attach, never MHPSS), '
  'switched on, used for the visit and open to the patient; drops the rest. '
  'Internal.';

revoke all on function public._write_encounter_complaints(uuid, jsonb) from public, anon, authenticated;
revoke all on function public._add_complaint_modules(uuid, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Registering an ER visit (from 20261222200006)
-- ---------------------------------------------------------------------------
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
  v_line text;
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

  -- The complaints, and the line the board reads, composed from them.
  if jsonb_typeof(p_visit -> 'complaints') = 'array'
     and jsonb_array_length(p_visit -> 'complaints') > 0 then
    v_line := public._write_encounter_complaints(v_id, p_visit -> 'complaints');
    update public.encounters set chief_complaint = v_line where id = v_id;
    perform public._add_complaint_modules(v_id, p_visit -> 'modules');
  end if;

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

-- ---------------------------------------------------------------------------
-- 4. The audit entry names the complaint (from 20261207200000)
-- ---------------------------------------------------------------------------
create or replace function public.encounters_audit_modules()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_before  text[] := case when tg_op = 'UPDATE' then coalesce(old.modules, '{}') else '{}' end;
  v_added   text[];
  v_removed text[];
  v_parts   text[] := '{}';
  v_uid     uuid := auth.uid();
  v_name    text;
begin
  select coalesce(array_agg(k order by k), '{}') into v_added
    from unnest(new.modules) k where not (k = any (v_before));
  select coalesce(array_agg(k order by k), '{}') into v_removed
    from unnest(v_before) k where not (k = any (new.modules));

  if cardinality(v_added) = 0 and cardinality(v_removed) = 0 then
    return null;
  end if;

  if cardinality(v_added) > 0 then
    v_parts := v_parts || ('Added ' || (
      select string_agg(
               coalesce(m.name, k) || ' (' ||
               case new.module_sources->>k
                 when 'line' then 'service line'
                 when 'record' then 'patient record'
                 when 'suggested' then 'suggestion'
                 when 'complaint' then 'complaint'
                 else 'by hand'
               end ||
               coalesce(': ' || nullif(trim(new.module_reasons->>k), ''), '') ||
               ')', ', ' order by k)
        from unnest(v_added) k
        left join public.clinical_modules m on m.key = k));
  end if;
  if cardinality(v_removed) > 0 then
    v_parts := v_parts || ('Took off ' || (
      select string_agg(coalesce(m.name, k), ', ' order by k)
        from unnest(v_removed) k
        left join public.clinical_modules m on m.key = k));
  end if;

  if v_uid is not null then
    select name into v_name from public.profiles where id = v_uid;
  end if;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name,
     action, reason, changes)
  values
    ('encounters', new.id::text, 'modules_' || gen_random_uuid()::text, now(),
     coalesce(v_uid::text, 'system'), coalesce(v_name, 'System'),
     'modules', array_to_string(v_parts, '; '),
     jsonb_build_object('modules', jsonb_build_object(
       'from', array_to_string(v_before, ', '),
       'to', array_to_string(new.modules, ', '))));
  return null;
end;
$$;
