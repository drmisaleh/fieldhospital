-- A scheduled dose given well before its time says why.
--
-- A dose more than an hour late was flagged as delayed; one given early was
-- not looked at at all, though a 06:00 dose given at 22:00 the evening
-- before is two doses eight hours apart. record_medication_administration
-- now refuses a scheduled dose given earlier than its slot's window - an
-- hour, or half the interval when that is shorter - without a reason, and
-- keeps the reason on the dose.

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
  v_early_why  text := nullif(btrim(coalesce(p_overrides ->> 'earlyReason', '')), '');
  v_window     interval;
  v_param      jsonb;
  v_reading    numeric;
  v_param_met  text;
  v_param_why  text := nullif(btrim(coalesce(p_overrides ->> 'holdParameterReason', '')), '');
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

  -- A scheduled dose given well before its time says why: an hour early, or
  -- half the interval when that is shorter, as a slot's own window.
  if v_counts and v_event is null and v_sched is not null then
    v_window := least(interval '60 minutes',
      case when v_order.schedule ->> 'kind' = 'fixedInterval'
                and (v_order.schedule ->> 'intervalHours')::numeric > 0
           then make_interval(mins => ((v_order.schedule ->> 'intervalHours')::numeric * 30)::int)
           else interval '60 minutes' end);
    if v_at < v_sched - v_window then
      if v_early_why is null then
        raise exception 'This dose is due at %; given % early it needs a reason.',
            to_char(v_sched at time zone 'UTC', 'HH24:MI "UTC"'),
            round(extract(epoch from v_sched - v_at) / 60)::int || ' min'
          using errcode = 'P0001', hint = 'early_dose';
      end if;
      v_tags := v_tags || format('GIVEN EARLY (due %s): %s',
        to_char(v_sched at time zone 'UTC', 'HH24:MI "UTC"'), v_early_why);
    end if;
  end if;

  -- The order's hold parameters - "hold if systolic BP < 90" - read against
  -- the patient's latest reading of each vital in the last day. A dose
  -- given although one is met needs a reason.
  if v_counts and v_event is null
     and jsonb_typeof(v_order.schedule -> 'holdParameters') = 'array' then
    for v_param in select * from jsonb_array_elements(v_order.schedule -> 'holdParameters')
    loop
      select case v_param ->> 'vital'
               when 'sbp' then nullif(split_part(v.blood_pressure, '/', 1), '')::numeric
               when 'hr' then v.heart_rate
               when 'rr' then v.respiratory_rate
               when 'spo2' then v.spo2
               when 'temp' then v.temperature
               when 'glucose' then v.blood_glucose_level
             end
        into v_reading
        from public.vitals v
       where v.patient_id = v_order.patient_id
         and v."timestamp" > now() - interval '24 hours'
         and case v_param ->> 'vital'
               when 'sbp' then nullif(split_part(v.blood_pressure, '/', 1), '') ~ '^[0-9]+$'
               when 'hr' then v.heart_rate is not null
               when 'rr' then v.respiratory_rate is not null
               when 'spo2' then v.spo2 is not null
               when 'temp' then v.temperature is not null
               when 'glucose' then v.blood_glucose_level is not null
               else false
             end
       order by v."timestamp" desc
       limit 1;
      if v_reading is not null
         and ((v_param ->> 'op' = '<' and v_reading < (v_param ->> 'value')::numeric)
           or (v_param ->> 'op' = '>' and v_reading > (v_param ->> 'value')::numeric)) then
        v_param_met := concat_ws('; ', v_param_met,
          format('%s %s %s (latest %s)',
                 case v_param ->> 'vital'
                   when 'sbp' then 'Systolic BP' when 'hr' then 'Heart rate'
                   when 'rr' then 'Respiratory rate' when 'spo2' then 'SpO2'
                   when 'temp' then 'Temperature' when 'glucose' then 'Blood glucose'
                   else v_param ->> 'vital' end,
                 v_param ->> 'op', v_param ->> 'value', trim_scale(v_reading)));
      end if;
      v_reading := null;
    end loop;
    if v_param_met is not null then
      if v_param_why is null then
        raise exception 'Hold parameter met: %. Hold the dose, or give it with a reason.', v_param_met
          using errcode = 'P0001', hint = 'hold_parameter_met';
      end if;
      v_tags := v_tags || format('HOLD PARAMETER MET (%s), given: %s', v_param_met, v_param_why);
      v_logs := v_logs || jsonb_build_object(
        'type', 'holdOverride', 'reason', v_param_why,
        'notes', 'Given although a hold parameter was met: ' || v_param_met);
    end if;
  end if;

  -- A PRN dose says what it was given for and how the patient was before
  -- it, so its effect can be judged; it is reassessed after.
  if v_counts and v_event is null and v_order.schedule ->> 'kind' = 'prn' then
    if nullif(btrim(coalesce(p_dose ->> 'prnReason', '')), '') is null
       or nullif(btrim(coalesce(p_dose ->> 'preDoseAssessment', '')), '') is null then
      raise exception 'A PRN dose is charted with what it is for and how the patient is before it.'
        using errcode = 'P0001', hint = 'prn_assessment_required';
    end if;
  end if;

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

  -- Where an injection went, for an IM or SC dose: rotation, and the site
  -- to look at when a reaction follows. Kept in line_site.
  if v_counts and v_event is null
     and upper(regexp_replace(coalesce(nullif(btrim(p_dose ->> 'routeUsed'), ''), v_order.route), '[^A-Za-z]', '', 'g'))
         in ('IM', 'SC', 'SQ', 'SUBQ', 'SUBCUT', 'SUBCUTANEOUS', 'INTRAMUSCULAR', 'ID', 'INTRADERMAL')
     and nullif(btrim(coalesce(p_dose ->> 'injectionSite', '')), '') is null then
    raise exception 'An injection is charted with the site it was given in.'
      using errcode = 'P0001', hint = 'site_required';
  end if;

  v_notes := nullif(array_to_string(
    v_tags || coalesce(nullif(btrim(coalesce(p_dose ->> 'notes', '')), ''), null), ' • '), '');

  insert into public.medication_administration (
    medication_order_id, dose_occurrence_id, medication_name, patient_id, encounter_id,
    scheduled_time, administered_time, dose_given, administered_dose_unit, route_used,
    status, reason_not_given, notes, administered_by_id, witness_id, event_type,
    volume_ml, lot_number, request_id, line_site,
    prn_reason, pre_dose_assessment, reassess_due_at
  ) values (
    v_order.id, v_occ.id, v_order.medication_name, v_order.patient_id, v_order.encounter_id,
    v_sched, v_at, nullif(btrim(coalesce(p_dose ->> 'doseGiven', '')), ''), v_unit,
    nullif(btrim(coalesce(p_dose ->> 'routeUsed', '')), ''),
    v_status, nullif(btrim(coalesce(p_dose ->> 'reasonNotGiven', '')), ''), v_notes,
    v_uid::text, v_witness::text, v_event,
    (p_dose ->> 'volumeMl')::numeric, nullif(btrim(coalesce(p_dose ->> 'lotNumber', '')), ''),
    p_request_id, nullif(btrim(coalesce(p_dose ->> 'injectionSite', '')), ''),
    case when v_order.schedule ->> 'kind' = 'prn' and v_counts then nullif(btrim(p_dose ->> 'prnReason'), '') end,
    case when v_order.schedule ->> 'kind' = 'prn' and v_counts then nullif(btrim(p_dose ->> 'preDoseAssessment'), '') end,
    -- IV acts within half an hour; anything else within the hour.
    case when v_order.schedule ->> 'kind' = 'prn' and v_counts then
      v_at + case when upper(coalesce(nullif(btrim(p_dose ->> 'routeUsed'), ''), v_order.route)) like 'IV%'
                  then interval '30 minutes' else interval '60 minutes' end
    end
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
