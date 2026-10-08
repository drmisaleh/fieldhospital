-- The pharmacy's ledger is written only by its functions, kept as written,
-- and only staff still at work may do anything.
--
--   1. anon and authenticated held INSERT, UPDATE, DELETE and TRUNCATE on
--      the stock and dispensing tables. Row security has no write policy
--      there, so the API could not use them, but TRUNCATE is not covered by
--      row security at all. The grants go: the functions that write these
--      tables run as their owner.
--   2. stock_movements and dispense_events are append-only: a correction is
--      a new row, never an edit or a deletion. The one change allowed is a
--      dispense event's patient, when an unidentified casualty is merged
--      into their record (merge_mci_patient).
--   3. has_permission answers false for a deactivated profile: a pharmacist
--      taken off the roster kept their rights until their session expired.
--   4. anon can no longer call modify_medication_order,
--      modify_medication_order_atomic or discrete_dose_volume_ml.

-- 1. No writes but through the functions
revoke insert, update, delete, truncate, references, trigger
  on public.stock_movements, public.dispense_events, public.stock_items, public.stock_locations,
     public.stock_requisitions, public.stock_requisition_lines, public.stock_count_discrepancies
  from anon, authenticated;
revoke all
  on public.stock_movements, public.dispense_events, public.stock_items, public.stock_locations,
     public.stock_requisitions, public.stock_requisition_lines, public.stock_count_discrepancies
  from anon;

-- 2. Append-only
create or replace function public.pharmacy_ledger_append_only()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_what text := case tg_table_name when 'stock_movements' then 'stock ledger' else 'dispensing record' end;
begin
  if tg_op = 'DELETE' then
    raise exception 'The % is kept as it was written; record a correction instead.', v_what
      using errcode = '42501';
  end if;
  -- A dispense event follows its patient when an unidentified casualty is
  -- merged into their record; nothing else about it changes.
  if tg_table_name = 'dispense_events'
     and (to_jsonb(new) - 'patient_id') = (to_jsonb(old) - 'patient_id') then
    return new;
  end if;
  raise exception 'The % is kept as it was written; record a correction instead.', v_what
    using errcode = '42501';
end;
$$;

drop trigger if exists stock_movements_append_only on public.stock_movements;
create trigger stock_movements_append_only
  before update or delete on public.stock_movements
  for each row execute function public.pharmacy_ledger_append_only();

drop trigger if exists dispense_events_append_only on public.dispense_events;
create trigger dispense_events_append_only
  before update or delete on public.dispense_events
  for each row execute function public.pharmacy_ledger_append_only();

-- 3. A deactivated profile holds no permission
create or replace function public.has_permission(p_perm text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_role  text;
  v_perms text[];
begin
  select role into v_role from public.profiles where id = auth.uid() and is_active;
  if v_role is null then
    return false;
  end if;

  -- No admin branch. Administering a system is a role somebody holds, not a
  -- permission it implies; if an administrator should be able to do a thing,
  -- the roles screen is where that is said. See the header.

  select permissions into v_perms from public.roles where id = v_role;
  return p_perm = any (v_perms);
end;
$$;

-- 4. Not for anon: it held them through PUBLIC, which every role is in.
revoke execute on function public.modify_medication_order(uuid, jsonb, timestamp with time zone) from public, anon;
revoke execute on function public.modify_medication_order_atomic(uuid, jsonb, timestamp with time zone, text, text, jsonb, jsonb, text) from public, anon;
revoke execute on function public.discrete_dose_volume_ml(public.medication_orders, public.medication_administration) from public, anon;
grant execute on function public.modify_medication_order(uuid, jsonb, timestamp with time zone) to authenticated, service_role;
grant execute on function public.modify_medication_order_atomic(uuid, jsonb, timestamp with time zone, text, text, jsonb, jsonb, text) to authenticated, service_role;
grant execute on function public.discrete_dose_volume_ml(public.medication_orders, public.medication_administration) to authenticated, service_role;
