-- A dose is charted through one function that checks it, not by inserting
-- a row.
--
-- The app inserted into medication_administration itself, and the only
-- check was "may give medication". Patient, encounter, who gave it and when
-- all came from the app, so a dose could be charted against a stopped order,
-- under someone else's name, at a time not yet come, or twice: nothing but
-- the app's cached list stopped two nurses charting the same insulin, and a
-- STAT "Give now" had no slot for even that to match.
--
--   1. record_medication_administration(p_order_id, p_dose, p_overrides,
--      p_request_id), for whoever may give medication:
--        - locks the order, so two charts of one dose are taken in turn;
--        - takes patient, encounter and drug from the order, the giver from
--          the session, and refuses a time more than five minutes ahead or
--          more than a week back;
--        - refuses a dose against an order that is not active or held, and
--          one against a held order without a reason;
--        - refuses a second dose for one slot, and a second for a STAT or
--          single-dose order;
--        - checks a PRN against its limits across every version of the order
--          and every encounter, at the time the dose was given, counting the
--          dose itself against the 24-hour ceiling; past them it needs a
--          reason;
--        - checks the patient's allergy record now, not as it was when the
--          order was written: a conflict the prescriber accepted needs the
--          nurse's acknowledgement, a new one the nurse's reason;
--        - writes the override records and the slot's status with the dose,
--          in the same transaction;
--        - returns the dose already charted under the same p_request_id, so
--          a retry after a lost answer charts nothing twice.
--   2. One counting dose per slot, as an index.
--   3. The app no longer inserts or updates medication_administration
--      directly. The infusion, transfusion and pump functions write it as
--      their owner. Amending a dose gets its own function (later).

-- ---------------------------------------------------------------------------
-- 0. Idempotency key
-- ---------------------------------------------------------------------------
alter table public.medication_administration
  add column if not exists request_id uuid;

create unique index if not exists medication_administration_request_id_key
  on public.medication_administration (request_id) where request_id is not null;

-- ---------------------------------------------------------------------------
-- 1. Helpers
-- ---------------------------------------------------------------------------

-- Every version of [p_order_id]'s regimen: up to its root through
-- parent_order_id, then every descendant of the root. An adjustment is a new
-- order row; a PRN ceiling that started again at each one would let a dose
-- change reset the day's total.
create or replace function public.medication_order_lineage(p_order_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  with recursive up as (
    select id, parent_order_id, 0 as depth from public.medication_orders where id = p_order_id
    union all
    select o.id, o.parent_order_id, up.depth + 1
      from public.medication_orders o join up on o.id = up.parent_order_id
     where up.depth < 50
  ), root as (
    select id from up order by depth desc limit 1
  ), down as (
    select id, 0 as depth from root
    union all
    select o.id, down.depth + 1
      from public.medication_orders o join down on o.parent_order_id = down.id
     where down.depth < 50
  )
  select distinct id from down
  union
  select p_order_id
$$;

revoke execute on function public.medication_order_lineage(uuid) from public, anon;
grant execute on function public.medication_order_lineage(uuid) to authenticated, service_role;

-- An amount in [p_to], from [p_amount] in [p_from]; null when the units are
-- neither the same nor both mass units. Null means "cannot check".
create or replace function public._dose_amount_in(p_amount numeric, p_from text, p_to text)
returns numeric
language sql
immutable
as $$
  select case
    when p_amount is null or p_from is null or p_to is null then null
    when lower(btrim(p_from)) = lower(btrim(p_to)) then p_amount
    when lower(btrim(p_from)) in ('mcg', 'mg', 'g') and lower(btrim(p_to)) in ('mcg', 'mg', 'g') then
      p_amount
        * (case lower(btrim(p_from)) when 'mcg' then 0.001 when 'mg' then 1 else 1000 end)
        / (case lower(btrim(p_to)) when 'mcg' then 0.001 when 'mg' then 1 else 1000 end)
  end
$$;

-- The numeric part and unit of a charted dose: "500" with its unit, or a
-- legacy "500 mg". Null parts when they cannot be told.
create or replace function public._dose_parts(p_dose text, p_unit text)
returns table (amount numeric, unit text)
language sql
immutable
as $$
  select (regexp_match(btrim(coalesce(p_dose, '')), '^([0-9]*\.?[0-9]+)'))[1]::numeric,
         coalesce(nullif(btrim(p_unit), ''),
                  (regexp_match(btrim(coalesce(p_dose, '')), '^[0-9]*\.?[0-9]+\s*(\S+)$'))[1])
$$;

-- ---------------------------------------------------------------------------
-- 2. One counting dose per slot
-- ---------------------------------------------------------------------------
create unique index if not exists medication_administration_one_dose_per_slot
  on public.medication_administration (dose_occurrence_id)
  where dose_occurrence_id is not null
    and event_type is null
    and status in ('given', 'delayed');

-- ---------------------------------------------------------------------------
-- 3. Charting a dose
-- ---------------------------------------------------------------------------
create or replace function public.record_medication_administration(
  p_order_id   uuid,
  p_dose       jsonb,
  p_overrides  jsonb default '{}'::jsonb,
  p_request_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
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

  v_witness := public.try_uuid(p_dose ->> 'witnessId');
  if v_witness is not null and v_witness = v_uid then
    raise exception 'The witness must be someone else.' using errcode = '22023';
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
$$;

comment on function public.record_medication_administration(uuid, jsonb, jsonb, uuid) is
  'Charts one dose against an order: the order''s patient and encounter, the signed-in giver, one dose per slot, PRN limits and the allergy record checked, overrides logged.';

revoke execute on function public.record_medication_administration(uuid, jsonb, jsonb, uuid) from public, anon;
grant execute on function public.record_medication_administration(uuid, jsonb, jsonb, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. No direct writes
-- ---------------------------------------------------------------------------
drop policy if exists med_admin_insert on public.medication_administration;
drop policy if exists med_admin_update on public.medication_administration;
