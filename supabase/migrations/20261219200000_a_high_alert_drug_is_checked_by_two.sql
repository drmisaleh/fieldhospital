-- A high-alert drug is given under an independent double check.
--
-- drug_products.is_high_alert marked fourteen products - insulin, heparin,
-- potassium, opioids and the like - and nothing on the MAR read it: they
-- were charted like paracetamol. Now a dose of one, and the start, a rate
-- change or the resumption of a high-alert infusion, needs a witness who
-- proves it with their badge and PIN (attest_witness, 20261217200000), as a
-- controlled drug already did.

CREATE OR REPLACE FUNCTION public.record_medication_administration(p_order_id uuid, p_dose jsonb, p_overrides jsonb DEFAULT '{}'::jsonb, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid        uuid := auth.uid();
  v_order      public.medication_orders;
  v_occ        public.medication_occurrences;
  v_status     public.administration_status;
  v_counts     boolean;
  v_event      text := nullif(btrim(coalesce(p_dose ->> 'eventType', '')), '');
  v_at         timestamptz;
  v_sched      timestamptz;
  v_occ_id     uuid;
  v_witness    uuid;
  v_existing   uuid;
  v_hold       text := nullif(btrim(coalesce(p_overrides ->> 'holdReason', '')), '');
  v_prn        text := nullif(btrim(coalesce(p_overrides ->> 'prnReason', '')), '');
  v_allergy_ok boolean := coalesce((p_overrides ->> 'allergyAcknowledged')::boolean, false);
  v_allergy    text := nullif(btrim(coalesce(p_overrides ->> 'allergyReason', '')), '');
  v_tags       text[] := '{}';
  v_logs       jsonb := '[]'::jsonb;
  v_notes      text;
  v_id         uuid;
  v_unit       text;
  -- PRN
  v_min_int    int;
  v_max_doses  int;
  v_max_amt    numeric;
  v_max_unit   text;
  v_count      int;
  v_sum        numeric;
  v_unknown    boolean;
  v_last       timestamptz;
  v_proposed   numeric;
  v_limit      text;
  v_why_witness text;
  -- Allergy
  v_conflicts  jsonb;
  v_unacked    jsonb;
  v_names      text;
begin
  if v_uid is null then
    raise exception 'Sign in to chart a dose.' using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Charting a dose is for whoever may give medication.' using errcode = '42501';
  end if;

  if p_request_id is not null then
    select id into v_existing from public.medication_administration where request_id = p_request_id;
    if found then
      return v_existing;
    end if;
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;
  if v_order.order_kind = 'prescription' then
    raise exception 'A prescription is taken at home; its doses are not charted here.'
      using errcode = '22023';
  end if;

  begin
    v_status := (p_dose ->> 'status')::public.administration_status;
  exception when others then
    raise exception 'A dose is charted as given, delayed, held, refused, missed or not available.'
      using errcode = '22023';
  end;
  if v_status is null or v_status = 'scheduled' then
    raise exception 'A dose is charted as given, delayed, held, refused, missed or not available.'
      using errcode = '22023';
  end if;
  v_counts := v_status in ('given', 'delayed');

  -- Infusion, transfusion and pump events have their own functions.
  if v_event is not null and v_event not in ('bolusStart', 'bolusComplete', 'volumeCheck') then
    raise exception 'That event is recorded from the infusion or transfusion controls.'
      using errcode = '22023';
  end if;

  if v_order.status::text not in ('active', 'onHold') then
    raise exception '% is %; a dose is not charted against it.',
        v_order.medication_name, lower(v_order.status::text)
      using errcode = 'P0001', hint = 'order_closed';
  end if;
  if v_order.status = 'onHold' and v_counts then
    if v_hold is null then
      raise exception '% is on hold. Giving it needs a reason.', v_order.medication_name
        using errcode = 'P0001', hint = 'order_on_hold';
    end if;
    v_tags := v_tags || format('HOLD OVERRIDDEN (%s)', v_hold);
    v_logs := v_logs || jsonb_build_object(
      'type', 'holdOverride', 'reason', v_hold,
      'notes', 'Administered while order status was onHold');
  end if;

  begin
    v_at := coalesce((p_dose ->> 'administeredTime')::timestamptz, now());
    v_sched := (p_dose ->> 'scheduledTime')::timestamptz;
  exception when others then
    raise exception 'The time given could not be read.' using errcode = '22023';
  end;
  if v_at > now() + interval '5 minutes' then
    raise exception 'A dose is charted at the time it was given, which cannot be later than now.'
      using errcode = '22023', hint = 'future_time';
  end if;
  if v_at < now() - interval '7 days' then
    raise exception 'A dose given more than a week ago is not charted here.'
      using errcode = '22023', hint = 'too_old';
  end if;

  -- The slot: by id, or the order's slot within five minutes of the time.
  v_occ_id := public.try_uuid(p_dose ->> 'doseOccurrenceId');
  if v_occ_id is not null then
    select * into v_occ from public.medication_occurrences where id = v_occ_id for update;
    if not found or v_occ.medication_order_id <> v_order.id then
      raise exception 'That dose slot is not one of this order''s.' using errcode = '22023';
    end if;
  elsif v_sched is not null then
    select * into v_occ from public.medication_occurrences
     where medication_order_id = v_order.id
       and abs(extract(epoch from scheduled_date_time - v_sched)) < 300
     order by abs(extract(epoch from scheduled_date_time - v_sched))
     limit 1
     for update;
  end if;
  if v_occ.id is not null then
    v_sched := coalesce(v_sched, v_occ.scheduled_date_time);
  end if;

  -- Once per slot; once for a STAT or single dose.
  if v_counts and v_event is null then
    select id into v_existing
      from public.medication_administration m
     where m.medication_order_id = v_order.id
       and m.event_type is null
       and m.status in ('given', 'delayed')
       and ((v_occ.id is not null and m.dose_occurrence_id = v_occ.id)
         or (v_sched is not null and m.scheduled_time is not null
             and abs(extract(epoch from m.scheduled_time - v_sched)) < 1800)
         or (v_order.schedule ->> 'kind' = 'oneTime')
         or (v_order.course ->> 'kind' = 'singleDose'))
     limit 1;
    if found then
      raise exception 'This dose is already charted.'
        using errcode = 'P0001', hint = 'duplicate_dose', detail = v_existing::text;
    end if;
  end if;

  v_unit := coalesce(nullif(btrim(p_dose ->> 'administeredDoseUnit'), ''), v_order.unit);

  -- PRN limits, at the time it was given, over every version and encounter.
  if v_counts and v_event is null and v_order.schedule ->> 'kind' = 'prn' then
    v_min_int := coalesce((v_order.schedule ->> 'minIntervalMinutes')::int, 240);
    v_max_doses := (v_order.schedule ->> 'maxDosesPer24h')::int;
    v_max_amt := (v_order.schedule ->> 'maxDoseAmountPer24h')::numeric;
    v_max_unit := nullif(btrim(coalesce(v_order.schedule ->> 'maxDoseUnit', '')), '');
    if v_max_unit is null then
      v_max_amt := null;
    end if;
    if v_max_doses is null and v_max_amt is null then
      v_max_doses := 4;
    end if;

    select count(*),
           sum(public._dose_amount_in(p.amount, p.unit, v_max_unit)),
           bool_or(public._dose_amount_in(p.amount, p.unit, v_max_unit) is null)
      into v_count, v_sum, v_unknown
      from public.medication_administration m
      cross join lateral public._dose_parts(m.dose_given, m.administered_dose_unit) p
     where m.medication_order_id in (select public.medication_order_lineage(v_order.id))
       and m.patient_id = v_order.patient_id
       and m.status in ('given', 'delayed')
       and coalesce(m.administered_time, m.created_at) > v_at - interval '24 hours'
       and coalesce(m.administered_time, m.created_at) <= v_at;

    select max(coalesce(m.administered_time, m.created_at)) into v_last
      from public.medication_administration m
     where m.medication_order_id in (select public.medication_order_lineage(v_order.id))
       and m.patient_id = v_order.patient_id
       and m.status in ('given', 'delayed')
       and abs(extract(epoch from coalesce(m.administered_time, m.created_at) - v_at)) < v_min_int * 60;

    if v_max_amt is not null then
      select public._dose_amount_in(p.amount, p.unit, v_max_unit) into v_proposed
        from public._dose_parts(p_dose ->> 'doseGiven', v_unit) p;
      if coalesce(v_unknown, false) then
        v_limit := 'An earlier dose in the last 24 hours cannot be counted against the '
                   || trim_scale(v_max_amt) || ' ' || v_max_unit || ' ceiling.';
      elsif v_proposed is null then
        v_limit := 'This dose cannot be counted against the '
                   || trim_scale(v_max_amt) || ' ' || v_max_unit || ' ceiling.';
      elsif coalesce(v_sum, 0) + v_proposed > v_max_amt then
        v_limit := format('This dose would exceed the 24-hour ceiling: %s of %s %s given.',
                          trim_scale(coalesce(v_sum, 0)), trim_scale(v_max_amt), v_max_unit);
      end if;
    end if;
    if v_limit is null and v_max_doses is not null and v_count >= v_max_doses then
      v_limit := format('Max 24-hour dose limit (%s doses) reached.', v_max_doses);
    end if;
    if v_limit is null and v_last is not null then
      v_limit := format('Another dose was given within %s minutes (at %s).',
                        v_min_int, to_char(v_last at time zone 'UTC', 'HH24:MI "UTC"'));
    end if;

    if v_limit is not null then
      if v_prn is null then
        raise exception '%', v_limit using errcode = 'P0001', hint = 'prn_limit';
      end if;
      v_tags := v_tags || format('PRN LIMIT OVERRIDDEN (%s): %s', v_limit, v_prn);
      v_logs := v_logs || jsonb_build_object('type', 'prnOverride', 'reason', v_prn, 'notes', v_limit);
    end if;
  end if;

  -- The allergy record as it is now.
  if v_counts and coalesce(v_order.therapy_category, 'medication') <> 'bloodProduct' then
    select coalesce(jsonb_agg(to_jsonb(c)), '[]'::jsonb) into v_conflicts
      from public.allergy_conflicts(v_order.patient_id, v_order.drug_product_id,
                                    v_order.medication_name, v_order.generic_name) c
     where c.tier <> 'info';
    if jsonb_array_length(v_conflicts) > 0 then
      select coalesce(jsonb_agg(c), '[]'::jsonb) into v_unacked
        from jsonb_array_elements(v_conflicts) c
       where not exists (
         select 1 from jsonb_array_elements(coalesce(v_order.allergy_conflicts, '[]'::jsonb)) p
          where p ->> 'patient_allergy_id' = c ->> 'patient_allergy_id'
            and (case p ->> 'tier' when 'hardStop' then 2 when 'warning' then 1 else 0 end)
             >= (case c ->> 'tier' when 'hardStop' then 2 when 'warning' then 1 else 0 end));
      select string_agg(c ->> 'substance', ', ') into v_names from jsonb_array_elements(v_conflicts) c;

      if not v_allergy_ok then
        raise exception '% runs into the patient''s allergy record.', v_order.medication_name
          using errcode = 'P0001', hint = 'allergy_conflict',
                detail = jsonb_build_object('medication_name', v_order.medication_name,
                                            'conflicts', v_conflicts)::text;
      end if;
      if jsonb_array_length(v_unacked) > 0 and (
           v_allergy is null
           or (exists (select 1 from jsonb_array_elements(v_unacked) c where c ->> 'tier' = 'hardStop')
               and length(v_allergy) < public.allergy_override_min_reason())) then
        raise exception 'An allergy recorded since % was prescribed needs your reason to give it.',
            v_order.medication_name
          using errcode = 'P0001', hint = 'allergy_reason',
                detail = jsonb_build_object('medication_name', v_order.medication_name,
                                            'conflicts', v_unacked)::text;
      end if;

      if jsonb_array_length(v_unacked) = 0 then
        v_tags := v_tags || format('ALLERGY ACKNOWLEDGED (%s): prescribed because "%s"%s',
          v_names, coalesce(nullif(btrim(v_order.allergy_override_reason), ''), 'Accepted when prescribed'),
          case when v_allergy is null then '' else '; ' || v_allergy end);
      else
        v_tags := v_tags || format('ALLERGY OVERRIDDEN (%s): %s', v_names, v_allergy);
      end if;
      v_logs := v_logs || jsonb_build_object(
        'type', 'allergyOverride',
        'reason', coalesce(v_allergy, 'Given as prescribed, allergy acknowledged'),
        'notes', 'Administered although the allergy record matches: ' || v_names);
    end if;
  end if;

  -- The witness is whoever proved it with their badge and PIN on this
  -- device for this order (attest_witness), never a name the app sends.
  v_witness := public._consume_witness_attestation(
    public.try_uuid(p_dose ->> 'witnessAttestationId'), v_order.id, 'medication');
  -- A controlled drug, for the register; a high-alert drug - insulin,
  -- heparin, potassium, opioids - for an independent double check of drug,
  -- dose, route and patient before it is given.
  if v_counts and v_witness is null then
    select case when d.is_controlled then 'A controlled drug'
                when d.is_high_alert then 'A high-alert drug' end
      into v_why_witness
      from public.drug_products d where d.id = v_order.drug_product_id;
    if v_why_witness is not null then
      raise exception '% needs a witness: the second person checks it, scans their badge and enters their PIN.', v_why_witness
        using errcode = 'P0001', hint = 'witness_required';
    end if;
  end if;

  v_notes := nullif(array_to_string(
    v_tags || coalesce(nullif(btrim(coalesce(p_dose ->> 'notes', '')), ''), null), ' • '), '');

  insert into public.medication_administration (
    medication_order_id, dose_occurrence_id, medication_name, patient_id, encounter_id,
    scheduled_time, administered_time, dose_given, administered_dose_unit, route_used,
    status, reason_not_given, notes, administered_by_id, witness_id, event_type,
    volume_ml, lot_number, request_id
  ) values (
    v_order.id, v_occ.id, v_order.medication_name, v_order.patient_id, v_order.encounter_id,
    v_sched, v_at, nullif(btrim(coalesce(p_dose ->> 'doseGiven', '')), ''), v_unit,
    nullif(btrim(coalesce(p_dose ->> 'routeUsed', '')), ''),
    v_status, nullif(btrim(coalesce(p_dose ->> 'reasonNotGiven', '')), ''), v_notes,
    v_uid::text, v_witness::text, v_event,
    (p_dose ->> 'volumeMl')::numeric, nullif(btrim(coalesce(p_dose ->> 'lotNumber', '')), ''),
    p_request_id
  )
  returning id into v_id;

  if v_occ.id is not null then
    update public.medication_occurrences
       set status = case v_status
                      when 'given' then 'administered'
                      when 'delayed' then 'administered'
                      when 'held' then 'held'
                      when 'refused' then 'refused'
                      else 'notGiven'
                    end::public.dose_occurrence_status,
           administration_event_id = v_id
     where id = v_occ.id;
  end if;

  insert into public.medication_order_actions
    (medication_order_id, medication_name, action_type, performed_at, performed_by_id, reason, notes, plan_id)
  select v_order.id, v_order.medication_name, (l ->> 'type')::public.medication_order_action_type,
         now(), v_uid::text, l ->> 'reason', l ->> 'notes', v_order.plan_id
    from jsonb_array_elements(v_logs) l;

  return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.record_infusion_event(p_order_id uuid, p_event_time timestamp with time zone, p_required_statuses text[], p_next_status text, p_next_state jsonb, p_administration jsonb, p_action jsonb, p_stop jsonb DEFAULT NULL::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid        text := auth.uid()::text;
  v_order      public.medication_orders%rowtype;
  v_state      jsonb;
  v_since      timestamptz;
  v_accrued    timestamptz;
  v_from       timestamptz;
  v_rate       numeric;
  v_total      numeric;
  v_volume     numeric;
  v_running    boolean := (p_next_state ->> 'status') = 'running';
  v_new_bag    boolean := coalesce((p_next_state ->> 'newBag')::boolean, false);
  v_reading    numeric := nullif(p_next_state ->> 'pumpReadingMl', '')::numeric;
  v_stop       boolean := jsonb_typeof(p_stop) = 'object';
  v_bag_at     timestamptz;
  v_bag_from   numeric;
  v_estimated  numeric;
  v_correction numeric;
  v_added      numeric;
  v_note       text;
  v_left       numeric;
  v_row        record;
  v_row_id     uuid;
  v_admin_id   uuid;
  v_witness    uuid;
begin
  if auth.uid() is null then
    raise exception 'Recording an infusion event requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Recording an infusion event requires the administer_medication permission.'
      using errcode = '42501';
  end if;

  -- An event is recorded when it happened. A time ahead of now accrued
  -- volume that never ran into the fluid balance.
  if p_event_time > now() + interval '5 minutes' then
    raise exception 'An infusion event is recorded when it happened, which cannot be later than now.'
      using errcode = '22023';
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

  -- 1b. A pump reading: what has run in from this bag is what the pump says.
  if v_reading is not null then
    v_bag_at   := nullif(v_state ->> 'bagStartedAt', '')::timestamptz;
    v_bag_from := nullif(v_state ->> 'bagStartedTotalMl', '')::numeric;
    if v_reading < 0 then
      raise exception 'A pump reading cannot be negative.'
        using errcode = '22023';
    end if;
    if v_new_bag or coalesce(v_state ->> 'status', '') not in ('running', 'paused') then
      raise exception 'A pump reading is taken from a running or paused infusion.'
        using errcode = '22023';
    end if;
    if v_bag_at is null or v_bag_from is null then
      raise exception 'This bag''s start isn''t known - record a bag change before a pump reading.'
        using errcode = '22023';
    end if;
    v_estimated  := coalesce(v_total, 0) - v_bag_from;
    v_correction := v_reading - v_estimated;
    v_total      := v_bag_from + v_reading;
    v_note := format('Pump reading %s mL from this bag; estimated %s mL; difference %s%s mL',
                     round(v_reading), round(v_estimated),
                     case when v_correction >= 0 then '+' else '' end, round(v_correction));
  end if;
  v_added := greatest(coalesce(v_volume, 0), 0) + coalesce(v_correction, 0);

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
                                                             else v_state -> 'bagStartedTotalMl' end,
                                'bagStartedAt',         case when v_new_bag then to_jsonb(p_event_time)
                                                             else v_state -> 'bagStartedAt' end
                              ),
         stop_at            = case when v_stop then p_event_time else stop_at end,
         discontinued_at    = case when v_stop then p_event_time else discontinued_at end,
         discontinued_by    = case when v_stop then p_stop ->> 'discontinued_by' else discontinued_by end,
         discontinued_by_id = case when v_stop then v_uid else discontinued_by_id end,
         discontinue_reason = case when v_stop then p_stop ->> 'discontinue_reason' else discontinue_reason end,
         updated_at         = now()
   where id = v_order.id;

  -- 3. The MAR record and the trail entry. jsonb_populate_record leaves an
  --    absent column null rather than defaulted, so the defaults that matter
  --    are set here, and whose record it is comes from the order.
  -- A witness proves it with their badge and PIN (attest_witness).
  v_witness := public._consume_witness_attestation(
    nullif(p_administration ->> 'witness_attestation_id', '')::uuid, v_order.id, 'medication');
  -- A high-alert infusion is started, re-rated and resumed under an
  -- independent double check.
  if v_witness is null
     and coalesce(p_administration ->> 'event_type', '') in ('start', 'titrate', 'resume')
     and exists (select 1 from public.drug_products d
                  where d.id = v_order.drug_product_id and d.is_high_alert) then
    raise exception 'A high-alert infusion needs a witness to start, change its rate or resume: the second person checks it, scans their badge and enters their PIN.'
      using errcode = 'P0001', hint = 'witness_required';
  end if;
  p_administration := (p_administration - 'witness_id' - 'witness_attestation_id')
    || case when v_witness is null then '{}'::jsonb
            else jsonb_build_object('witness_id', v_witness::text) end;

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
      'administered_by_id',  v_uid,
      'volume_ml',           case when v_added > 0 then v_added end,
      'notes',               case when v_note is null then p_administration -> 'notes'
                                  else to_jsonb(concat_ws(' • ', nullif(p_administration ->> 'notes', ''), v_note))
                             end,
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
      'performed_by_id',     v_uid,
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
      v_uid,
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

  -- 5. A pump reading: this bag's postings take up the difference - added
  --    onto the latest, or taken off the latest first.
  if coalesce(v_correction, 0) <> 0 then
    perform set_config('app.fluid_posting', 'on', true);
    if v_correction > 0 then
      select id into v_row_id from public.fluid_records
       where medication_order_id = v_order.id
         and status = 'active'
         and covers_from >= v_bag_at
         and covers_to <= p_event_time
       order by covers_to desc
       limit 1;
      if v_row_id is not null then
        update public.fluid_records
           set volume = volume + v_correction
         where id = v_row_id;
      elsif v_bag_at < p_event_time then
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
          v_correction,
          v_order.medication_name,
          v_uid,
          'active',
          v_order.id,
          v_admin_id,
          case when v_order.therapy_category = 'bloodProduct' then 'transfusion' else 'infusion' end,
          v_order.fluid_profile ->> 'fluidClass',
          v_bag_at,
          p_event_time
        );
      else
        raise exception 'Nothing has run from this bag yet to check against the pump.'
          using errcode = '22023';
      end if;
    else
      v_left := -v_correction;
      for v_row in
        select id, volume from public.fluid_records
         where medication_order_id = v_order.id
           and status = 'active'
           and covers_from >= v_bag_at
           and covers_to <= p_event_time
         order by covers_to desc
      loop
        exit when v_left <= 0;
        if v_row.volume <= v_left then
          update public.fluid_records set status = 'cancelled' where id = v_row.id;
          v_left := v_left - v_row.volume;
        else
          update public.fluid_records set volume = volume - v_left where id = v_row.id;
          v_left := 0;
        end if;
      end loop;
    end if;
    perform set_config('app.fluid_posting', 'off', true);
  end if;

  return v_admin_id;
end;
$function$;
