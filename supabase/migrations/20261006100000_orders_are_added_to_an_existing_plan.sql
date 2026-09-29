-- Migration: 20261006100000_orders_are_added_to_an_existing_plan.sql
-- Description: Orders can be added to a plan that already exists.
--
-- A plan was written once, whole: create_clinical_plan made the plan and its
-- orders together, and nothing added to it afterwards. One more lab meant a
-- whole new plan, so an encounter's work scattered across plans that each
-- held an order or two.
--
-- add_to_clinical_plan adds orders and medication changes to a plan, in one
-- transaction and as the calling user, exactly as create_clinical_plan adds
-- them to the plan it has just made - the steps below are moved from there
-- unchanged, and create_clinical_plan now makes its plan and hands the rest
-- to this. One way of adding orders, not two to keep in step.
--
-- A plan is added to only while it is open (active or draft). A completed or
-- cancelled plan has no open orders by design - it is closed only once none
-- is - and leaves the Pending view; an order added to one would drop out of
-- sight. It is reopened first.
--
-- Added orders take the plan's patient and encounter, whatever the rows say.

create or replace function public.add_to_clinical_plan(
  p_plan_id        uuid,
  p_actions        jsonb default '[]'::jsonb,
  p_medication_ops jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
set search_path = public
as $$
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
        'requested_by_id', coalesce(nullif(v_action ->> 'requested_by_id', ''), v_uid),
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
               -- replaces stays with the plan that made it.
               plan_id            = case when v_kind = 'stop' then v_plan_id else plan_id end,
               updated_at         = v_now
         where id = v_target;
      elsif v_kind = 'hold' then
        update public.medication_orders
           set status             = 'onHold',
               discontinue_reason = coalesce(nullif(v_op ->> 'reason', ''), discontinue_reason),
               plan_id            = v_plan_id,
               updated_at         = v_now
         where id = v_target;
      elsif v_kind = 'resume' then
        update public.medication_orders
           set status     = 'active',
               plan_id    = v_plan_id,
               updated_at = v_now
         where id = v_target;
      end if;

      if v_kind <> 'start' then
        get diagnostics v_rows = row_count;
        if v_rows = 0 then
          raise exception
            'Medication order % was not found, or you may not change it, so the plan was not saved.',
            v_target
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
    elsif v_kind in ('hold', 'resume', 'stop') then
      -- Nothing to act on; the separate requests skipped these too.
      continue;
    end if;

    if v_kind in ('start', 'adjust') then
      insert into public.medication_orders
      select * from jsonb_populate_record(
        null::public.medication_orders,
        (v_op -> 'order') || jsonb_build_object(
          'id',      gen_random_uuid(),
          'plan_id', v_plan_id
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
$$;

comment on function public.add_to_clinical_plan(uuid, jsonb, jsonb) is
  'Adds actions and medication changes to an open clinical plan in one '
  'transaction, as the calling user.';

revoke execute on function public.add_to_clinical_plan(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.add_to_clinical_plan(uuid, jsonb, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- create_clinical_plan: the plan, then everything in it through
-- add_to_clinical_plan. Same signature, same grants.
-- ---------------------------------------------------------------------------
create or replace function public.create_clinical_plan(
  p_plan           jsonb,
  p_actions        jsonb default '[]'::jsonb,
  p_medication_ops jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
set search_path = public
as $$
declare
  v_now     timestamptz := now();
  v_uid     text := auth.uid()::text;
  v_plan_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Creating a clinical plan requires a signed-in user.'
      using errcode = '42501';
  end if;

  insert into public.plans
  select * from jsonb_populate_record(
    null::public.plans,
    p_plan || jsonb_build_object(
      'id',            gen_random_uuid(),
      'created_by_id', coalesce(nullif(p_plan ->> 'created_by_id', ''), v_uid),
      'created_at',    v_now,
      'updated_at',    v_now
    )
  )
  returning id into v_plan_id;

  perform public.add_to_clinical_plan(v_plan_id, p_actions, p_medication_ops);
  return v_plan_id;
end;
$$;

do $$
begin
  if to_regprocedure('public.add_to_clinical_plan(uuid, jsonb, jsonb)') is null then
    raise exception 'add_to_clinical_plan is missing after migration';
  end if;
end $$;
