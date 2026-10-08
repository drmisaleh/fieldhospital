-- A pharmacy step is recorded once, under the name of whoever is signed in.
--
-- 1. The requisition functions took who decided, who delivered and who
--    asked from the caller (p_decided_by, p_delivered_by, p_requested_by
--    and their ids): anyone who may manage stock could put a colleague's
--    name on a line of the controlled-drug register. They now take the
--    name and id from the session, as the other stock functions do.
-- 2. No stock function could tell a retry from a new request: an answer
--    lost on a poor network and asked for again received a delivery
--    twice, issued a supply twice, or moved a batch twice. Each now takes
--    p_request_id; the same request from the same person returns what the
--    first one did, and does nothing again (pharmacy_requests).

create table if not exists public.pharmacy_requests (
  request_id   uuid primary key,
  kind         text not null,
  performed_by uuid not null,
  result       uuid,
  created_at   timestamptz not null default now()
);
alter table public.pharmacy_requests enable row level security;
revoke all on public.pharmacy_requests from anon, authenticated;
comment on table public.pharmacy_requests is
  'One row per pharmacy request taken: a retry with the same request_id returns its result. Only reachable through SECURITY DEFINER functions.';

-- Claims [p_request_id] for [p_kind]: null when it is new (and now taken),
-- else {"result": <what the first one returned>}. A second call waits for
-- the first to commit or roll back, as the primary key makes it.
create or replace function public._pharmacy_request(p_request_id uuid, p_kind text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.pharmacy_requests;
begin
  if p_request_id is null then
    return null;
  end if;
  insert into public.pharmacy_requests (request_id, kind, performed_by)
  values (p_request_id, p_kind, auth.uid())
  on conflict (request_id) do nothing;
  if found then
    return null;
  end if;
  select * into v_row from public.pharmacy_requests where request_id = p_request_id;
  if v_row.performed_by is distinct from auth.uid() or v_row.kind <> p_kind then
    raise exception 'That request id was used for something else.' using errcode = '22023';
  end if;
  return jsonb_build_object('result', v_row.result);
end;
$$;

create or replace function public._pharmacy_request_done(p_request_id uuid, p_result uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.pharmacy_requests set result = p_result where request_id = p_request_id;
$$;

revoke execute on function public._pharmacy_request(uuid, text) from public, anon, authenticated;
revoke execute on function public._pharmacy_request_done(uuid, uuid) from public, anon, authenticated;

drop function if exists public.dispense_medication_order(uuid,text,numeric,text,integer,text,date,text,text,boolean,uuid,uuid);
create function public.dispense_medication_order(p_order_id uuid, p_kind text, p_quantity numeric, p_unit text, p_days_supply integer DEFAULT NULL::integer, p_batch_number text DEFAULT NULL::text, p_expiry_date date DEFAULT NULL::date, p_received_by text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_settle boolean DEFAULT false, p_stock_item_id uuid DEFAULT NULL::uuid, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seen    jsonb;
  v_order   public.medication_orders;
  v_item    public.stock_items;
  v_uid     uuid := auth.uid();
  v_name    text;
  v_unit    text := trim(coalesce(p_unit, ''));
  v_batch   text := nullif(trim(coalesce(p_batch_number, '')), '');
  v_expiry  date := p_expiry_date;
  v_now     timestamptz := now();
  v_on_ward numeric;
  v_left    numeric;
  v_until   timestamptz;
  v_supply  jsonb;
  v_id      uuid;
  v_what    text;
  v_witness text;
  v_witness_id uuid;
begin
  if not public.has_permission('dispense_medication') then
    raise exception 'You do not have permission to dispense medication.' using errcode = '42501';
  end if;
  -- A retry of a request already taken returns what it returned.
  v_seen := public._pharmacy_request(p_request_id, 'dispense');
  if v_seen is not null then
    return (v_seen ->> 'result')::uuid;
  end if;
  if p_kind not in ('initial', 'refill', 'return', 'takeHome') then
    raise exception 'Unknown kind of dispensing: %.', p_kind using errcode = '22023';
  end if;
  if p_quantity is null or p_quantity < 0
     or (p_quantity = 0 and not (p_kind = 'return' and coalesce(p_settle, false))) then
    raise exception 'Enter a quantity above zero.' using errcode = '22023';
  end if;
  if p_days_supply is not null and p_days_supply <= 0 then
    raise exception 'Days covered must be above zero.' using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found then
    raise exception 'Medication order % was not found.', p_order_id using errcode = 'P0002';
  end if;

  if p_stock_item_id is not null then
    select * into v_item from public.stock_items where id = p_stock_item_id for update;
    if not found then
      raise exception 'Stock batch % was not found.', p_stock_item_id using errcode = 'P0002';
    end if;
    if v_order.drug_product_id is not null and v_item.drug_product_id <> v_order.drug_product_id then
      raise exception 'That batch is a different product from the one prescribed.' using errcode = 'P0001';
    end if;
    v_unit   := v_item.unit;
    v_batch  := v_item.batch_number;
    v_expiry := v_item.expiry_date;
  end if;

  if v_unit = '' then
    raise exception 'Enter the unit dispensed.' using errcode = '22023';
  end if;
  if p_kind <> 'return' and v_expiry is not null and v_expiry < current_date then
    raise exception 'That batch expired on %.', v_expiry using errcode = '22023';
  end if;

  v_on_ward := coalesce((v_order.supply ->> 'quantityOnWard')::numeric, 0);
  if p_kind <> 'return' and v_order.status not in ('active', 'onHold') then
    raise exception 'Only an active or held order can be dispensed; this one is %.', v_order.status
      using errcode = 'P0001';
  end if;
  if p_kind = 'return' and p_quantity > v_on_ward then
    raise exception 'Only % % is on the ward to return.', trim_scale(v_on_ward),
      coalesce(v_order.supply ->> 'unit', v_unit) using errcode = 'P0001';
  end if;

  v_witness_id := public._consume_witness_attestation(p_witness_attestation_id, p_order_id, 'pharmacy');
  v_witness := public.pharmacy_check_witness(coalesce(v_item.drug_product_id, v_order.drug_product_id), v_witness_id);
  select name into v_name from public.profiles where id = v_uid;

  insert into public.dispense_events (
    medication_order_id, patient_id, encounter_id, drug_product_id, stock_item_id, medication_name,
    kind, quantity, unit, days_supply, batch_number, expiry_date,
    dispensed_by, dispensed_by_id, dispensed_at, received_by, notes, witness_id, witness_name
  ) values (
    p_order_id, v_order.patient_id, v_order.encounter_id,
    coalesce(v_item.drug_product_id, v_order.drug_product_id), v_item.id, v_order.medication_name,
    p_kind, p_quantity, v_unit, p_days_supply, v_batch, v_expiry,
    coalesce(v_name, 'Pharmacy'), v_uid, v_now,
    nullif(trim(coalesce(p_received_by, '')), ''), nullif(trim(coalesce(p_notes, '')), ''),
    case when v_witness is null then null else v_witness_id end, v_witness
  )
  returning id into v_id;

  -- Off the shelf, or back onto it. The ledger refuses more than is there.
  if v_item.id is not null and p_quantity > 0 then
    insert into public.stock_movements
      (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, performed_at,
       reason, witness_id, witness_name)
    values
      (v_item.id,
       case when p_kind = 'return' then 'return' else 'dispense' end,
       case when p_kind = 'return' then p_quantity else -p_quantity end,
       v_id, coalesce(v_name, 'Pharmacy'), v_uid, v_now, v_order.medication_name,
       case when v_witness is null then null else v_witness_id end, v_witness);
  end if;

  if p_kind in ('initial', 'refill') then
    v_until := case
      when p_days_supply is null then (v_order.supply ->> 'suppliedUntil')::timestamptz
      else greatest(coalesce((v_order.supply ->> 'suppliedUntil')::timestamptz, v_now), v_now)
           + make_interval(days => p_days_supply)
    end;
    v_supply := jsonb_build_object(
      'quantityOnWard',  v_on_ward + p_quantity,
      'unit',            v_unit,
      'lastDispensedAt', v_now,
      'suppliedUntil',   v_until
    );
  elsif p_kind = 'return' then
    v_left := v_on_ward - p_quantity;
    v_supply := case
      when coalesce(p_settle, false) or v_left <= 0
        then coalesce(v_order.supply, '{}'::jsonb)
             || jsonb_build_object('quantityOnWard', 0, 'suppliedUntil', null)
      else v_order.supply || jsonb_build_object('quantityOnWard', v_left)
    end;
  end if;

  if v_supply is not null then
    perform set_config('app.medication_supply', 'on', true);
    update public.medication_orders
       set supply = v_supply, updated_at = now()
     where id = p_order_id;
    perform set_config('app.medication_supply', 'off', true);
  end if;

  v_what := case p_kind
    when 'initial'  then 'Issued '
    when 'refill'   then 'Refilled '
    when 'takeHome' then 'Take-home '
    else 'Returned '
  end || trim_scale(p_quantity) || ' ' || v_unit
    || case when v_batch is not null then ' (batch ' || v_batch || ')' else '' end
    || case when p_days_supply is not null then ' for ' || p_days_supply || ' days' else '' end
    || case when p_kind = 'return' and coalesce(p_settle, false) then '; nothing more to come back' else '' end
    || case when v_witness is not null then '; witnessed by ' || v_witness else '' end;

  insert into public.medication_order_actions
    (id, medication_order_id, medication_name, action_type, performed_by_id, performed_at, notes, plan_id)
  values
    (gen_random_uuid(), p_order_id, v_order.medication_name,
     (case when p_kind = 'return' then 'dispenseReturn' else 'dispense' end)::public.medication_order_action_type,
     v_uid::text, v_now,
     v_what || coalesce('. ' || nullif(trim(coalesce(p_notes, '')), ''), ''),
     v_order.plan_id);

  perform public._pharmacy_request_done(p_request_id, v_id);
  return v_id;
end;
$function$;

drop function if exists public.receive_stock(uuid,text,date,numeric,text,text,text,uuid);
create function public.receive_stock(p_drug_product_id uuid, p_batch_number text, p_expiry_date date, p_quantity numeric, p_unit text DEFAULT NULL::text, p_location text DEFAULT 'pharmacy'::text, p_reason text DEFAULT NULL::text, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seen    jsonb;
  v_product  public.drug_products;
  v_item     public.stock_items;
  v_batch    text := trim(coalesce(p_batch_number, ''));
  v_location text;
  v_unit     text;
  v_witness  text;
  v_witness_id uuid;
  v_name     text;
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  -- A retry of a request already taken returns what it returned.
  v_seen := public._pharmacy_request(p_request_id, 'receive');
  if v_seen is not null then
    return (v_seen ->> 'result')::uuid;
  end if;
  if v_batch = '' then
    raise exception 'Enter the batch number.' using errcode = '22023';
  end if;
  if p_expiry_date is null then
    raise exception 'Enter the expiry date.' using errcode = '22023';
  end if;
  if p_expiry_date < current_date then
    raise exception 'That batch has already expired.' using errcode = '22023';
  end if;
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Enter a quantity above zero.' using errcode = '22023';
  end if;

  v_location := public.stock_location_code(coalesce(nullif(trim(coalesce(p_location, '')), ''), 'pharmacy'));

  select * into v_product from public.drug_products where id = p_drug_product_id;
  if not found then
    raise exception 'Product % was not found.', p_drug_product_id using errcode = 'P0002';
  end if;
  if not v_product.is_active then
    raise exception '% % is archived; reactivate it before receiving stock.',
      v_product.generic_name, v_product.strength using errcode = 'P0001';
  end if;
  v_unit := coalesce(nullif(trim(coalesce(p_unit, '')), ''), v_product.dispensing_unit);
  v_witness_id := public._consume_witness_attestation(p_witness_attestation_id, p_drug_product_id, 'pharmacy');
  v_witness := public.pharmacy_check_witness(v_product.id, v_witness_id);

  select * into v_item
    from public.stock_items
   where drug_product_id = v_product.id
     and lower(trim(location)) = lower(v_location)
     and batch_number = v_batch
   for update;
  if found then
    if v_item.expiry_date <> p_expiry_date then
      raise exception 'Batch % is already recorded with expiry %.', v_batch, v_item.expiry_date
        using errcode = 'P0001';
    end if;
    if v_item.unit <> v_unit then
      raise exception 'Batch % is counted in %.', v_batch, v_item.unit using errcode = 'P0001';
    end if;
  else
    insert into public.stock_items (drug_product_id, location, batch_number, expiry_date, unit)
    values (v_product.id, v_location, v_batch, p_expiry_date, v_unit)
    returning * into v_item;
  end if;

  select name into v_name from public.profiles where id = auth.uid();
  insert into public.stock_movements
    (stock_item_id, kind, quantity, performed_by, performed_by_id, reason, witness_id, witness_name)
  values
    (v_item.id, 'receipt', p_quantity, coalesce(v_name, 'Pharmacy'), auth.uid(),
     nullif(trim(coalesce(p_reason, '')), ''),
     case when v_witness is null then null else v_witness_id end, v_witness);
  perform public._pharmacy_request_done(p_request_id, v_item.id);
  return v_item.id;
end;
$function$;

drop function if exists public.adjust_stock(uuid,text,numeric,text,uuid);
create function public.adjust_stock(p_stock_item_id uuid, p_kind text, p_quantity numeric, p_reason text, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seen    jsonb;
  v_item    public.stock_items;
  v_delta   numeric;
  v_witness text;
  v_witness_id uuid;
  v_name    text;
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  -- A retry of a request already taken returns what it returned.
  v_seen := public._pharmacy_request(p_request_id, 'adjust');
  if v_seen is not null then
    return;
  end if;
  if p_kind not in ('adjustment', 'expired', 'damaged') then
    raise exception 'A stock adjustment is a count or a write-off, not %.', p_kind using errcode = '22023';
  end if;
  if nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'Give a reason.' using errcode = '22023';
  end if;
  select * into v_item from public.stock_items where id = p_stock_item_id for update;
  if not found then
    raise exception 'Stock batch % was not found.', p_stock_item_id using errcode = 'P0002';
  end if;

  if p_kind = 'adjustment' then
    if p_quantity is null or p_quantity < 0 then
      raise exception 'A count cannot be negative.' using errcode = '22023';
    end if;
    v_delta := p_quantity - v_item.quantity_on_hand;
    if v_delta = 0 then
      raise exception 'The count matches the stock; there is nothing to adjust.' using errcode = '22023';
    end if;
  else
    if p_quantity is null or p_quantity <= 0 then
      raise exception 'Enter a quantity above zero.' using errcode = '22023';
    end if;
    v_delta := -p_quantity;
  end if;

  v_witness_id := public._consume_witness_attestation(p_witness_attestation_id, p_stock_item_id, 'pharmacy');
  v_witness := public.pharmacy_check_witness(v_item.drug_product_id, v_witness_id);
  select name into v_name from public.profiles where id = auth.uid();
  insert into public.stock_movements
    (stock_item_id, kind, quantity, performed_by, performed_by_id, reason, witness_id, witness_name)
  values
    (v_item.id, p_kind, v_delta, coalesce(v_name, 'Pharmacy'), auth.uid(), trim(p_reason),
     case when v_witness is null then null else v_witness_id end, v_witness);
end;
$function$;

drop function if exists public.transfer_stock(uuid,text,numeric,text,uuid);
create function public.transfer_stock(p_stock_item_id uuid, p_to_location text, p_quantity numeric, p_reason text DEFAULT NULL::text, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seen    jsonb;
  v_item    public.stock_items;
  v_target  public.stock_items;
  v_to      text;
  v_ref     uuid := gen_random_uuid();
  v_witness text;
  v_witness_id uuid;
  v_name    text;
  v_reason  text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  -- A retry of a request already taken returns what it returned.
  v_seen := public._pharmacy_request(p_request_id, 'transfer');
  if v_seen is not null then
    return (v_seen ->> 'result')::uuid;
  end if;
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Enter a quantity above zero.' using errcode = '22023';
  end if;

  v_to := public.stock_location_code(p_to_location);

  select * into v_item from public.stock_items where id = p_stock_item_id for update;
  if not found then
    raise exception 'Stock batch % was not found.', p_stock_item_id using errcode = 'P0002';
  end if;
  if lower(trim(v_item.location)) = lower(v_to) then
    raise exception 'The stock is already in %.', v_item.location using errcode = '22023';
  end if;

  v_witness_id := public._consume_witness_attestation(p_witness_attestation_id, p_stock_item_id, 'pharmacy');
  v_witness := public.pharmacy_check_witness(v_item.drug_product_id, v_witness_id);

  select * into v_target
    from public.stock_items
   where drug_product_id = v_item.drug_product_id
     and lower(trim(location)) = lower(v_to)
     and batch_number = v_item.batch_number
   for update;
  if not found then
    insert into public.stock_items (drug_product_id, location, batch_number, expiry_date, unit)
    values (v_item.drug_product_id, v_to, v_item.batch_number, v_item.expiry_date, v_item.unit)
    returning * into v_target;
  end if;

  select name into v_name from public.profiles where id = auth.uid();
  insert into public.stock_movements
    (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, reason, witness_id, witness_name)
  values
    (v_item.id, 'transferOut', -p_quantity, v_ref, coalesce(v_name, 'Pharmacy'), auth.uid(),
     coalesce(v_reason, 'To ' || v_to), case when v_witness is null then null else v_witness_id end, v_witness),
    (v_target.id, 'transferIn', p_quantity, v_ref, coalesce(v_name, 'Pharmacy'), auth.uid(),
     coalesce(v_reason, 'From ' || v_item.location), case when v_witness is null then null else v_witness_id end, v_witness);
  perform public._pharmacy_request_done(p_request_id, v_target.id);
  return v_target.id;
end;
$function$;

drop function if exists public.deliver_stock_requisition(uuid,jsonb,uuid,text,uuid);
create function public.deliver_stock_requisition(p_requisition_id uuid, p_deliveries jsonb, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seen    jsonb;
  v_req      public.stock_requisitions;
  v_line     public.stock_requisition_lines;
  v_delivery jsonb;
  v_qty      numeric;
  v_left     numeric;
  v_take     numeric;
  v_item     public.stock_items;
  v_target   public.stock_items;
  v_witness  text;
  v_witness_id uuid;
  v_name     text;
  v_uid      uuid := auth.uid();
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  -- A retry of a request already taken returns what it returned.
  v_seen := public._pharmacy_request(p_request_id, 'deliver');
  if v_seen is not null then
    return;
  end if;
  select * into v_req from public.stock_requisitions where id = p_requisition_id for update;
  if not found then
    raise exception 'Requisition % was not found.', p_requisition_id using errcode = 'P0002';
  end if;
  if v_req.status not in ('approved', 'requested') then
    raise exception 'That requisition is %; it cannot be delivered.', v_req.status using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_deliveries) <> 'array' or p_deliveries = '[]'::jsonb then
    raise exception 'Nothing to deliver.' using errcode = '22023';
  end if;

  v_witness_id := public._consume_witness_attestation(p_witness_attestation_id, p_requisition_id, 'pharmacy');
  select name into v_name from public.profiles where id = v_uid;
  v_name := coalesce(v_name, 'Pharmacy');

  for v_delivery in select * from jsonb_array_elements(p_deliveries) loop
    select * into v_line from public.stock_requisition_lines
     where id = (v_delivery ->> 'lineId')::uuid and requisition_id = p_requisition_id for update;
    if not found then
      raise exception 'Line % is not part of requisition %.', v_delivery ->> 'lineId', p_requisition_id
        using errcode = 'P0002';
    end if;
    if v_line.status = 'rejected' then
      raise exception 'That line was rejected.' using errcode = 'P0001';
    end if;

    v_qty := coalesce((v_delivery ->> 'quantity')::numeric, v_line.quantity - v_line.delivered_quantity);
    if v_qty is null or v_qty <= 0 then
      raise exception 'Enter a quantity above zero to deliver.' using errcode = '22023';
    end if;
    if v_line.delivered_quantity + v_qty > v_line.quantity then
      raise exception 'That line asked for %; delivering more would take it past that.',
        trim_scale(v_line.quantity) using errcode = 'P0001';
    end if;

    v_witness := public.pharmacy_check_witness(v_line.drug_product_id, v_witness_id);
    v_left := v_qty;

    -- One named batch, or the pharmacy's in-date stock first to expire.
    while v_left > 0 loop
      if v_delivery ->> 'stockItemId' is not null then
        select * into v_item from public.stock_items
         where id = (v_delivery ->> 'stockItemId')::uuid for update;
        if not found then
          raise exception 'Stock batch % was not found.', v_delivery ->> 'stockItemId' using errcode = 'P0002';
        end if;
        if v_item.drug_product_id <> v_line.drug_product_id then
          raise exception 'That batch is a different product from the one asked for.' using errcode = 'P0001';
        end if;
      else
        select * into v_item from public.stock_items
         where drug_product_id = v_line.drug_product_id
           and lower(trim(location)) = 'pharmacy'
           and quantity_on_hand > 0
           and (expiry_date is null or expiry_date >= current_date)
         order by expiry_date nulls last, batch_number
         limit 1
         for update;
      end if;
      if not found then
        raise exception 'The pharmacy has no in-date batch of that product left; % short.',
          trim_scale(v_left) using errcode = 'P0001';
      end if;

      v_take := least(v_left, v_item.quantity_on_hand);

      select * into v_target from public.stock_items
       where drug_product_id = v_line.drug_product_id
         and lower(trim(location)) = lower(v_req.location)
         and batch_number = v_item.batch_number
       for update;
      if not found then
        insert into public.stock_items (drug_product_id, location, batch_number, expiry_date, unit)
        values (v_line.drug_product_id, v_req.location, v_item.batch_number, v_item.expiry_date, v_item.unit)
        returning * into v_target;
      end if;

      insert into public.stock_movements
        (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, reason, witness_id, witness_name)
      values
        (v_item.id, 'transferOut', -v_take, p_requisition_id, v_name, v_uid,
         'Requisition: to ' || v_req.location, case when v_witness is null then null else v_witness_id end, v_witness),
        (v_target.id, 'transferIn', v_take, p_requisition_id, v_name, v_uid,
         'Requisition: from the pharmacy', case when v_witness is null then null else v_witness_id end, v_witness);

      v_left := v_left - v_take;
      if v_delivery ->> 'stockItemId' is not null and v_left > 0 then
        raise exception 'Only % of batch % was in stock; % short.',
          trim_scale(v_item.quantity_on_hand), v_item.batch_number, trim_scale(v_left)
          using errcode = 'P0001';
      end if;
    end loop;

    update public.stock_requisition_lines
       set delivered_quantity = delivered_quantity + v_qty,
           status = case when delivered_quantity + v_qty >= quantity then 'delivered' else status end
     where id = v_line.id;
  end loop;

  if not exists (select 1 from public.stock_requisition_lines
                  where requisition_id = p_requisition_id and status = 'pending') then
    update public.stock_requisitions
       set status = 'delivered', delivered_at = now()
     where id = p_requisition_id;
  end if;
end;
$function$;

drop function if exists public.decide_stock_requisition(uuid,boolean,text,text,uuid);
create function public.decide_stock_requisition(p_requisition_id uuid, p_approve boolean, p_note text DEFAULT NULL::text, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seen    jsonb;
  v_req  public.stock_requisitions;
  v_uid  uuid := auth.uid();
  v_name text;
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  -- A retry of a request already taken returns what it returned.
  v_seen := public._pharmacy_request(p_request_id, 'decide');
  if v_seen is not null then
    return;
  end if;
  select * into v_req from public.stock_requisitions where id = p_requisition_id for update;
  if not found then
    raise exception 'Requisition % was not found.', p_requisition_id using errcode = 'P0002';
  end if;
  if v_req.status <> 'requested' then
    raise exception 'That requisition is already %.', v_req.status using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = v_uid;
  update public.stock_requisitions
     set status = case when p_approve then 'approved' else 'rejected' end,
         decided_by = coalesce(v_name, 'Pharmacy'),
         decided_by_id = v_uid,
         decided_at = now(),
         decision_note = nullif(trim(coalesce(p_note, '')), '')
   where id = p_requisition_id;

  if not p_approve then
    update public.stock_requisition_lines set status = 'rejected'
     where requisition_id = p_requisition_id and status = 'pending';
  end if;
end;
$function$;

drop function if exists public.create_stock_requisition(text,jsonb,text,text,text,uuid);
create function public.create_stock_requisition(p_location text, p_lines jsonb, p_priority text DEFAULT 'routine'::text, p_note text DEFAULT NULL::text, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seen    jsonb;
  v_id      uuid := gen_random_uuid();
  v_line    jsonb;
  v_product public.drug_products;
  v_uid     uuid := auth.uid();
  v_name    text;
begin
  if not public.has_permission('request_ward_stock') then
    raise exception 'You do not have permission to request stock.' using errcode = '42501';
  end if;
  -- A retry of a request already taken returns what it returned.
  v_seen := public._pharmacy_request(p_request_id, 'requisition');
  if v_seen is not null then
    return (v_seen ->> 'result')::uuid;
  end if;
  if p_priority not in ('routine', 'urgent') then
    raise exception 'Unknown priority: %.', p_priority using errcode = '22023';
  end if;
  if jsonb_typeof(p_lines) <> 'array' or p_lines = '[]'::jsonb then
    raise exception 'A requisition needs at least one product.' using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = v_uid;
  v_name := nullif(trim(coalesce(v_name, '')), '');

  insert into public.stock_requisitions (id, location, priority, note, requested_by, requested_by_id)
  values (v_id, trim(p_location), p_priority,
          nullif(trim(coalesce(p_note, '')), ''),
          coalesce(v_name, 'Ward'), v_uid);

  for v_line in select * from jsonb_array_elements(p_lines) loop
    select * into v_product from public.drug_products
     where id = (v_line ->> 'drugProductId')::uuid;
    if not found then
      raise exception 'Product % was not found.', v_line ->> 'drugProductId' using errcode = 'P0002';
    end if;
    if not v_product.is_active then
      raise exception '% is archived; reactivate it before requesting it.', v_product.generic_name
        using errcode = 'P0001';
    end if;
    if (v_line ->> 'quantity')::numeric is null or (v_line ->> 'quantity')::numeric <= 0 then
      raise exception 'Enter a quantity above zero for %.', v_product.generic_name using errcode = '22023';
    end if;

    insert into public.stock_requisition_lines (requisition_id, drug_product_id, quantity, unit, note)
    values (v_id, v_product.id, (v_line ->> 'quantity')::numeric,
            nullif(trim(coalesce(v_line ->> 'unit', '')), ''),
            nullif(trim(coalesce(v_line ->> 'note', '')), ''));
  end loop;

  perform public._pharmacy_request_done(p_request_id, v_id);
  return v_id;
end;
$function$;

do $$
declare
  f regprocedure;
begin
  for f in
    select p.oid::regprocedure from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname in ('dispense_medication_order', 'receive_stock', 'adjust_stock', 'transfer_stock',
                         'deliver_stock_requisition', 'decide_stock_requisition', 'create_stock_requisition')
  loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;
