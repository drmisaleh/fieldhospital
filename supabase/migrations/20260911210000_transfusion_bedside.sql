-- Migration: 20260911210000_transfusion_bedside.sql
-- Description: Fluid therapy phase 4a - a blood unit at the bedside
-- (docs/fluid-therapy-design.md §5.1).
--
-- 1. transfusion_observations: the vitals at each point of a unit -
--    baseline, 15 minutes, completion - and a reaction, with what it was
--    and what was done. administration_id is the unit's start on the MAR.
--    Written only by record_transfusion_event; any signed-in user reads it,
--    so a past reaction shows on the patient's later blood orders.
-- 2. A unit starts only after a second nurse's check: a 'transfusionStart'
--    MAR record needs a witness who is not the nurse giving it, and the
--    unit's number.
-- 3. discrete_dose_volume_ml posts nothing for a unit's start. The
--    completion, or a reaction, posts the volume actually given.
-- 4. record_transfusion_event writes one step of a unit in one
--    transaction: the vitals, the MAR record (start, completion or
--    reaction), the observation, and - after a reaction - the order put on
--    hold for a doctor to review.

-- ---------------------------------------------------------------------------
-- 1. transfusion_observations
-- ---------------------------------------------------------------------------
create table if not exists public.transfusion_observations (
  id                  uuid primary key default gen_random_uuid(),
  patient_id          uuid not null references public.patients (id),
  encounter_id        uuid not null references public.encounters (id),
  medication_order_id uuid not null references public.medication_orders (id),
  administration_id   uuid references public.medication_administration (id),
  unit_number         text,
  timepoint           text not null,
  observed_at         timestamptz not null,
  vitals_id           uuid references public.vitals (id),
  recorded_by_id      text,
  reaction            jsonb,
  notes               text,
  created_at          timestamptz not null default now(),
  constraint transfusion_observations_timepoint_check
    check (timepoint in ('baseline', 'fifteenMinutes', 'completion', 'reaction')),
  constraint transfusion_observations_reaction_check
    check ((timepoint = 'reaction') = (reaction is not null))
);

create index if not exists transfusion_observations_patient_idx
  on public.transfusion_observations (patient_id, observed_at);
create index if not exists transfusion_observations_administration_idx
  on public.transfusion_observations (administration_id);

alter table public.transfusion_observations enable row level security;

drop policy if exists transfusion_observations_select on public.transfusion_observations;
create policy transfusion_observations_select on public.transfusion_observations
  for select using (auth.uid() is not null);
-- No insert/update/delete policies: record_transfusion_event writes it.

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'transfusion_observations'
  ) then
    alter publication supabase_realtime add table public.transfusion_observations;
  end if;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; transfusion_observations is not streamed.';
end $$;

-- ---------------------------------------------------------------------------
-- 2. A second nurse's check before a unit starts.
-- ---------------------------------------------------------------------------
do $$
begin
  alter table public.medication_administration
    add constraint medication_administration_transfusion_start_check
    check (event_type is distinct from 'transfusionStart'
           or (nullif(witness_id, '') is not null
               and nullif(blood_unit_number, '') is not null
               and witness_id is distinct from administered_by_id));
exception when duplicate_object then null;
end $$;

-- ---------------------------------------------------------------------------
-- 3. A unit's start puts nothing in; as in 20260911190000 otherwise.
-- ---------------------------------------------------------------------------
create or replace function public.discrete_dose_volume_ml(
  p_order public.medication_orders,
  p_admin public.medication_administration
)
returns numeric
language plpgsql
stable
set search_path = public
as $$
declare
  v_volume numeric := p_admin.volume_ml;
  v_amount text;
begin
  if coalesce(p_order.schedule ->> 'kind', '') = 'continuous'
     or p_admin.status::text not in ('given', 'delayed')
     or coalesce(p_admin.event_type, '') in ('bolusStart', 'transfusionStart') then
    return null;
  end if;
  if v_volume is null then
    if coalesce(p_order.therapy_category, 'medication') <> 'medication' then
      if lower(trim(coalesce(p_admin.administered_dose_unit, p_order.unit))) = 'ml' then
        v_amount := trim(coalesce(p_admin.dose_given, p_order.dose));
        if v_amount ~ '^[0-9]+(\.[0-9]+)?$' then
          v_volume := v_amount::numeric;
        end if;
      end if;
    else
      v_volume := p_order.diluent_volume_ml;
    end if;
  end if;
  return case when v_volume > 0 then v_volume end;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. One step of a unit, in one transaction.
