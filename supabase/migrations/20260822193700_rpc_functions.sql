-- Phase 2 addition (not pure Phase 1 schema): three Postgres functions
-- backing SupabaseDatabaseService operations that Firestore could do as a
-- single atomic multi-field/multi-document write, but which the Phase 1
-- schema's JSONB consolidation would otherwise turn into a client-side
-- read-modify-write with a real lost-update race:
--
-- 1. Firestore's updateSurgeryAnesthesia/Nursing/OpReport did a plain
--    top-level-field `.update()` (atomic, no read needed) because
--    anesthesiaRecord/nursingRecord/operativeReport were separate top-level
--    document fields. The actions table's `details jsonb` column merges all
--    three into one blob (see actions_and_fluids.sql), so writing just one
--    of them now needs a targeted jsonb_set, not a whole-column overwrite.
-- 2. modifyMedicationOrder / modifyMedicationOrderAtomic used a Firestore
--    batch (multiple documents committed together, all-or-nothing). PostgREST
--    has no multi-table transaction primitive from the client, so the same
--    guarantee requires a database function.

-- Shallow-merges [p_patch] into the actions.details JSONB column (top-level
-- keys in p_patch overwrite the same key in details; everything else in
-- details is left untouched). Serves both the surgery sub-record writes
-- (updateSurgeryAnesthesia/Nursing/OpReport, one key each) and
-- updateActionStatus's technicianNotes/consultantNotes dual-field write
-- (two keys in one call).
create or replace function public.merge_action_details(
  p_action_id uuid,
  p_patch jsonb
)
returns void
language sql
as $$
  update public.actions
  set details = coalesce(details, '{}'::jsonb) || p_patch,
      updated_at = now()
  where id = p_action_id;
$$;

-- Discontinues the original order and inserts the new regimen version in one
-- transaction. p_new_order's keys must match medication_orders' column names
-- (i.e. already translated to snake_case by the caller) and will be cast via
-- jsonb_populate_record — id/created_at/updated_at/status/parent_order_id/
-- effective_date/start_at in p_new_order are ignored/overwritten by this
-- function so the caller doesn't need to compute them.
create or replace function public.modify_medication_order(
  p_original_order_id uuid,
  p_new_order jsonb,
  p_effective_date timestamptz
)
returns uuid
language plpgsql
as $$
declare
  v_new_id uuid;
begin
  update public.medication_orders
  set status = 'discontinued',
      stop_at = p_effective_date,
      updated_at = p_effective_date
  where id = p_original_order_id;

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

  return v_new_id;
end;
$$;

-- Full atomic regimen-adjustment: discontinue the original order, cancel its
-- future 'scheduled' occurrences, insert the new order version, insert its
-- pre-computed occurrences, and write the ADJUST audit log entry — matching
-- modifyMedicationOrderAtomic's Firestore batch exactly (see
-- database_service.dart's doc comment on that method: "a mid-sequence
-- failure can never leave the patient with no active order for the drug").
create or replace function public.modify_medication_order_atomic(
  p_original_order_id uuid,
  p_new_order jsonb,
  p_effective_date timestamptz,
  p_adjustment_reason text,
  p_prescribing_clinician text,
  p_changes jsonb,
  p_new_occurrences jsonb -- jsonb array, each element shaped like medication_occurrences columns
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
    (id, medication_order_id, medication_name, action_type, performed_by, performed_at, reason, changes)
  values
    (gen_random_uuid(), v_new_id, coalesce(v_med_name, p_new_order->>'medication_name'),
     'adjust', p_prescribing_clinician, now(), p_adjustment_reason, p_changes);

  return v_new_id;
end;
$$;
