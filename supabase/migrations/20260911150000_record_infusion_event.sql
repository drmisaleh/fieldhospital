-- Migration: 20260911150000_record_infusion_event.sql
-- Description: Record a continuous-infusion event in one transaction, and
-- count the volume infused.
--
-- MedicationController.recordContinuousInfusionAction wrote each event -
-- start, titrate, bag change, pause, resume, stop - as three separate
-- requests: the MAR record, the order's status and infusion_state, and the
-- order's trail entry. Three things went wrong with that:
--   - A failure between them left a MAR record for an event the order never
--     reflected, or an order change with no trail entry.
--   - The order update was a plain RLS update, which needs
--     modify_medication_order. Nurses hold administer_medication but not
--     modify_medication_order, so for them the update matched no row and was
--     dropped without an error: the MAR said the infusion was started or
--     paused while the order stayed as it was.
--   - The running total, infusion_state.totalVolumeInfusedMl, was copied
--     forward unchanged by every event, so it never counted anything.
--
-- record_infusion_event does all of it or none of it:
--   - locks the order, which must be a continuous infusion that has not
--     ended, and checks it is still in one of the statuses the action needs
--     (none given = any);
--   - if the infusion was running at a known mL/hr rate, adds
--     rate x time since the run began to totalVolumeInfusedMl - the same sum
--     as MedicationInfusionState.totalVolumeAt;
--   - writes the next status and infusion_state, starting a new run
--     (runningSince = the event time) when the infusion is left running;
--   - for a stop, discontinues the order at the event time;
--   - inserts the MAR record and the trail entry.
--
-- The client still decides the next state and converts the rate to mL/hr
-- (MedicationInfusionState.mlPerHour). A rate with no mL/hr equivalent, such
-- as mcg/kg/min, leaves rateMlPerHr null and counts nothing. Infusions
-- already running when this ships have no runningSince, so their total
-- starts counting from their next event.
--
-- It runs as the function owner (security definer), because an infusion
-- event is a bedside nursing action: it takes administer_medication, the
-- permission the MAR insert already required, rather than
-- modify_medication_order. In exchange it writes only what an infusion event
-- may change - the order's status, infusion_state and stop fields - and
-- takes the patient, encounter and medication for the MAR and trail rows
-- from the order, not from the caller.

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
  v_rate     numeric;
  v_total    numeric;
  v_running  boolean := (p_next_state ->> 'status') = 'running';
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

  -- 1. The volume infused since the run began.
  v_state := coalesce(v_order.infusion_state, '{}'::jsonb);
  v_total := nullif(v_state ->> 'totalVolumeInfusedMl', '')::numeric;
  v_since := nullif(v_state ->> 'runningSince', '')::timestamptz;
  v_rate  := nullif(v_state ->> 'rateMlPerHr', '')::numeric;
  if v_state ->> 'status' = 'running' and v_since is not null and v_rate is not null then
    if p_event_time < v_since then
      raise exception
        'This event is timed before the infusion''s current run started — check the event time.'
        using errcode = '22023';
    end if;
    v_total := coalesce(v_total, 0)
             + v_rate * extract(epoch from (p_event_time - v_since)) / 3600.0;
  end if;

  -- 2. The order's next state.
  update public.medication_orders
     set status             = p_next_status::public.medication_order_status,
         infusion_state     = jsonb_build_object(
                                'currentRate',          p_next_state -> 'currentRate',
                                'status',               p_next_state -> 'status',
                                'pausedAtRate',         p_next_state -> 'pausedAtRate',
                                'totalVolumeInfusedMl', to_jsonb(v_total),
                                'rateMlPerHr',          case when v_running then p_next_state -> 'rateMlPerHr' end,
                                'runningSince',         case when v_running then to_jsonb(p_event_time) end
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

  return v_admin_id;
end;
$$;

comment on function public.record_infusion_event(uuid, timestamptz, text[], text, jsonb, jsonb, jsonb, jsonb) is
  'Records one continuous-infusion event in one transaction: checks the '
  'order, counts the volume infused since the run began, moves the order to '
  'its next state, and writes the MAR record and the trail entry.';

revoke execute on function public.record_infusion_event(uuid, timestamptz, text[], text, jsonb, jsonb, jsonb, jsonb)
  from public, anon;
grant execute on function public.record_infusion_event(uuid, timestamptz, text[], text, jsonb, jsonb, jsonb, jsonb)
  to authenticated;

do $$
begin
  if to_regprocedure('public.record_infusion_event(uuid, timestamptz, text[], text, jsonb, jsonb, jsonb, jsonb)') is null then
    raise exception 'record_infusion_event is missing after migration';
  end if;
end $$;
