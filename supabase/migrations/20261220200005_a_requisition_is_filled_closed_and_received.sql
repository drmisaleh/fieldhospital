-- A requisition is approved before it is delivered, can be filled in part
-- and closed, can be cancelled, and is received on the ward.
--
--   1. deliver_stock_requisition took a requisition still 'requested', so
--      one pharmacist delivered with no approval step. It now takes an
--      approved one only. A line can be skipped with a reason
--      ({"lineId", "skip": true, "reason"}) instead of failing the whole
--      delivery; a named batch must be in the pharmacy and in date, and
--      cannot be the ward's own; who delivered is kept.
--   2. close_stock_requisition: what is left is not coming - each line
--      still open is skipped with the reason, and the requisition closed.
--   3. cancel_stock_requisition: withdrawn before anything was delivered,
--      by the ward that asked or the pharmacy.
--   4. confirm_requisition_receipt: the ward says it arrived, with a note
--      of anything that did not.
--   5. create_stock_requisition takes the place from the registry and not
--      the pharmacy itself, and a line's unit is the product's when none
--      is given (it failed on a raw not-null error).
--   6. transfer_stock moves no expired batch.

alter table public.stock_requisitions
  add column if not exists delivered_by     text,
  add column if not exists delivered_by_id  uuid,
  add column if not exists closed_note      text,
  add column if not exists cancelled_by     text,
  add column if not exists cancelled_by_id  uuid,
  add column if not exists cancelled_at     timestamptz,
  add column if not exists received_by      text,
  add column if not exists received_by_id   uuid,
  add column if not exists received_at      timestamptz,
  add column if not exists receipt_note     text;
alter table public.stock_requisitions drop constraint if exists stock_requisitions_status_check;
alter table public.stock_requisitions add constraint stock_requisitions_status_check
  check (status in ('requested', 'approved', 'rejected', 'delivered', 'closed', 'cancelled'));

alter table public.stock_requisition_lines add column if not exists skip_reason text;
alter table public.stock_requisition_lines drop constraint if exists stock_requisition_lines_status_check;
alter table public.stock_requisition_lines add constraint stock_requisition_lines_status_check
  check (status in ('pending', 'delivered', 'rejected', 'skipped'));

-- 5. A requisition is from a ward in the registry
create or replace function public.create_stock_requisition(p_location text, p_lines jsonb, p_priority text DEFAULT 'routine'::text, p_note text DEFAULT NULL::text, p_request_id uuid DEFAULT NULL::uuid)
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
  v_loc     public.stock_locations;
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

  -- From the registry: a typed place is one no shelf and no portal finds.
  select * into v_loc from public.stock_locations
   where lower(btrim(code)) = lower(btrim(public.stock_location_code(p_location)));
  if v_loc.kind = 'pharmacy' then
    raise exception 'The pharmacy does not ask itself for stock; choose a ward.' using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = v_uid;
  v_name := nullif(trim(coalesce(v_name, '')), '');

  insert into public.stock_requisitions (id, location, priority, note, requested_by, requested_by_id)
  values (v_id, v_loc.code, p_priority,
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
            coalesce(nullif(trim(coalesce(v_line ->> 'unit', '')), ''), v_product.dispensing_unit),
            nullif(trim(coalesce(v_line ->> 'note', '')), ''));
  end loop;

  perform public._pharmacy_request_done(p_request_id, v_id);
  return v_id;
end;
$function$;

