-- A medication order's status changes in one step, through functions that
-- check the change, and never by the app writing the column.
--
-- Hold, resume and stop were a direct update the app followed with a
-- separate trail entry: the update needs modify_medication_order, which a
-- nurse lacks, so it could change nothing while the trail entry - which a
-- nurse may write - said it had. Stop was three calls, and reported "was
-- NOT stopped" when the second failed with the order already stopped. Any
-- open chart, read-only ones included, wrote "System Engine" completions
-- on every recalculation, whether or not the update matched a row.
--
--   1. medication_orders_guard_status: the status column is written only
--      by the database's own functions - set_medication_order_status,
--      complete_medication_course, add_to_clinical_plan,
--      modify_medication_order_atomic and the infusion, transfusion and
--      pharmacy functions.
--   2. set_medication_order_status(order, to, reason, plan): hold an active
--      order, resume a held one, stop either, for whoever may modify
--      medication orders; hold and stop need a reason. The trail entry, the
--      occurrences and the status are one transaction.
--   3. Resume marks the doses that fell due while the order was held as
--      held - from when it was held, not before, and without inventing a
--      dose record attributed to whoever resumed it. A dose missed the day
--      before the hold no longer becomes "held by clinician".
--   4. complete_medication_course(order): the course is ended by the
--      database when the database can see it has ended - a single dose
--      given, the last of a dose count past, the duration run out, every
--      bolus or blood unit done - and not otherwise.
--   5. add_to_clinical_plan: a staged hold applies only to an active order,
--      a staged resume only to a held one, a stop or adjustment only to one
--      in force; hold and resume only within the plan's encounter, and a
--      hold or stop needs a reason. A stale "resume" no longer puts a
--      stopped order back in force.
--   6. modify_medication_order_atomic: a held order adjusted stays held;
--      the new version keeps the original's patient and encounter, names
--      the signed-in prescriber, and takes effect from now at the earliest,
--      with no doses before then.

-- ---------------------------------------------------------------------------
-- 1. The status column is the database's to write
-- ---------------------------------------------------------------------------
create or replace function public.medication_orders_guard_status()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.status is distinct from old.status
     and current_user in ('authenticated', 'anon')
     and coalesce(current_setting('app.medication_status', true), '') <> 'on' then
    raise exception 'A medication''s status changes by holding, resuming, stopping or adjusting it, or by charting its doses.'
      using errcode = '42501', hint = 'medication_status';
  end if;
  return new;
end;
$$;

drop trigger if exists medication_orders_guard_status on public.medication_orders;
create trigger medication_orders_guard_status
  before update of status on public.medication_orders
  for each row execute function public.medication_orders_guard_status();

-- ---------------------------------------------------------------------------
-- 3. Doses due while held
-- ---------------------------------------------------------------------------
-- From the latest hold on any version of the order, to [p_until]. Without a
-- recorded hold there is nothing to bound it by, and nothing is marked.
create or replace function public._mark_doses_held_while_on_hold(p_order_id uuid, p_until timestamptz)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_from  timestamptz;
  v_count int;
