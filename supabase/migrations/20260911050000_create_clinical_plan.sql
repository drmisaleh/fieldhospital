-- Migration: 20260911050000_create_clinical_plan.sql
-- Description: Create a clinical plan, its actions and its medication changes
-- in one transaction.
--
-- SupabaseDatabaseService.createClinicalPlanWithActions wrote the plan first
-- and on its own, then each medication change (up to four requests apiece),
-- then the other actions in one insert. Anything refused after the plan -
-- a second open disposition order (actions_one_open_disposition), an action
-- the clinician's role may not place, an order it may not change - left the
-- plan saved without the rest, and a plan half-applied to the medication
-- chart.
--
-- create_clinical_plan does all of it in one call, so it happens completely or
-- not at all. The client still computes every row, dose times included, with
-- the same MedicationSchedulerService as everywhere else; the function assigns
-- ids and stamps each new order's id onto its doses, as
-- modify_medication_order_atomic already does.
--
-- It runs as the caller (no security definer): every row is checked by the
-- same RLS policies as the separate requests were. One difference: an update
-- to an existing medication order that matches no row - gone, or hidden by
-- RLS - raises instead of passing silently, and takes the plan with it.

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
  v_now      timestamptz := now();
  v_uid      text := auth.uid()::text;
  v_plan_id  uuid;
  v_action   jsonb;
  v_op       jsonb;
  v_kind     text;
  v_target   uuid;
  v_order_id uuid;
  v_occ      jsonb;
  v_rows     int;
begin
  if auth.uid() is null then
    raise exception 'Creating a clinical plan requires a signed-in user.'
      using errcode = '42501';
  end if;

  -- 1. The plan.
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

  return v_plan_id;
end;
$$;

comment on function public.create_clinical_plan(jsonb, jsonb, jsonb) is
  'Creates a clinical plan with its actions and medication changes in one '
  'transaction, as the calling user.';

revoke execute on function public.create_clinical_plan(jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.create_clinical_plan(jsonb, jsonb, jsonb) to authenticated;

do $$
begin
  if to_regprocedure('public.create_clinical_plan(jsonb, jsonb, jsonb)') is null then
    raise exception 'create_clinical_plan is missing after migration';
  end if;
end $$;