-- 1. Delivered once approved, line by line
create or replace function public.deliver_stock_requisition(p_requisition_id uuid, p_deliveries jsonb, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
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
  v_reason   text;
  v_any      boolean := false;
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
  if v_req.status = 'requested' then
    raise exception 'Approve the requisition before delivering it.' using errcode = 'P0001';
  end if;
  if v_req.status <> 'approved' then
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
    if v_line.status in ('rejected', 'skipped', 'delivered') then
      raise exception 'That line is already %.', v_line.status using errcode = 'P0001';
    end if;

    -- A line not coming is skipped, and why is said, rather than failing
    -- the delivery of the rest.
    if coalesce((v_delivery ->> 'skip')::boolean, false) then
      v_reason := nullif(btrim(coalesce(v_delivery ->> 'reason', '')), '');
      if v_reason is null then
        raise exception 'Say why that line is not delivered.' using errcode = '22023';
      end if;
      update public.stock_requisition_lines
         set status = 'skipped', skip_reason = v_reason
       where id = v_line.id;
      continue;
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
        if lower(btrim(v_item.location)) <> 'pharmacy' then
          raise exception 'Batch % is on %, not in the pharmacy.', v_item.batch_number, v_item.location
            using errcode = 'P0001';
        end if;
        if v_item.expiry_date < current_date then
          raise exception 'Batch % expired on %.', v_item.batch_number, v_item.expiry_date using errcode = 'P0001';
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

    v_any := true;
    update public.stock_requisition_lines
       set delivered_quantity = delivered_quantity + v_qty,
           status = case when delivered_quantity + v_qty >= quantity then 'delivered' else status end
     where id = v_line.id;
  end loop;

  if v_any then
    update public.stock_requisitions
       set delivered_by = v_name, delivered_by_id = v_uid, delivered_at = now()
     where id = p_requisition_id;
  end if;
  -- Nothing left to come: delivered, or closed when every line was skipped.
  if not exists (select 1 from public.stock_requisition_lines
                  where requisition_id = p_requisition_id and status = 'pending') then
    update public.stock_requisitions
       set status = case when exists (select 1 from public.stock_requisition_lines
                                        where requisition_id = p_requisition_id and delivered_quantity > 0)
                         then 'delivered' else 'closed' end
     where id = p_requisition_id;
  end if;
end;
$function$;

-- 6. No expired batch is moved
create or replace function public.transfer_stock(p_stock_item_id uuid, p_to_location text, p_quantity numeric, p_reason text DEFAULT NULL::text, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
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
  if v_item.expiry_date < current_date then
    raise exception 'Batch % expired on %; write it off rather than move it.', v_item.batch_number, v_item.expiry_date
      using errcode = 'P0001';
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

-- 2. Closed short: what is left is not coming
create or replace function public.close_stock_requisition(p_requisition_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req  public.stock_requisitions;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  if v_note is null then
    raise exception 'Say why the rest is not coming.' using errcode = '22023';
  end if;
  select * into v_req from public.stock_requisitions where id = p_requisition_id for update;
  if not found then
    raise exception 'Requisition % was not found.', p_requisition_id using errcode = 'P0002';
  end if;
  if v_req.status <> 'approved' then
    raise exception 'Only an approved requisition is closed short; this one is %.', v_req.status using errcode = 'P0001';
  end if;
  update public.stock_requisition_lines
     set status = 'skipped', skip_reason = v_note
   where requisition_id = p_requisition_id and status = 'pending';
  update public.stock_requisitions
     set status = 'closed', closed_note = v_note
   where id = p_requisition_id;
end;
$$;

-- 3. Withdrawn before anything arrived
create or replace function public.cancel_stock_requisition(p_requisition_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req    public.stock_requisitions;
  v_uid    uuid := auth.uid();
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  select * into v_req from public.stock_requisitions where id = p_requisition_id for update;
  if not found then
    raise exception 'Requisition % was not found.', p_requisition_id using errcode = 'P0002';
  end if;
  if not (public.has_permission('manage_stock')
          or (public.has_permission('request_ward_stock') and v_req.requested_by_id = v_uid)) then
    raise exception 'Only the ward that asked, or the pharmacy, withdraws a requisition.' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why it is withdrawn.' using errcode = '22023';
  end if;
  if v_req.status not in ('requested', 'approved')
     or exists (select 1 from public.stock_requisition_lines
                 where requisition_id = p_requisition_id and delivered_quantity > 0) then
    raise exception 'Something has been delivered; close it short instead.' using errcode = 'P0001';
  end if;
  update public.stock_requisitions
     set status = 'cancelled', closed_note = v_reason, cancelled_at = now(), cancelled_by_id = v_uid,
         cancelled_by = coalesce((select name from public.profiles where id = v_uid), 'Ward')
   where id = p_requisition_id;
end;
$$;

-- 4. Received on the ward
create or replace function public.confirm_requisition_receipt(p_requisition_id uuid, p_note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.stock_requisitions;
  v_uid uuid := auth.uid();
begin
  if not (public.has_permission('request_ward_stock') or public.has_permission('manage_stock')) then
    raise exception 'You do not have permission to receive ward stock.' using errcode = '42501';
  end if;
  select * into v_req from public.stock_requisitions where id = p_requisition_id for update;
  if not found then
    raise exception 'Requisition % was not found.', p_requisition_id using errcode = 'P0002';
  end if;
  if v_req.delivered_at is null then
    raise exception 'Nothing has been delivered yet.' using errcode = 'P0001';
  end if;
  if v_req.received_at is not null and v_req.received_at >= v_req.delivered_at then
    raise exception 'That delivery has been received already.' using errcode = 'P0001';
  end if;
  update public.stock_requisitions
     set received_at = now(), received_by_id = v_uid,
         received_by = coalesce((select name from public.profiles where id = v_uid), 'Ward'),
         receipt_note = nullif(btrim(coalesce(p_note, '')), '')
   where id = p_requisition_id;
end;
$$;

revoke execute on function public.close_stock_requisition(uuid, text) from public, anon;
revoke execute on function public.cancel_stock_requisition(uuid, text) from public, anon;
revoke execute on function public.confirm_requisition_receipt(uuid, text) from public, anon;
grant execute on function public.close_stock_requisition(uuid, text) to authenticated;
grant execute on function public.cancel_stock_requisition(uuid, text) to authenticated;
grant execute on function public.confirm_requisition_receipt(uuid, text) to authenticated;
