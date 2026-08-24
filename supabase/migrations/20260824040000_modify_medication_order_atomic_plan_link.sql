-- Migration: Record plan_id/plan_title on the ADJUST audit log entry written
-- by modify_medication_order_atomic. plan_id is read straight out of
-- p_new_order (already carries the caller's resolved planId, snake-cased to
-- plan_id) — no new parameter needed for it. plan_title has no home on the
-- order itself, so it's added as a new trailing default-valued parameter,
-- backward compatible with existing callers that don't pass it.

create or replace function public.modify_medication_order_atomic(
  p_original_order_id uuid,
  p_new_order jsonb,
  p_effective_date timestamptz,
  p_adjustment_reason text,
  p_prescribing_clinician text,
  p_changes jsonb,
  p_new_occurrences jsonb, -- jsonb array, each element shaped like medication_occurrences columns
  p_prescribing_clinician_id text default null,
  p_plan_title text default null
)
returns uuid
language plpgsql
as $$
declare
  v_new_id uuid;
  v_med_name text;
  v_occurrence jsonb;
begin
  select medication_name into v_med_name
  from public.medication_orders where id = p_original_order_id;

  update public.medication_orders
  set status = 'discontinued',
      stop_at = p_effective_date,
      discontinued_at = now(),
      discontinued_by = p_prescribing_clinician,
      discontinued_by_id = p_prescribing_clinician_id,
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
           'effective_date', p_effective_date,
           'start_at', p_effective_date,
           'status', 'active',
           'created_at', now(),
           'updated_at', now()
         )
  )
  returning id into v_new_id;

  for v_occurrence in select * from jsonb_array_elements(p_new_occurrences)
  loop
    insert into public.medication_occurrences
    select * from jsonb_populate_record(
      null::public.medication_occurrences,
      (v_occurrence - 'id')
        || jsonb_build_object(
             'id', gen_random_uuid(),
             'medication_order_id', v_new_id,
             'created_at', now()
           )
    )
    on conflict (medication_order_id, scheduled_date_time) do nothing;
  end loop;

  insert into public.medication_order_actions
    (id, medication_order_id, medication_name, action_type, performed_by, performed_by_id, performed_at, reason, changes, plan_id, plan_title)
  values
    (gen_random_uuid(), v_new_id, coalesce(v_med_name, p_new_order->>'medication_name'),
     'adjust', p_prescribing_clinician, p_prescribing_clinician_id, now(), p_adjustment_reason, p_changes,
     nullif(p_new_order->>'plan_id', '')::uuid, p_plan_title);

  return v_new_id;
end;
$$;
