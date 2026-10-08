-- Dispensing and returns keep to the stock ledger.
--
--   1. A free-text order (no formulary product) took any drug's batch, and
--      the witness check then ran on that drug. It is now supplied without
--      a batch.
--   2. A ward's shelf could be "dispensed" as if it were the pharmacy's: a
--      batch is issued from, and returned to, the pharmacy only.
--   3. A typed batch number moved no stock: a controlled drug, or a product
--      the pharmacy holds in date, is issued from a batch.
--   4. A return went into any batch - another one, an expired one - and
--      straight back into usable stock, or with no batch at all simply
--      vanished. It now goes back into a batch this order was supplied
--      from and still in date, or is recorded as not fit to use again
--      (p_reusable false, p_unfit_reason), which puts nothing on the shelf.
--   5. A refill in another unit added tablets to bottles: one supply is
--      counted in one unit.

drop function if exists public.dispense_medication_order(uuid, text, numeric, text, integer, text, date, text, text, boolean, uuid, uuid, uuid);
create function public.dispense_medication_order(p_order_id uuid, p_kind text, p_quantity numeric, p_unit text, p_days_supply integer DEFAULT NULL::integer, p_batch_number text DEFAULT NULL::text, p_expiry_date date DEFAULT NULL::date, p_received_by text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_settle boolean DEFAULT false, p_stock_item_id uuid DEFAULT NULL::uuid, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid, p_reusable boolean DEFAULT true, p_unfit_reason text DEFAULT NULL::text)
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
  v_unfit    text := nullif(trim(coalesce(p_unfit_reason, '')), '');
  v_lineage  uuid[];
  v_from_stock boolean;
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

  v_lineage := array(select public.medication_order_lineage(p_order_id));
  -- Whether this order (or the one it replaced) was supplied from a batch.
  v_from_stock := exists (select 1 from public.dispense_events e
                           where e.medication_order_id = any (v_lineage)
                             and e.kind <> 'return' and e.stock_item_id is not null);

  if p_kind = 'return' and not coalesce(p_reusable, true) then
    -- Not fit to use again: it never goes back on the shelf, and why is said.
    if v_unfit is null then
      raise exception 'Say why it cannot be used again.' using errcode = '22023';
    end if;
    if p_stock_item_id is not null then
      raise exception 'A return that cannot be used again goes into no batch.' using errcode = '22023';
    end if;
  end if;

  if p_stock_item_id is not null then
    select * into v_item from public.stock_items where id = p_stock_item_id for update;
    if not found then
      raise exception 'Stock batch % was not found.', p_stock_item_id using errcode = 'P0002';
    end if;
    -- A free-text order names no product: any drug's batch would have done.
    if v_order.drug_product_id is null then
      raise exception 'This order names no formulary product; it is supplied without a pharmacy batch.'
        using errcode = 'P0001';
    end if;
    if v_item.drug_product_id <> v_order.drug_product_id then
      raise exception 'That batch is a different product from the one prescribed.' using errcode = 'P0001';
    end if;
    -- A ward's shelf is not the pharmacy's to issue from or return to.
    if lower(btrim(v_item.location)) <> 'pharmacy' then
      raise exception 'Batch % is on %, not in the pharmacy.', v_item.batch_number, v_item.location
        using errcode = 'P0001';
    end if;
    if p_kind = 'return' then
      if not exists (select 1 from public.dispense_events e
                      where e.medication_order_id = any (v_lineage)
                        and e.kind <> 'return' and e.stock_item_id = v_item.id) then
        raise exception 'A return goes back into a batch this order was supplied from.' using errcode = 'P0001';
      end if;
      if v_item.expiry_date < current_date then
        raise exception 'Batch % expired on %; return it as not fit to use again.', v_item.batch_number, v_item.expiry_date
          using errcode = 'P0001';
      end if;
    end if;
    v_unit   := v_item.unit;
    v_batch  := v_item.batch_number;
    v_expiry := v_item.expiry_date;
  end if;

  if v_unit = '' then
    raise exception 'Enter the unit dispensed.' using errcode = '22023';
  end if;

  -- Stock that moves keeps to the ledger: a controlled drug, or a product
  -- the pharmacy holds, is issued from a batch, not a batch number typed in.
  if p_kind <> 'return' and v_item.id is null and v_order.drug_product_id is not null then
    if exists (select 1 from public.drug_products where id = v_order.drug_product_id and is_controlled) then
      raise exception 'A controlled drug is supplied from a pharmacy batch.' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.stock_items
                where drug_product_id = v_order.drug_product_id and lower(btrim(location)) = 'pharmacy'
                  and quantity_on_hand > 0 and expiry_date >= current_date) then
      raise exception 'The pharmacy holds this product: choose the batch it comes from.' using errcode = 'P0001';
    end if;
  end if;
  -- And what came from a batch goes back into one, unless it cannot be used.
  if p_kind = 'return' and coalesce(p_reusable, true) and v_item.id is null and v_from_stock and p_quantity > 0 then
    raise exception 'Say which batch it goes back into, or that it cannot be used again.' using errcode = 'P0001';
  end if;
  if p_kind <> 'return' and v_expiry is not null and v_expiry < current_date then
    raise exception 'That batch expired on %.', v_expiry using errcode = '22023';
  end if;

  v_on_ward := coalesce((v_order.supply ->> 'quantityOnWard')::numeric, 0);
  if p_kind <> 'return' and v_order.status not in ('active', 'onHold') then
    raise exception 'Only an active or held order can be dispensed; this one is %.', v_order.status
      using errcode = 'P0001';
  end if;
  -- The soft gate: a supply waits for the pharmacist's check.
  if p_kind <> 'return' and v_order.verification_status in ('pending', 'queried') then
    raise exception '%', case v_order.verification_status
        when 'queried' then 'This order is queried; it is supplied once the query is answered and it is verified.'
        else 'Verify this order before supplying it.' end
      using errcode = 'P0001', hint = 'not_verified';
  end if;
  -- One supply is counted in one unit: tablets are not added to bottles.
  if p_kind in ('initial', 'refill') and v_on_ward > 0
     and lower(btrim(coalesce(v_order.supply ->> 'unit', v_unit))) <> lower(v_unit) then
    raise exception 'The ward holds % % of this order; refill it in %.', trim_scale(v_on_ward),
      v_order.supply ->> 'unit', v_order.supply ->> 'unit' using errcode = 'P0001';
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
    nullif(trim(coalesce(p_received_by, '')), ''),
    nullif(concat_ws('. ', case when v_unfit is not null then 'Not fit to use again: ' || v_unfit end,
                     nullif(trim(coalesce(p_notes, '')), '')), ''),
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
    || case when v_unfit is not null then '; not fit to use again: ' || v_unfit else '' end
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

revoke execute on function public.dispense_medication_order(uuid, text, numeric, text, integer, text, date, text, text, boolean, uuid, uuid, uuid, boolean, text) from public, anon;
grant execute on function public.dispense_medication_order(uuid, text, numeric, text, integer, text, date, text, text, boolean, uuid, uuid, uuid, boolean, text) to authenticated;