-- ---------------------------------------------------------------------------
create or replace function public.record_transfusion_event(
  p_order_id       uuid,
  p_observation    jsonb,
  p_administration jsonb default null,
  p_vitals         jsonb default null,
  p_hold_reason    text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       text := auth.uid()::text;
  v_order     public.medication_orders%rowtype;
  v_event     text := p_administration ->> 'event_type';
  v_timepoint text := p_observation ->> 'timepoint';
  v_at        timestamptz := coalesce(nullif(p_observation ->> 'observed_at', '')::timestamptz, now());
  v_unit_mar  uuid := nullif(p_observation ->> 'administration_id', '')::uuid;
  v_by        text := coalesce(nullif(p_administration ->> 'administered_by_id', ''), auth.uid()::text);
  v_vitals_id uuid;
  v_admin_id  uuid;
  v_obs_id    uuid;
begin
  if auth.uid() is null then
    raise exception 'Recording a transfusion requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Recording a transfusion requires the administer_medication permission.'
      using errcode = '42501';
  end if;

  -- What a transfusion step may be, and nothing else.
  if coalesce(v_timepoint, '') not in ('baseline', 'fifteenMinutes', 'completion', 'reaction') then
    raise exception 'Not a transfusion observation.'
      using errcode = '22023';
  end if;
  if p_administration is not null
     and coalesce(v_event, '') not in ('transfusionStart', 'transfusionComplete', 'reaction') then
    raise exception 'Not a transfusion event: a unit is started, completed or stopped for a reaction.'
      using errcode = '22023';
  end if;
  if p_hold_reason is not null and v_timepoint <> 'reaction' then
    raise exception 'Only a reaction holds a transfusion order.'
      using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders
   where id = p_order_id
     for update;
  if not found then
    raise exception 'Medication order % no longer exists.', p_order_id
      using errcode = 'P0002';
  end if;
  if coalesce(v_order.therapy_category, '') <> 'bloodProduct' then
    raise exception 'Medication order % is not a blood order.', p_order_id
      using errcode = '22023';
  end if;
  if v_order.status::text <> 'active' then
    raise exception 'This transfusion order is %, so nothing more can be given on it.',
      case v_order.status::text when 'onHold' then 'on hold' else v_order.status::text end
      using errcode = '22023';
  end if;
  if v_unit_mar is not null and not exists (
    select 1 from public.medication_administration
     where id = v_unit_mar
       and medication_order_id = v_order.id
       and event_type = 'transfusionStart'
  ) then
    raise exception 'That unit was not started on this order.'
      using errcode = '22023';
  end if;

  -- A second nurse's check, before the unit starts.
  if v_event = 'transfusionStart' then
    if nullif(p_administration ->> 'witness_id', '') is null then
      raise exception 'A second nurse must check the unit before it is started.'
        using errcode = '42501';
    end if;
    if p_administration ->> 'witness_id' = v_by then
      raise exception 'The second check must be by another nurse.'
        using errcode = '42501';
    end if;
    if nullif(p_administration ->> 'blood_unit_number', '') is null then
      raise exception 'Record the unit''s number before starting it.'
        using errcode = '22023';
    end if;
  end if;

  -- 1. The vitals.
  if p_vitals is not null then
    insert into public.vitals
      (patient_id, encounter_id, "timestamp", blood_pressure, heart_rate, temperature,
       respiratory_rate, spo2, created_by, taken_by, is_critical, critical_summary)
    values (
      v_order.patient_id,
      v_order.encounter_id,
      coalesce(nullif(p_vitals ->> 'timestamp', '')::timestamptz, v_at),
      nullif(p_vitals ->> 'blood_pressure', ''),
      (p_vitals ->> 'heart_rate')::int,
      (p_vitals ->> 'temperature')::numeric,
      (p_vitals ->> 'respiratory_rate')::int,
      (p_vitals ->> 'spo2')::int,
      coalesce(nullif(p_vitals ->> 'created_by', ''), v_uid),
      coalesce(nullif(p_vitals ->> 'taken_by', ''), v_uid),
      coalesce((p_vitals ->> 'is_critical')::boolean, false),
      nullif(p_vitals ->> 'critical_summary', '')
    )
    returning id into v_vitals_id;
  end if;

  -- 2. The MAR record. Its triggers fill and post the volume: none for a
  --    start, the volume given for a completion or a reaction.
  if p_administration is not null then
    insert into public.medication_administration
    select * from jsonb_populate_record(
      null::public.medication_administration,
      p_administration || jsonb_build_object(
        'id',                  gen_random_uuid(),
        'medication_order_id', v_order.id,
        'patient_id',          v_order.patient_id,
        'encounter_id',        v_order.encounter_id,
        'medication_name',     v_order.medication_name,
        'administered_time',   coalesce(nullif(p_administration -> 'administered_time', 'null'::jsonb),
                                        to_jsonb(v_at)),
        'administered_by_id',  v_by,
        'is_amended',          false,
        'amended_by_id',       null,
        'amendment_reason',    null,
        'amended_at',          null,
        'created_at',          now()
      )
    )
    returning id into v_admin_id;
  end if;

  -- 3. The observation, against the unit's start.
  insert into public.transfusion_observations
    (patient_id, encounter_id, medication_order_id, administration_id, unit_number, timepoint,
     observed_at, vitals_id, recorded_by_id, reaction, notes)
  values (
    v_order.patient_id,
    v_order.encounter_id,
    v_order.id,
    coalesce(v_unit_mar, v_admin_id),
    nullif(p_observation ->> 'unit_number', ''),
    v_timepoint,
    v_at,
    v_vitals_id,
    coalesce(nullif(p_observation ->> 'recorded_by_id', ''), v_uid),
    case when jsonb_typeof(p_observation -> 'reaction') = 'object' then p_observation -> 'reaction' end,
    nullif(p_observation ->> 'notes', '')
  )
  returning id into v_obs_id;

  -- 4. After a reaction, the order waits for a doctor.
  if p_hold_reason is not null then
    update public.medication_orders
       set status = 'onHold', updated_at = now()
     where id = v_order.id;
    insert into public.medication_order_actions
      (id, medication_order_id, medication_name, action_type, performed_by_id, performed_at, reason)
    values
      (gen_random_uuid(), v_order.id, v_order.medication_name, 'hold', v_uid, v_at, p_hold_reason);
  end if;

  return coalesce(v_admin_id, v_obs_id);
end;
$$;
