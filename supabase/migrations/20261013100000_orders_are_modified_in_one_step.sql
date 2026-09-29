-- Migration: 20261013100000_orders_are_modified_in_one_step.sql
-- Description: A standing order is modified in one step - stopped, with a
--              reason, and replaced by the changed order - or not at all.
--
-- Changing "Neuro obs hourly" to four-hourly meant discontinuing it and
-- writing a new order: two steps, and between them - or if the second
-- failed - the patient had no order at all.
--
--   - replace_order discontinues the order (discontinue_order: a reason,
--     for whoever may place orders) and writes its replacement into the
--     same plan, in one transaction. The replacement keeps the order's
--     patient, encounter, plan and category, is written by the caller, and
--     waits for nursing to acknowledge it like any new order.
--   - Each names the other: details.replacedById on the old,
--     details.replacesId on the new, so the history can say so.

create or replace function public.replace_order(
  p_action_id   uuid,
  p_reason      text,
  p_replacement jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old public.actions;
  v_new uuid := gen_random_uuid();
begin
  -- The same refusals as discontinuing it: signed in, may place orders, a
  -- reason, an order still open.
  perform public.discontinue_order(p_action_id, p_reason);

  select * into v_old from public.actions where id = p_action_id;
  if v_old.category::text not in ('nursingInstruction', 'monitoring') then
    raise exception 'Only a standing order is modified; repeat any other.'
      using errcode = '22023';
  end if;

  insert into public.actions
  select * from jsonb_populate_record(
    null::public.actions,
    coalesce(p_replacement, '{}'::jsonb) || jsonb_build_object(
      'id',              v_new,
      'plan_id',         v_old.plan_id,
      'patient_id',      v_old.patient_id,
      'encounter_id',    v_old.encounter_id,
      'category',        v_old.category,
      'requested_by_id', auth.uid()::text,
      'details',         coalesce(p_replacement -> 'details', '{}'::jsonb)
                           || jsonb_build_object('replacesId', v_old.id),
      'created_at',      now(),
      'updated_at',      now(),
      'acknowledged_at', null,
      'acknowledged_by', null,
      'acknowledged_by_name', null
    )
  );

  update public.actions
     set details = coalesce(details, '{}'::jsonb) || jsonb_build_object('replacedById', v_new)
   where id = v_old.id;
  return v_new;
end;
$$;

comment on function public.replace_order(uuid, text, jsonb) is
  'Discontinues a standing order with a reason and writes its replacement '
  'into the same plan, in one transaction. Returns the replacement''s id.';

revoke execute on function public.replace_order(uuid, text, jsonb) from public, anon;
grant execute on function public.replace_order(uuid, text, jsonb) to authenticated, service_role;