begin
  select max(a.performed_at) into v_from
    from public.medication_order_actions a
   where a.medication_order_id in (select public.medication_order_lineage(p_order_id))
     and a.action_type = 'hold';
  if v_from is null then
    return 0;
  end if;

  update public.medication_occurrences o
     set status = 'held'
   where o.medication_order_id = p_order_id
     and o.status in ('scheduled', 'due')
     and o.scheduled_date_time >= v_from
     and o.scheduled_date_time <= p_until
     and not exists (select 1 from public.medication_administration m where m.dose_occurrence_id = o.id);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke execute on function public._mark_doses_held_while_on_hold(uuid, timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Hold, resume, stop
-- ---------------------------------------------------------------------------
create or replace function public.set_medication_order_status(
  p_order_id uuid,
  p_to       text,
  p_reason   text default null,
  p_plan_id  uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_order  public.medication_orders;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_name   text;
  v_plan   public.plans;
  v_action public.medication_order_action_type;
  v_now    timestamptz := now();
begin
  if v_uid is null then
    raise exception 'Sign in to change a medication.' using errcode = '42501';
  end if;
  if not public.has_permission('modify_medication_order') then
    raise exception 'Holding, resuming or stopping a medication is for whoever may change medication orders.'
      using errcode = '42501';
  end if;
  if p_to not in ('onHold', 'active', 'discontinued') then
    raise exception 'A medication is held, resumed or stopped here; % is not one of those.', p_to
      using errcode = '22023';
  end if;
  if p_to in ('onHold', 'discontinued') and v_reason is null then
    raise exception 'A medication is % with a reason.',
      case p_to when 'onHold' then 'held' else 'stopped' end
      using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;
  if p_to = 'onHold' and v_order.status <> 'active' then
    raise exception '% is %, not active; it is not held.', v_order.medication_name, v_order.status
      using errcode = 'P0001', hint = 'stale_status';
  elsif p_to = 'active' and v_order.status <> 'onHold' then
    raise exception '% is %, not on hold; it is not resumed.', v_order.medication_name, v_order.status
      using errcode = 'P0001', hint = 'stale_status';
  elsif p_to = 'discontinued' and v_order.status not in ('active', 'onHold') then
    raise exception '% is already %.', v_order.medication_name, v_order.status
      using errcode = 'P0001', hint = 'stale_status';
  end if;

  if p_plan_id is not null then
    select * into v_plan from public.plans where id = p_plan_id;
    if not found or v_plan.patient_id <> v_order.patient_id then
      raise exception 'That plan is not this patient''s.' using errcode = '22023';
    end if;
  end if;

  select name into v_name from public.profiles where id = v_uid;

  perform set_config('app.medication_status', 'on', true);
  update public.medication_orders
     set status             = p_to::public.medication_order_status,
         stop_at            = case when p_to = 'discontinued' then v_now else stop_at end,
         discontinued_at    = case when p_to = 'discontinued' then v_now else discontinued_at end,
         discontinued_by    = case when p_to = 'discontinued' then coalesce(v_name, 'Clinician') else discontinued_by end,
         discontinued_by_id = case when p_to = 'discontinued' then v_uid::text else discontinued_by_id end,
         discontinue_reason = case when p_to in ('onHold', 'discontinued') then v_reason else discontinue_reason end,
         plan_id            = case when v_plan.id is not null and v_order.encounter_id = v_plan.encounter_id
                                   then v_plan.id else plan_id end,
         updated_at         = v_now
   where id = v_order.id;
  perform set_config('app.medication_status', '', true);

  if p_to = 'discontinued' then
    update public.medication_occurrences
       set status = 'cancelled'
     where medication_order_id = v_order.id
       and status in ('scheduled', 'due')
       and scheduled_date_time > v_now;
  elsif p_to = 'active' then
    perform public._mark_doses_held_while_on_hold(v_order.id, v_now);
  end if;

  v_action := case p_to when 'onHold' then 'hold' when 'active' then 'resume' else 'stop' end;
  insert into public.medication_order_actions
    (medication_order_id, medication_name, action_type, performed_at, performed_by_id, reason, plan_id)
  values (v_order.id, v_order.medication_name, v_action, v_now, v_uid::text,
          coalesce(v_reason, case v_action when 'resume' then 'Order resumed' end),
          coalesce(v_plan.id, v_order.plan_id));
end;
$$;

comment on function public.set_medication_order_status(uuid, text, text, uuid) is
  'Holds an active medication, resumes a held one or stops either, with the trail entry and the doses, for whoever may change medication orders.';

revoke execute on function public.set_medication_order_status(uuid, text, text, uuid) from public, anon;
grant execute on function public.set_medication_order_status(uuid, text, text, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. A course ends when the database can see it has
-- ---------------------------------------------------------------------------
create or replace function public.complete_medication_course(p_order_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order    public.medication_orders;
  v_done     boolean := false;
  v_end      timestamptz;
  v_max      int;
  v_count    int;
  v_last     public.medication_occurrences;
  v_starts   int;
  v_ends     int;
  v_now      timestamptz := now();
begin
  if auth.uid() is null or not public.is_active_user() then
    raise exception 'Sign in to view a chart.' using errcode = '42501';
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found or v_order.status <> 'active' then
    return false;
  end if;

  -- The end of a duration or end-date course, or a take-home prescription's.
  v_end := case v_order.course ->> 'kind'
             when 'duration' then v_order.start_at
               + make_interval(days => coalesce((v_order.course ->> 'durationDays')::int, 0),
                               hours => coalesce((v_order.course ->> 'durationHours')::int, 0))
             when 'endDate' then coalesce((v_order.course ->> 'endDateTime')::timestamptz, v_order.stop_at)
           end;

  if v_order.order_kind = 'prescription' then
    v_done := v_end is not null and v_now >= v_end;
  elsif coalesce(v_order.therapy_category, 'medication') <> 'medication'
        and v_order.schedule ->> 'kind' = 'oneTime'
        and v_order.fluid_profile ->> 'purpose' in ('bolus', 'volumeExpansion') then
    -- A bolus: every one allowed completed (a start is not a dose).
    select count(*) into v_count
      from public.medication_administration
     where medication_order_id = v_order.id
       and status in ('given', 'delayed')
       and event_type is distinct from 'bolusStart';
    v_done := v_count >= 1 + coalesce((v_order.fluid_profile ->> 'maxRepeats')::int, 0);
  elsif v_order.therapy_category = 'bloodProduct' and v_order.schedule ->> 'kind' = 'oneTime' then
    -- Blood: every unit ordered started and ended (completed or stopped).
    select count(*) filter (where event_type = 'transfusionStart'),
           count(*) filter (where event_type in ('transfusionComplete', 'reaction'))
      into v_starts, v_ends
      from public.medication_administration
     where medication_order_id = v_order.id
       and status in ('given', 'delayed');
    v_done := least(v_starts, v_ends) >= coalesce((v_order.fluid_profile -> 'blood' ->> 'units')::int, 1);
  elsif v_order.course ->> 'kind' = 'singleDose' or v_order.schedule ->> 'kind' = 'oneTime' then
    -- Given, not merely due: an ungiven STAT stays outstanding.
    v_done := exists (select 1 from public.medication_administration
                       where medication_order_id = v_order.id
                         and status in ('given', 'delayed') and event_type is null);
  elsif v_order.course ->> 'kind' = 'doseCount' then
    v_max := coalesce((v_order.course ->> 'maxDoseCount')::int, 1);
    select count(*) into v_count from public.medication_occurrences where medication_order_id = v_order.id;
    if v_count >= v_max then
      select * into v_last from public.medication_occurrences
       where medication_order_id = v_order.id order by scheduled_date_time desc limit 1;
      v_done := v_last.status in ('administered', 'held', 'refused', 'notGiven', 'omitted')
             or v_now > v_last.scheduled_date_time + interval '4 hours';
    end if;
  elsif v_end is not null then
    v_done := v_now >= v_end;
  end if;

  if not v_done then
    return false;
  end if;

  perform set_config('app.medication_status', 'on', true);
  update public.medication_orders
     set status = 'completed',
         stop_at = coalesce(stop_at, v_now),
         discontinued_at = v_now,
         discontinued_by = 'Course completed',
         discontinue_reason = 'Medication course reached its end.',
         updated_at = v_now
   where id = v_order.id;
  perform set_config('app.medication_status', '', true);

  update public.medication_occurrences
     set status = 'cancelled'
   where medication_order_id = v_order.id
     and status in ('scheduled', 'due')
     and scheduled_date_time > v_now;

  insert into public.medication_order_actions
    (medication_order_id, medication_name, action_type, performed_at, reason, plan_id)
  values (v_order.id, v_order.medication_name, 'autoComplete', v_now,
          'Medication course reached its end.', v_order.plan_id);
  return true;
end;
$$;

comment on function public.complete_medication_course(uuid) is
  'Ends an active order''s course when the database can see it has ended; does nothing, and says so, otherwise.';

revoke execute on function public.complete_medication_course(uuid) from public, anon;
grant execute on function public.complete_medication_course(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. add_to_clinical_plan: staged changes apply only to what they were
--    staged against
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.add_to_clinical_plan(p_plan_id uuid, p_actions jsonb DEFAULT '[]'::jsonb, p_medication_ops jsonb DEFAULT '[]'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_now      timestamptz := now();
  v_uid      text := auth.uid()::text;
  v_plan_id  uuid := p_plan_id;
  v_plan     public.plans;
  v_action   jsonb;
  v_op       jsonb;
  v_kind     text;
  v_target   uuid;
  v_order_id uuid;
  v_occ      jsonb;
  v_rows     int;
begin
  if auth.uid() is null then
    raise exception 'Adding to a clinical plan requires a signed-in user.'
      using errcode = '42501';
  end if;

  -- Not FOR UPDATE: that applies the plans update policy too, and a role
  -- that may not edit plans would be told the plan does not exist rather
  -- than refused the order it may not place.
  select * into v_plan from public.plans where id = p_plan_id;
  if not found then
    raise exception 'That plan no longer exists.' using errcode = 'P0002';
  end if;
  if v_plan.status::text not in ('active', 'draft') then
    raise exception 'This plan is %. Reopen it to add orders to it.', v_plan.status
      using errcode = 'P0001';
  end if;

  -- The plan's patient and encounter, whatever the rows say.
  p_actions := coalesce((
    select jsonb_agg(a || jsonb_build_object(
      'patient_id',   v_plan.patient_id,
      'encounter_id', v_plan.encounter_id))
      from jsonb_array_elements(coalesce(p_actions, '[]'::jsonb)) as a
  ), '[]'::jsonb);

  -- 2. Its actions, other than medication. Rows arrive as _actionToRow builds
  --    them; jsonb_populate_record leaves an absent column null rather than
  --    defaulted, so the defaults that matter are set here.
  for v_action in select * from jsonb_array_elements(coalesce(p_actions, '[]'::jsonb))
  loop
    insert into public.actions
    select * from jsonb_populate_record(
      null::public.actions,
      v_action || jsonb_build_object(
        'id',              gen_random_uuid(),
        'plan_id',         v_plan_id,
        -- Whoever is signed in places the order. A verbal order, given by
        -- one clinician and entered by another, goes through
        -- enter_verbal_order instead.
        'requested_by_id', v_uid,
        'details',         coalesce(v_action -> 'details', '{}'::jsonb),
        'created_at',      v_now,
        'updated_at',      v_now
      )
    );
  end loop;

  -- 3. Medication changes, in the order given - each may depend on the one
  --    before. The kinds are those _processMedicationAction handled:
  --      start  - a new order and its doses
  --      adjust - the order it replaces discontinued and its future doses
  --               cancelled, then a new order and its doses
  --      hold, resume, stop - a change to an existing order; stop also
  --               cancels its future doses
  --    Each is logged to medication_order_actions.
  for v_op in select * from jsonb_array_elements(coalesce(p_medication_ops, '[]'::jsonb))
  loop
    v_kind     := v_op ->> 'kind';
    v_target   := nullif(v_op ->> 'target_order_id', '')::uuid;
    v_order_id := null;

    if v_kind not in ('start', 'adjust', 'hold', 'resume', 'stop') then
      raise exception 'Unknown medication change "%".', v_kind
        using errcode = '22023';
    end if;

    if v_target is not null then
      -- Status changes here are this function's (medication_orders_guard_status).
      perform set_config('app.medication_status', 'on', true);
      if v_kind in ('hold', 'stop') and nullif(btrim(coalesce(v_op ->> 'reason', v_op ->> 'discontinue_reason', '')), '') is null then
        raise exception 'A medication is % with a reason.',
          case v_kind when 'hold' then 'held' else 'stopped' end
          using errcode = '22023';
      end if;
      if v_kind in ('adjust', 'stop') then
        update public.medication_orders
           set status             = 'discontinued',
               stop_at            = v_now,
               discontinued_at    = v_now,
               discontinued_by    = coalesce(nullif(v_op ->> 'clinician_name', ''), discontinued_by),
               discontinued_by_id = v_uid,
               discontinue_reason = coalesce(
                 nullif(v_op ->> 'discontinue_reason', ''),
                 nullif(v_op ->> 'reason', ''),
                 discontinue_reason),
               -- A stop belongs to this plan; the order an adjustment
               -- replaces stays with the plan that made it. One from
               -- another encounter is stopped where it is.
               plan_id            = case when v_kind = 'stop' and encounter_id = v_plan.encounter_id
                                         then v_plan_id else plan_id end,
               updated_at         = v_now
         where id = v_target
           and patient_id = v_plan.patient_id
           -- Only an order still in force: a staged change made before
           -- someone else stopped it does nothing to it now.
           and status in ('active', 'onHold');
      elsif v_kind = 'hold' then
        update public.medication_orders
           set status             = 'onHold',
               discontinue_reason = coalesce(nullif(v_op ->> 'reason', ''), discontinue_reason),
               plan_id            = v_plan_id,
               updated_at         = v_now
         where id = v_target
           and patient_id = v_plan.patient_id
           and encounter_id = v_plan.encounter_id
           and status = 'active';
      elsif v_kind = 'resume' then
        update public.medication_orders
           set status     = 'active',
               plan_id    = v_plan_id,
               updated_at = v_now
         where id = v_target
           and patient_id = v_plan.patient_id
           and encounter_id = v_plan.encounter_id
           -- Only a held order is resumed: never one stopped since.
           and status = 'onHold';
      end if;

      if v_kind <> 'start' then
        get diagnostics v_rows = row_count;
        if v_rows = 0 then
          raise exception
            'Medication order % was not found, is no longer %, or you may not change it, so the plan was not saved.',
            v_target,
            case v_kind when 'resume' then 'on hold' when 'hold' then 'active' else 'in force' end
            using errcode = 'P0002';
        end if;
      end if;

      if v_kind in ('adjust', 'stop') then
        update public.medication_occurrences
           set status = 'cancelled'
         where medication_order_id = v_target
           and status = 'scheduled'
           and scheduled_date_time > v_now;
      end if;
      -- Doses that fell due while it was held are recorded as held - from
      -- when it was held, not before - with no dose record of their own.
      if v_kind = 'resume' then
        perform public._mark_doses_held_while_on_hold(v_target, v_now);
      end if;
      perform set_config('app.medication_status', '', true);
    elsif v_kind in ('hold', 'resume', 'stop') then
      -- Nothing to act on; the separate requests skipped these too.
      continue;
    end if;

    if v_kind in ('start', 'adjust') then
      insert into public.medication_orders
      select * from jsonb_populate_record(
        null::public.medication_orders,
        (v_op -> 'order') || jsonb_build_object(
          'id',           gen_random_uuid(),
          'plan_id',      v_plan_id,
          -- The plan's patient and encounter, whatever the row says.
          'patient_id',   v_plan.patient_id,
          'encounter_id', v_plan.encounter_id
        )
      )
      returning id into v_order_id;

      for v_occ in select * from jsonb_array_elements(coalesce(v_op -> 'occurrences', '[]'::jsonb))
      loop
        insert into public.medication_occurrences
        select * from jsonb_populate_record(
          null::public.medication_occurrences,
          (v_occ - 'id') || jsonb_build_object(
            'id',                  gen_random_uuid(),
            'medication_order_id', v_order_id,
            'created_at',          v_now
          )
        )
        on conflict (medication_order_id, scheduled_date_time) do nothing;
      end loop;
    end if;

    insert into public.medication_order_actions
      (id, medication_order_id, medication_name, action_type, performed_by_id,
       performed_at, reason, plan_id)
    values (
      gen_random_uuid(),
      coalesce(v_order_id, v_target),
      coalesce(
        nullif(v_op ->> 'medication_name', ''),
        v_op -> 'order' ->> 'medication_name',
        'Medication'),
      (case v_kind when 'start' then 'add' else v_kind end)::public.medication_order_action_type,
      v_uid,
      v_now,
      v_op ->> 'reason',
      v_plan_id
    );
  end loop;

  update public.plans set updated_at = v_now where id = v_plan_id;
  return v_plan_id;
end;
$function$

;


-- ---------------------------------------------------------------------------
-- 6. modify_medication_order_atomic: a held order stays held; the original's
--    patient and encounter; the signed-in prescriber; from now
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.modify_medication_order_atomic(p_original_order_id uuid, p_new_order jsonb, p_effective_date timestamp with time zone, p_adjustment_reason text, p_prescribing_clinician text, p_changes jsonb, p_new_occurrences jsonb, p_prescribing_clinician_id text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
AS $function$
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
  v_effective  timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Adjusting a medication requires a signed-in user.' using errcode = '42501';
  end if;
  -- A change takes effect from now, or later; never from the order's
  -- original start, which gave the new version days of past "missed" doses.
  v_effective := greatest(coalesce(p_effective_date, now()), now() - interval '5 minutes');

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
      if v_effective > v_from then
        v_volume := v_rate * extract(epoch from (v_effective - v_from)) / 3600.0;
        if v_volume > 0 then
          perform set_config('app.fluid_posting', 'on', true);
          insert into public.fluid_records
            (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
             status, medication_order_id, source, fluid_class, covers_from, covers_to)
          values (
            v_orig.patient_id, v_orig.encounter_id, v_effective, 'input',
            public.fluid_balance_category(v_orig), v_volume, v_orig.medication_name,
            'active', v_orig.id,
            case when v_orig.therapy_category = 'bloodProduct' then 'transfusion' else 'infusion' end,
            v_orig.fluid_profile ->> 'fluidClass', v_from, v_effective
          );
          perform set_config('app.fluid_posting', 'off', true);
          v_total := v_total + v_volume;
          v_state := v_state || jsonb_build_object(
            'accruedUntil', to_jsonb(v_effective),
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
        'runningSince', to_jsonb(v_effective),
        -- The old volume rate only still applies when the rate did not change.
        'rateMlPerHr', coalesce(
          v_new_state -> 'rateMlPerHr',
          case when v_new_state ->> 'currentRate' is not distinct from v_state ->> 'currentRate'
               then v_state -> 'rateMlPerHr' end));
    else
      v_new_state := v_new_state || jsonb_build_object('runningSince', null, 'rateMlPerHr', null);
    end if;
  end if;

  perform set_config('app.medication_status', 'on', true);
  update public.medication_orders
  set status = 'discontinued',
      infusion_state = v_state,
      stop_at = v_effective,
      discontinued_at = now(),
      discontinued_by = p_prescribing_clinician,
      -- Whoever is signed in, not whoever the app names.
      discontinued_by_id = auth.uid()::text,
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
           -- The original's patient and encounter, whatever the row says.
           'patient_id', v_orig.patient_id,
           'encounter_id', v_orig.encounter_id,
           'plan_id', coalesce(nullif(p_new_order ->> 'plan_id', '')::uuid, v_orig.plan_id),
           'prescribed_by_id', auth.uid(),
           'effective_date', v_effective,
           'start_at', v_effective,
           -- A held order changed stays held: an anticoagulant held for a
           -- procedure must not come due because its dose was changed.
           'status', case when v_orig.status = 'onHold' then 'onHold' else 'active' end,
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

  perform set_config('app.medication_status', '', true);

  for v_occurrence in select * from jsonb_array_elements(p_new_occurrences)
  loop
    -- Nothing before the change takes effect.
    continue when (v_occurrence ->> 'scheduled_date_time')::timestamptz < v_effective - interval '5 minutes';
    insert into public.medication_occurrences
    select * from jsonb_populate_record(
      null::public.medication_occurrences,
      (v_occurrence - 'id')
        || jsonb_build_object(
             'id', gen_random_uuid(),
             'medication_order_id', v_new_id,
             'patient_id', v_orig.patient_id,
             'encounter_id', v_orig.encounter_id,
             'created_at', now()
           )
        -- The doses of a version still held are held.
        || case when v_orig.status = 'onHold' then jsonb_build_object('status', 'held') else '{}'::jsonb end
    )
    on conflict (medication_order_id, scheduled_date_time) do nothing;
  end loop;

  insert into public.medication_order_actions
    (id, medication_order_id, medication_name, action_type, performed_by_id, performed_at, reason, changes, plan_id)
  values
    (gen_random_uuid(), v_new_id, coalesce(v_orig.medication_name, p_new_order->>'medication_name'),
     'adjust', auth.uid()::text, now(), p_adjustment_reason, p_changes,
     coalesce(nullif(p_new_order->>'plan_id', '')::uuid, v_orig.plan_id));

  return v_new_id;
end;
$function$

;
