-- Migration: 20260911190000_bolus_and_bag_tracking.sql
-- Description: Fluid therapy phase 3 - a bolus is started, then completed;
-- an infusion knows its current bag.
--
-- 1. A fluid bolus is now charted twice: started (event_type 'bolusStart')
--    and completed with the volume actually given ('bolusComplete'). Both are
--    MAR records the nurse gives; only the completion puts volume in, so
--    discrete_dose_volume_ml skips a start - otherwise the start would post
--    the whole planned dose and the completion post it again.
-- 2. record_infusion_event keeps the current bag in infusion_state:
--    bagVolumeMl, and bagStartedTotalMl, the running total when it went up.
--    The client marks a new bag - the first start and each bag change - with
--    p_next_state.newBag and gives its volume in p_next_state.bagVolumeMl;
--    every other event carries the bag forward, as the hourly job already
--    does. The bag's volume run in is then totalVolumeInfusedMl -
--    bagStartedTotalMl (MedicationInfusionState.bagInfusedAt), and the MAR
--    shows what is left and when it will run out.
--    The function's signature is unchanged; the rest is as in
--    20260911160000.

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
     or coalesce(p_admin.event_type, '') = 'bolusStart' then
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

create or replace function public.record_infusion_event(
  p_order_id          uuid,
  p_event_time        timestamptz,
  p_required_statuses text[],
  p_next_status       text,
  p_next_state        jsonb,
  p_administration    jsonb,
  p_action            jsonb,
  p_stop              jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid      text := auth.uid()::text;
  v_order    public.medication_orders%rowtype;
  v_state    jsonb;
  v_since    timestamptz;
  v_accrued  timestamptz;
  v_from     timestamptz;
  v_rate     numeric;
  v_total    numeric;
  v_volume   numeric;
  v_running  boolean := (p_next_state ->> 'status') = 'running';
  v_new_bag  boolean := coalesce((p_next_state ->> 'newBag')::boolean, false);
  v_stop     boolean := jsonb_typeof(p_stop) = 'object';
  v_admin_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Recording an infusion event requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Recording an infusion event requires the administer_medication permission.'
      using errcode = '42501';
  end if;

  -- What an infusion event may do, and nothing else.
  if p_next_status is null
     or p_next_status not in ('active', 'onHold', 'discontinued')
     or coalesce(p_next_state ->> 'status', '') not in ('running', 'paused', 'stopped')
     or coalesce(p_administration ->> 'status', '') not in ('given', 'held')
     or coalesce(p_action ->> 'action_type', '') not in ('start', 'adjust', 'hold', 'resume', 'stop') then
    raise exception 'Not an infusion event: an infusion can only be left running, paused or stopped.'
      using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders
   where id = p_order_id
     for update;
  if not found then
    raise exception 'Medication order % no longer exists.', p_order_id
      using errcode = 'P0002';
  end if;
  if coalesce(v_order.schedule ->> 'kind', '') <> 'continuous' then
    raise exception 'Medication order % is not a continuous infusion.', p_order_id
      using errcode = '22023';
  end if;
  if v_order.status::text in ('discontinued', 'completed', 'cancelled') then
    raise exception 'This infusion order has ended (%), so no further infusion events can be recorded on it.',
      initcap(v_order.status::text)
      using errcode = '22023';
  end if;
  if coalesce(cardinality(p_required_statuses), 0) > 0
     and not (v_order.status::text = any(p_required_statuses)) then
    raise exception
      'Medication order status changed to % before this action could be applied — action not applied. Refresh and try again.',
      case v_order.status::text when 'onHold' then 'On Hold' else initcap(v_order.status::text) end
      using errcode = '40001';
  end if;

  -- 1. The volume run in since it was last counted.
  v_state   := coalesce(v_order.infusion_state, '{}'::jsonb);
  v_total   := nullif(v_state ->> 'totalVolumeInfusedMl', '')::numeric;
  v_since   := nullif(v_state ->> 'runningSince', '')::timestamptz;
  v_accrued := nullif(v_state ->> 'accruedUntil', '')::timestamptz;
  v_rate    := nullif(v_state ->> 'rateMlPerHr', '')::numeric;
  v_from    := greatest(v_since, coalesce(v_accrued, v_since));
  if v_state ->> 'status' = 'running' and v_since is not null and v_rate is not null then
    if p_event_time < v_since then
      raise exception
        'This event is timed before the infusion''s current run started — check the event time.'
        using errcode = '22023';
    end if;
    v_volume := v_rate * extract(epoch from (p_event_time - v_from)) / 3600.0;
    v_total  := coalesce(v_total, 0) + v_volume;

    if v_volume < 0 then
      -- Charted late: the hourly count ran past this event. Take back what
      -- it booked after the event.
      perform set_config('app.fluid_posting', 'on', true);
      update public.fluid_records
         set status = 'cancelled'
       where medication_order_id = v_order.id
         and medication_administration_id is null
         and status = 'active'
         and covers_from >= p_event_time;
      update public.fluid_records
         set volume    = volume * extract(epoch from (p_event_time - covers_from))
                                / extract(epoch from (covers_to - covers_from)),
             covers_to = p_event_time
       where medication_order_id = v_order.id
         and medication_administration_id is null
         and status = 'active'
         and covers_from < p_event_time
         and covers_to > p_event_time;
      perform set_config('app.fluid_posting', 'off', true);
    end if;
  end if;

  -- 2. The order's next state. Every event counts the run to its own time,
  --    so accruedUntil starts over. A new bag starts its count from here;
  --    any other event carries the bag forward.
  update public.medication_orders
     set status             = p_next_status::public.medication_order_status,
         infusion_state     = jsonb_build_object(
                                'currentRate',          p_next_state -> 'currentRate',
                                'status',               p_next_state -> 'status',
                                'pausedAtRate',         p_next_state -> 'pausedAtRate',
                                'totalVolumeInfusedMl', to_jsonb(v_total),
                                'rateMlPerHr',          case when v_running then p_next_state -> 'rateMlPerHr' end,
                                'runningSince',         case when v_running then to_jsonb(p_event_time) end,
                                'accruedUntil',         null,
                                'bagVolumeMl',          case when v_new_bag then p_next_state -> 'bagVolumeMl'
                                                             else v_state -> 'bagVolumeMl' end,
                                'bagStartedTotalMl',    case when v_new_bag then to_jsonb(coalesce(v_total, 0))
                                                             else v_state -> 'bagStartedTotalMl' end
                              ),
         stop_at            = case when v_stop then p_event_time else stop_at end,
         discontinued_at    = case when v_stop then p_event_time else discontinued_at end,
         discontinued_by    = case when v_stop then p_stop ->> 'discontinued_by' else discontinued_by end,
         discontinued_by_id = case when v_stop then p_stop ->> 'discontinued_by_id' else discontinued_by_id end,
         discontinue_reason = case when v_stop then p_stop ->> 'discontinue_reason' else discontinue_reason end,
         updated_at         = now()
   where id = v_order.id;

  -- 3. The MAR record and the trail entry. jsonb_populate_record leaves an
  --    absent column null rather than defaulted, so the defaults that matter
  --    are set here, and whose record it is comes from the order.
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
                                      to_jsonb(p_event_time)),
      'administered_by_id',  coalesce(nullif(p_administration ->> 'administered_by_id', ''), v_uid),
      'volume_ml',           case when v_volume > 0 then v_volume end,
      'is_amended',          false,
      'amended_by_id',       null,
      'amendment_reason',    null,
      'amended_at',          null,
      'created_at',          now()
    )
  )
  returning id into v_admin_id;

  insert into public.medication_order_actions
  select * from jsonb_populate_record(
    null::public.medication_order_actions,
    p_action || jsonb_build_object(
      'id',                  gen_random_uuid(),
      'medication_order_id', v_order.id,
      'medication_name',     v_order.medication_name,
      'performed_by_id',     coalesce(nullif(p_action ->> 'performed_by_id', ''), v_uid),
      'performed_at',        coalesce(nullif(p_action -> 'performed_at', 'null'::jsonb),
                                      to_jsonb(p_event_time)),
      'plan_id',             null
    )
  );

  -- 4. The volume, to the fluid balance.
  if v_volume > 0 then
    perform set_config('app.fluid_posting', 'on', true);
    insert into public.fluid_records
      (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
       recorded_by_id, status, medication_order_id, medication_administration_id,
       source, fluid_class, covers_from, covers_to)
    values (
      v_order.patient_id,
      v_order.encounter_id,
      p_event_time,
      'input',
      public.fluid_balance_category(v_order),
      v_volume,
      v_order.medication_name,
      coalesce(nullif(p_administration ->> 'administered_by_id', ''), v_uid),
      'active',
      v_order.id,
      v_admin_id,
      case when v_order.therapy_category = 'bloodProduct' then 'transfusion' else 'infusion' end,
      v_order.fluid_profile ->> 'fluidClass',
      v_from,
      p_event_time
    );
    perform set_config('app.fluid_posting', 'off', true);
  end if;

  return v_admin_id;
end;
$$;
