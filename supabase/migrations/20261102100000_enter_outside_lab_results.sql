-- Migration: 20261102100000_enter_outside_lab_results.sql
-- Description: A clinician records lab results from an outside laboratory,
--              in one call that saves all of it or none of it.
--
-- A patient arrives with a district hospital's printout, or a referral
-- letter with last week's bloods. Those values belong on the flowsheet,
-- marked as from outside: which facility, and when the specimen was drawn.
--
-- WHAT IS ADDED
--
--   lab_results.is_external, external_facility, external_collected_at
--     where a result came from. reported_at is the collection time, so the
--     flowsheet and trends place it when it was drawn and the flag is judged
--     at the patient's age then; created_at and reported_by say who entered
--     it, and when.
--
--   record_outside_lab_results(p_action, p_results)
--     the only way in. It needs create_clinical_plan, as raising an order
--     from the chart does. It files the order under one "Outside results"
--     plan per encounter (actions.plan_id is required, and these orders are
--     no plan's work), marks the order and every value external, and saves
--     the order and its values together: a value that fails leaves no empty
--     order behind.
--
-- WHAT IS NOT CHANGED
--
--   No policy on actions or lab_results is widened. The bench keeps
--   enter_lab_results for writing results; a clinician writes outside ones
--   only through the function, and cannot edit or delete them afterwards -
--   lab_results keeps its history, as it does for the bench.
--
--   evaluate_lab_flag keeps working out the flag from the catalog, with one
--   change: a numeric result with nothing to judge it against - an unlisted
--   test entered without a range - keeps the flag it was entered with,
--   rather than reading as normal.
--
-- DATABASE IMPACT
--   schema   three nullable/defaulted columns on lab_results; one index
--   function record_outside_lab_results (definer, refuses anon);
--            evaluate_lab_flag (one branch)
--   RLS      no change
--   breaking none; the app sends the new columns only for outside results

-- ---------------------------------------------------------------------------
-- 1. Where a result came from
-- ---------------------------------------------------------------------------
alter table public.lab_results
  add column if not exists is_external boolean not null default false,
  add column if not exists external_facility text,
  add column if not exists external_collected_at timestamptz;

create index if not exists lab_results_external_idx
  on public.lab_results (patient_id, is_external)
  where is_external = true;

-- ---------------------------------------------------------------------------
-- 2. Recording them
--
-- p_action is the order as the app writes an actions row (patient_id,
-- encounter_id, title, description, details); p_results the values as it
-- writes lab_results rows. The function sets everything that says who,
-- where and when, whatever the caller sent.
-- ---------------------------------------------------------------------------
create or replace function public.record_outside_lab_results(
  p_action  jsonb,
  p_results jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_patient   uuid := nullif(p_action ->> 'patient_id', '')::uuid;
  v_encounter uuid := nullif(p_action ->> 'encounter_id', '')::uuid;
  v_details   jsonb := coalesce(p_action -> 'details', '{}'::jsonb);
  v_facility  text := nullif(btrim(coalesce(v_details ->> 'externalFacility', '')), '');
  v_collected timestamptz := nullif(v_details ->> 'externalCollectedAt', '')::timestamptz;
  v_name      text;
  v_plan      uuid;
  v_id        uuid;
begin
  if not public.has_permission('create_clinical_plan') then
    raise exception 'You do not have permission to record outside lab results.'
      using errcode = '42501';
  end if;
  if v_facility is null then
    raise exception 'Name the facility that ran the tests.' using errcode = '22023';
  end if;
  if v_collected is null then
    raise exception 'Say when the specimen was collected.' using errcode = '22023';
  end if;
  if v_collected > now() + interval '5 minutes' then
    raise exception 'A specimen cannot have been collected in the future.'
      using errcode = '22023';
  end if;
  if jsonb_typeof(p_results) is distinct from 'array'
     or jsonb_array_length(p_results) = 0 then
    raise exception 'Enter at least one value.' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.encounters
     where id = v_encounter and patient_id = v_patient
  ) then
    raise exception 'Encounter % was not found for this patient.', v_encounter
      using errcode = 'P0002';
  end if;
  if exists (
    select 1 from public.patients
     where id = v_patient and date_of_birth is not null
       and v_collected::date < date_of_birth
  ) then
    raise exception 'The specimen cannot have been collected before the patient was born.'
      using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = v_uid;

  -- One plan per encounter holds its outside results. It is complete from
  -- the start: nothing in it is waiting on anyone.
  select id into v_plan
    from public.plans
   where encounter_id = v_encounter
     and plan_type = 'custom'
     and title = 'Outside results'
   order by created_at
   limit 1;
  if v_plan is null then
    insert into public.plans
      (patient_id, encounter_id, title, plan_type, summary,
       created_by_id, status)
    values
      (v_patient, v_encounter, 'Outside results', 'custom',
       'Results from outside laboratories, entered from their reports.',
       v_uid::text, 'completed')
    returning id into v_plan;
  end if;

  insert into public.actions
    (patient_id, encounter_id, plan_id, requested_by_id, priority, status,
     category, title, description, details)
  values
    (v_patient, v_encounter, v_plan, v_uid::text, 'routine', 'completed',
     'laboratory',
     coalesce(nullif(btrim(p_action ->> 'title'), ''), 'Outside lab'),
     nullif(btrim(coalesce(p_action ->> 'description', '')), ''),
     v_details || jsonb_build_object(
       'isExternal',          true,
       'externalFacility',    v_facility,
       'externalCollectedAt', to_jsonb(v_collected),
       'collectedAt',         to_jsonb(v_collected),
       'completedAt',         to_jsonb(v_collected),
       'requestedBy',         coalesce(v_name, 'Clinician')
     ))
  returning id into v_id;

  insert into public.lab_results
    (action_id, patient_id, encounter_id, component_id, component_code,
     component_name, unit, numeric_value, text_value, ref_range_low,
     ref_range_high, ref_range_text, flag, status, reported_by, reported_at,
     is_external, external_facility, external_collected_at)
  select v_id, v_patient, v_encounter, r.component_id, r.component_code,
         r.component_name, r.unit, r.numeric_value, r.text_value,
         r.ref_range_low, r.ref_range_high, r.ref_range_text,
         coalesce(r.flag, 'normal'), 'final', v_uid, v_collected,
         true, v_facility, v_collected
    from jsonb_populate_recordset(null::public.lab_results, p_results) r;

  return v_id;
end;
$$;

comment on function public.record_outside_lab_results(jsonb, jsonb) is
  'Records an outside laboratory''s results for a patient: one completed, '
  'external lab order under the encounter''s "Outside results" plan, and its '
  'values, together. Needs create_clinical_plan.';

revoke execute on function public.record_outside_lab_results(p_action jsonb, p_results jsonb) from public, anon;
grant execute on function public.record_outside_lab_results(p_action jsonb, p_results jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. A value with nothing to judge it against keeps its flag
--
-- As 20261020100000, with one branch added before the final judgement.
-- ---------------------------------------------------------------------------
create or replace function public.evaluate_lab_flag()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_component public.lab_test_components;
  v_band      public.lab_component_ranges;
  v_sex       text;
  v_age_days  int;
  v_low       numeric;
  v_high      numeric;
  v_clow      numeric;
  v_chigh     numeric;
begin
  if new.numeric_value is null then
    return new;
  end if;
  if new.component_id is not null then
    select * into v_component from public.lab_test_components where id = new.component_id;
  end if;
  select gender::text, (coalesce(new.reported_at, now())::date - date_of_birth)
    into v_sex, v_age_days
    from public.patients where id = new.patient_id;

  if v_component.id is not null and v_age_days is not null then
    select * into v_band
      from public.lab_component_ranges r
     where r.component_id = v_component.id
       and v_age_days >= r.min_age_days
       and (r.max_age_days is null or v_age_days < r.max_age_days)
       and (r.sex is null or r.sex = v_sex)
     order by (r.sex is not null) desc,
              (coalesce(r.max_age_days, 100000) - r.min_age_days) asc
     limit 1;
  end if;

  if v_band.id is not null then
    v_low   := v_band.low;
    v_high  := v_band.high;
    v_clow  := coalesce(v_band.critical_low,  v_component.critical_low);
    v_chigh := coalesce(v_band.critical_high, v_component.critical_high);
  else
    v_clow  := v_component.critical_low;
    v_chigh := v_component.critical_high;
    if v_sex = 'male' and v_component.ref_male_low is not null and v_component.ref_male_high is not null then
      v_low  := v_component.ref_male_low;
      v_high := v_component.ref_male_high;
    elsif v_sex = 'female' and v_component.ref_female_low is not null and v_component.ref_female_high is not null then
      v_low  := v_component.ref_female_low;
      v_high := v_component.ref_female_high;
    else
      v_low  := coalesce(v_component.ref_range_low, new.ref_range_low);
      v_high := coalesce(v_component.ref_range_high, new.ref_range_high);
    end if;
  end if;

  -- Nothing to judge it against - an outside lab's unlisted test entered
  -- without a range: the flag it was entered with stands.
  if v_low is null and v_high is null and v_clow is null and v_chigh is null then
    return new;
  end if;

  if v_clow is not null and new.numeric_value <= v_clow then
    new.flag := 'critical_low';
    return new;
  end if;
  if v_chigh is not null and new.numeric_value >= v_chigh then
    new.flag := 'critical_high';
    return new;
  end if;
  new.flag := case
    when v_low is not null and new.numeric_value < v_low then 'low'
    when v_high is not null and new.numeric_value > v_high then 'high'
    else 'normal'
  end::public.lab_result_flag;
  -- The range the result was judged against, so the report shows the one
  -- that applied and not the adult one.
  if v_band.id is not null then
    new.ref_range_low  := v_low;
    new.ref_range_high := v_high;
    new.ref_range_text := v_band.label || ': ' || coalesce(v_low::text, '') || ' - ' || coalesce(v_high::text, '');
  end if;
  return new;
end;
$$;

comment on function public.evaluate_lab_flag() is
  'Flags a numeric lab result against the age band that applies to the '
  'patient, else the sex''s range, else the component''s, as '
  'LabTestComponent.evaluateFlag does; with nothing to judge against, the '
  'flag it was entered with stands.';
