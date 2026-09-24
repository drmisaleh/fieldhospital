-- Two clinicians adjusting the same order at the same time both succeeded:
-- the function read the original without a lock, never asked whether it was
-- still active, and took the successor's version number from the client.
-- Each call discontinued the original (harmlessly, twice) and inserted its
-- own active successor, so the patient ended up with two active orders for
-- the drug, both claiming the same version, at two different doses.
--
-- The original is now locked for the length of the call and must still be
-- adjustable; the second caller sees the first one's discontinuation and is
-- refused with a message that says why. The successor's version is computed
-- here from the locked row, and a unique index on (parent, version) makes a
-- duplicate impossible even if some other path forgets the lock.

create unique index if not exists medication_orders_parent_version_uidx
  on public.medication_orders (parent_order_id, version)
  where parent_order_id is not null;

create or replace function public.modify_medication_order_atomic(
  p_original_order_id uuid,
  p_new_order jsonb,
  p_effective_date timestamptz,
  p_adjustment_reason text,
  p_prescribing_clinician text,
  p_changes jsonb,
  p_new_occurrences jsonb,
  p_prescribing_clinician_id text default null
)
returns uuid
language plpgsql
as $$
declare
  v_new_id uuid;
  v_orig public.medication_orders%rowtype;
  v_occurrence jsonb;
begin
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
           'version', v_orig.version + 1,
           'effective_date', p_effective_date,
           'start_at', p_effective_date,
           'status', 'active',
           'discontinued_at', null,
           'discontinued_by', null,
           'discontinued_by_id', null,
           'discontinue_reason', null,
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
    (id, medication_order_id, medication_name, action_type, performed_by_id, performed_at, reason, changes, plan_id)
  values
    (gen_random_uuid(), v_new_id, coalesce(v_orig.medication_name, p_new_order->>'medication_name'),
     'adjust', p_prescribing_clinician_id, now(), p_adjustment_reason, p_changes,
     nullif(p_new_order->>'plan_id', '')::uuid);

  return v_new_id;
end;
$$;

notify pgrst, 'reload schema';
