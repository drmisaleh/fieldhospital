-- An order belongs to its plan's patient, is placed by whoever is signed in,
-- is saved once however often the request is retried, and a verbal order is
-- cosigned by the doctor who gave it (or with a reason).
--
-- add_to_clinical_plan pinned plain orders to the plan's patient and
-- encounter but took a new medication order's from the client's row, and
-- its stop, hold, adjust and resume touched any medication order by id -
-- another patient's included, had a client sent one. The requester was the
-- client's too. Both are pinned now; a change to another patient's order
-- matches no row and is refused like a missing one.
--
-- create_clinical_plan made the plan's id on the server, so a save whose
-- answer was lost after it committed came back "Failed to save" and was
-- saved again: two plans. It now takes the id the app made for the save,
-- and a second request with that id returns the plan already made.
--
-- cosign_order let anyone holding cosign_verbal_order sign anyone's verbal
-- order and cleared only the signer's own notification. The doctor named on
-- the order signs it; anyone else says why (cosignReason), and the request
-- is answered for everyone it went to.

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
         where id = v_target
           and patient_id = v_plan.patient_id;
      elsif v_kind = 'hold' then
        update public.medication_orders
           set status             = 'onHold',
               discontinue_reason = coalesce(nullif(v_op ->> 'reason', ''), discontinue_reason),
               plan_id            = v_plan_id,
               updated_at         = v_now
         where id = v_target
           and patient_id = v_plan.patient_id;
      elsif v_kind = 'resume' then
        update public.medication_orders
           set status     = 'active',
               plan_id    = v_plan_id,
               updated_at = v_now
         where id = v_target
           and patient_id = v_plan.patient_id;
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
$function$;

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
  v_existing public.plans;
begin
  if auth.uid() is null then
    raise exception 'Creating a clinical plan requires a signed-in user.'
      using errcode = '42501';
  end if;

  -- The id the app made for this save, when it sent one.
  begin
    v_plan_id := nullif(p_plan ->> 'id', '')::uuid;
  exception when invalid_text_representation then
    v_plan_id := null;
  end;

  if v_plan_id is not null then
    select * into v_existing from public.plans where id = v_plan_id;
    if found then
      -- The same save, sent again after its answer was lost.
      if v_existing.created_by_id = v_uid
         and v_existing.encounter_id is not distinct from nullif(p_plan ->> 'encounter_id', '')::uuid then
        return v_plan_id;
      end if;
      raise exception 'That plan id is already in use.' using errcode = '23505';
    end if;
  end if;

  insert into public.plans
  select * from jsonb_populate_record(
    null::public.plans,
    p_plan || jsonb_build_object(
      'id',            coalesce(v_plan_id, gen_random_uuid()),
      'created_by_id', v_uid,
      'created_at',    v_now,
      'updated_at',    v_now
    )
  )
  returning id into v_plan_id;

  perform public.add_to_clinical_plan(v_plan_id, p_actions, p_medication_ops);
  return v_plan_id;
end;
$$;

drop function if exists public.cosign_order(uuid);

create or replace function public.cosign_order(
  p_action_id uuid,
  p_reason    text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action public.actions;
  v_name   text;
  v_reason text := nullif(trim(p_reason), '');
begin
  if auth.uid() is null then
    raise exception 'Sign in to cosign an order.' using errcode = '42501';
  end if;
  if not public.has_permission('cosign_verbal_order') then
    raise exception 'Your role may not cosign verbal or telephone orders.' using errcode = '42501';
  end if;
  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;
  if (v_action.details ->> 'orderMode') is null then
    raise exception 'Only a verbal or telephone order is cosigned.' using errcode = '22023';
  end if;
  -- The first cosign stands.
  if (v_action.details ->> 'cosignedAt') is not null then
    return;
  end if;
  -- The doctor who gave the order signs it. Anyone else - covering, the
  -- giver off shift - says why.
  if v_action.requested_by_id is distinct from auth.uid()::text and v_reason is null then
    raise exception 'This order was given by another doctor. Say why you are cosigning it for them.'
      using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = auth.uid();
  perform set_config('app.verbal_order', 'on', true);
  update public.actions
     set details = v_action.details || jsonb_build_object(
           'cosignedAt', date_trunc('milliseconds', now()),
           'cosignedBy', coalesce(v_name, 'Staff'),
           'cosignedById', auth.uid()
         ) || case when v_reason is null then '{}'::jsonb
                   else jsonb_build_object('cosignReason', v_reason) end
   where id = v_action.id;
  perform set_config('app.verbal_order', '', true);

  -- The request to cosign it is answered, for everyone it went to.
  update public.notifications
     set read_at = coalesce(read_at, now())
   where category = 'verbal_order'
     and source_id = v_action.id;
end;
$$;

comment on function public.cosign_order(uuid, text) is
  'Cosigns a verbal or telephone order: by the doctor named on it, or by another cosigner with a reason (cosignReason).';

revoke execute on function public.cosign_order(uuid, text) from public, anon;
grant execute on function public.cosign_order(uuid, text) to authenticated;
revoke execute on function public.create_clinical_plan(jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.create_clinical_plan(jsonb, jsonb, jsonb) to authenticated;
revoke execute on function public.add_to_clinical_plan(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.add_to_clinical_plan(uuid, jsonb, jsonb) to authenticated;
