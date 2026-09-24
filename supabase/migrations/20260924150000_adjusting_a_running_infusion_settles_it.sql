-- Adjusting a running infusion through the prescribing form copied the old
-- order's infusion state onto the new version, rateMlPerHr and runningSince
-- included. The pump ran at the new rate; the hourly count went on crediting
-- the fluid balance at the old one, on a row that was no longer the live
-- order. Hartmann's titrated from 50 to 150 mL/hr was charted at 50 for the
-- rest of the day, a 2.4 L under-count on the input side.
--
-- The function now settles the old order's run up to the effective date,
-- carries the total and the bag onto the successor, and restarts the clock
-- there. Otherwise unchanged from 20260924110000.

create or replace function public.modify_medication_order_atomic(
  p_original_order_id uuid,
  p_new_order jsonb,
  p_effective_date timestamptz,
  p_adjustment_reason text,
  p_prescribing_clinician text,
  p_changes jsonb,
  p_new_occurrences jsonb,
  p_prescribing_clinician_id text default null
)
returns uuid
language plpgsql
as $$
declare
  v_new_id     uuid;
  v_orig       public.medication_orders%rowtype;
  v_occurrence jsonb;
  v_state      jsonb;
  v_new_state  jsonb;
  v_since      timestamptz;
  v_accrued    timestamptz;
  v_from       timestamptz;
  v_rate       numeric;
  v_volume     numeric;
  v_total      numeric;
begin
  select * into v_orig
  from public.medication_orders
  where id = p_original_order_id
  for update;

  if not found then
    raise exception 'Medication order % not found', p_original_order_id
      using errcode = 'P0002';
  end if;

  if v_orig.status not in ('active', 'onHold') then
    raise exception
      'Medication order for % is already % and cannot be adjusted. '
      'It may have been adjusted or stopped by someone else; reload the chart.',
      v_orig.medication_name, v_orig.status
      using errcode = '23514';
  end if;

  -- A running infusion is counted up to the moment of the change, so the
  -- volume that ran in under the old rate reaches the balance before the
  -- old order stops, and the successor starts its own count from now. The
  -- successor used to inherit the old rateMlPerHr and runningSince, so the
  -- hourly count went on crediting the balance at the old rate.
  v_state := coalesce(v_orig.infusion_state, '{}'::jsonb);
  v_total := coalesce(nullif(v_state ->> 'totalVolumeInfusedMl', '')::numeric, 0);
  if v_state ->> 'status' = 'running' then
    v_since   := nullif(v_state ->> 'runningSince', '')::timestamptz;
    v_rate    := nullif(v_state ->> 'rateMlPerHr', '')::numeric;
    v_accrued := nullif(v_state ->> 'accruedUntil', '')::timestamptz;
    if v_since is not null and v_rate is not null then
      v_from := greatest(v_since, coalesce(v_accrued, v_since));
      if p_effective_date > v_from then
        v_volume := v_rate * extract(epoch from (p_effective_date - v_from)) / 3600.0;
        if v_volume > 0 then
          perform set_config('app.fluid_posting', 'on', true);
          insert into public.fluid_records
            (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
             status, medication_order_id, source, fluid_class, covers_from, covers_to)
          values (
            v_orig.patient_id, v_orig.encounter_id, p_effective_date, 'input',
            public.fluid_balance_category(v_orig), v_volume, v_orig.medication_name,
            'active', v_orig.id,
            case when v_orig.therapy_category = 'bloodProduct' then 'transfusion' else 'infusion' end,
            v_orig.fluid_profile ->> 'fluidClass', v_from, p_effective_date
          );
          perform set_config('app.fluid_posting', 'off', true);
          v_total := v_total + v_volume;
          v_state := v_state || jsonb_build_object(
            'accruedUntil', to_jsonb(p_effective_date),
            'totalVolumeInfusedMl', to_jsonb(v_total));
        end if;
      end if;
    end if;
  end if;

  -- The successor's state: the client says whether it runs and at what
  -- rate; the count, the bag and the clock come from here.
  v_new_state := coalesce(p_new_order -> 'infusion_state', '{}'::jsonb);
  if v_new_state <> '{}'::jsonb or v_state <> '{}'::jsonb then
    v_new_state := v_new_state || jsonb_build_object(
      'totalVolumeInfusedMl', to_jsonb(v_total),
      'bagVolumeMl',       coalesce(v_new_state -> 'bagVolumeMl',       v_state -> 'bagVolumeMl'),
      'bagStartedTotalMl', coalesce(v_new_state -> 'bagStartedTotalMl', v_state -> 'bagStartedTotalMl'),
      'bagStartedAt',      coalesce(v_new_state -> 'bagStartedAt',      v_state -> 'bagStartedAt'),
      'accruedUntil',      null);
    if v_new_state ->> 'status' = 'running' then
      v_new_state := v_new_state || jsonb_build_object(
        'runningSince', to_jsonb(p_effective_date),
        -- The old volume rate only still applies when the rate did not change.
        'rateMlPerHr', coalesce(
          v_new_state -> 'rateMlPerHr',
          case when v_new_state ->> 'currentRate' is not distinct from v_state ->> 'currentRate'
               then v_state -> 'rateMlPerHr' end));
    else
      v_new_state := v_new_state || jsonb_build_object('runningSince', null, 'rateMlPerHr', null);
    end if;
  end if;

  update public.medication_orders
  set status = 'discontinued',
      infusion_state = v_state,
      stop_at = p_effective_date,
      discontinued_at = now(),
      discontinued_by = p_prescribing_clinician,
      discontinued_by_id = p_prescribing_clinician_id,
      discontinue_reason = p_adjustment_reason,
      updated_at = now()
  where id = p_original_order_id;

  update public.medication_occurrences
  set status = 'cancelled'
  where medication_order_id = p_original_order_id
    and status = 'scheduled'
    and scheduled_date_time > now();

  insert into public.medication_orders
  select * from jsonb_populate_record(
    null::public.medication_orders,
    p_new_order
      || jsonb_build_object(
           'id', gen_random_uuid(),
           'parent_order_id', p_original_order_id,
           'version', v_orig.version + 1,
           'effective_date', p_effective_date,
           'start_at', p_effective_date,
           'status', 'active',
           'infusion_state', case when v_new_state = '{}'::jsonb then null else v_new_state end,
           'discontinued_at', null,
           'discontinued_by', null,
           'discontinued_by_id', null,
           'discontinue_reason', null,
           'created_at', now(),
           'updated_at', now()
         )
  )
  returning id into v_new_id;

  for v_occurrence in select * from jsonb_array_elements(p_new_occurrences)
  loop
    insert into public.medication_occurrences
    select * from jsonb_populate_record(
      null::public.medication_occurrences,
      (v_occurrence - 'id')
        || jsonb_build_object(
             'id', gen_random_uuid(),
             'medication_order_id', v_new_id,
             'created_at', now()
           )
    )
    on conflict (medication_order_id, scheduled_date_time) do nothing;
  end loop;

  insert into public.medication_order_actions
    (id, medication_order_id, medication_name, action_type, performed_by_id, performed_at, reason, changes, plan_id)
  values
    (gen_random_uuid(), v_new_id, coalesce(v_orig.medication_name, p_new_order->>'medication_name'),
     'adjust', p_prescribing_clinician_id, now(), p_adjustment_reason, p_changes,
     nullif(p_new_order->>'plan_id', '')::uuid);

  return v_new_id;
end;
$$;

notify pgrst, 'reload schema';
