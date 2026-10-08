-- Stock is received in the unit the product is dispensed in.
--
-- receive_stock took any unit typed and only checked it against an existing
-- batch, so a product's batches could be counted in tablets and boxes at
-- once; the stock totals, the reorder check and the report added them up.
-- The app now receives in the dispensing unit, or as packs converted to it.

create or replace function public.receive_stock(p_drug_product_id uuid, p_batch_number text, p_expiry_date date, p_quantity numeric, p_unit text DEFAULT NULL::text, p_location text DEFAULT 'pharmacy'::text, p_reason text DEFAULT NULL::text, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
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
  if p_expiry_date < public.facility_today() then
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
  -- One product is counted in one unit: a delivery in another unit added
  -- bottles to tablets, and every total and reorder check was a mixed sum.
  if lower(btrim(v_unit)) <> lower(btrim(v_product.dispensing_unit)) then
    raise exception '% is counted in %; receive it in %, or as packs of its pack size.',
      v_product.generic_name || ' ' || v_product.strength, v_product.dispensing_unit, v_product.dispensing_unit
      using errcode = '22023';
  end if;
  v_unit := v_product.dispensing_unit;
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
