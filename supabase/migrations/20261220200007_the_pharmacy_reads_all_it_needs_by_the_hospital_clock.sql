-- The pharmacy reads what it needs, all of it, by the hospital's clock.
--
--   1. hospital_settings.time_zone and facility_today(): the hospital's
--      date. Expiry was judged by the server's UTC date and by the app's
--      local one, so for some hours after local midnight a batch the app
--      showed as expired was still delivered. set_facility_time_zone sets
--      it, for whoever configures the facility.
--   2. Every pharmacy function judges expiry by facility_today().
--   3. pharmacy_live_orders, pharmacy_recent_requisitions and
--      pharmacy_recent_requisition_lines: what the portal shows, filtered
--      here. The app streamed whole tables and filtered them itself, and a
--      read returns at most 1000 rows (max_rows): past that, live orders
--      silently dropped out of the queue. The app now reads these in pages
--      and reads again when the tables change.

alter table public.hospital_settings add column if not exists time_zone text not null default 'UTC';

create or replace function public.facility_today()
returns date
language sql
stable
set search_path = public
as $$
  select (now() at time zone coalesce((select time_zone from public.hospital_settings limit 1), 'UTC'))::date;
$$;

comment on function public.facility_today() is
  'Today by the hospital''s clock (hospital_settings.time_zone), for expiry and day boundaries.';

grant execute on function public.facility_today() to authenticated;
revoke execute on function public.facility_today() from anon;

create or replace function public.set_facility_time_zone(p_time_zone text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.has_permission('configure_facility') then
    raise exception 'Changing the hospital''s time zone is for whoever configures the facility.' using errcode = '42501';
  end if;
  if not exists (select 1 from pg_timezone_names where name = p_time_zone) then
    raise exception 'There is no time zone called %.', p_time_zone using errcode = '22023';
  end if;
  update public.hospital_settings set time_zone = p_time_zone, updated_at = now(), updated_by = auth.uid();
end;
$$;

revoke execute on function public.set_facility_time_zone(text) from public, anon;
grant execute on function public.set_facility_time_zone(text) to authenticated;

-- 2. Expiry by the hospital's date

-- dispense_medication_order: 3 date check(s)
create or replace function public.dispense_medication_order(p_order_id uuid, p_kind text, p_quantity numeric, p_unit text, p_days_supply integer DEFAULT NULL::integer, p_batch_number text DEFAULT NULL::text, p_expiry_date date DEFAULT NULL::date, p_received_by text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_settle boolean DEFAULT false, p_stock_item_id uuid DEFAULT NULL::uuid, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid, p_reusable boolean DEFAULT true, p_unfit_reason text DEFAULT NULL::text)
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
      if v_item.expiry_date < public.facility_today() then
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
                  and quantity_on_hand > 0 and expiry_date >= public.facility_today()) then
      raise exception 'The pharmacy holds this product: choose the batch it comes from.' using errcode = 'P0001';
    end if;
  end if;
  -- And what came from a batch goes back into one, unless it cannot be used.
  if p_kind = 'return' and coalesce(p_reusable, true) and v_item.id is null and v_from_stock and p_quantity > 0 then
    raise exception 'Say which batch it goes back into, or that it cannot be used again.' using errcode = 'P0001';
  end if;
  if p_kind <> 'return' and v_expiry is not null and v_expiry < public.facility_today() then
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

-- sweep_pharmacy_stock: 6 date check(s)
create or replace function public.sweep_pharmacy_stock()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_recipients uuid[] := public.users_with_permission('manage_stock');
  v_week       text := to_char(now(), 'IYYY-IW');
  v_count      integer := 0;
  r            record;
begin
  if cardinality(v_recipients) = 0 then
    return 0;
  end if;

  for r in
    select p.id,
           p.generic_name || ' ' || p.strength as label,
           p.reorder_level,
           p.dispensing_unit,
           coalesce(sum(i.quantity_on_hand)
                      filter (where i.expiry_date >= public.facility_today()
                                and lower(trim(i.location)) = 'pharmacy'), 0) as on_hand
      from public.drug_products p
      left join public.stock_items i on i.drug_product_id = p.id
     where p.is_active
       and p.reorder_level is not null
     group by p.id
    having coalesce(sum(i.quantity_on_hand)
                      filter (where i.expiry_date >= public.facility_today()
                                and lower(trim(i.location)) = 'pharmacy'), 0) <= p.reorder_level
  loop
    v_count := v_count + public.notify_users(
      p_recipients    => v_recipients,
      p_category      => 'pharmacy_low_stock',
      p_severity      => 'warning',
      p_title         => 'Low stock: ' || r.label,
      p_body          => 'The pharmacy holds ' || trim_scale(r.on_hand) || ' ' || r.dispensing_unit
                         || ' in date; the reorder level is ' || trim_scale(r.reorder_level) || '.',
      p_dedupe_suffix => r.id::text || ':' || v_week,
      p_action_route  => '/pharmacy-portal'
    );
  end loop;

  for r in
    select i.id, p.generic_name || ' ' || p.strength as label, i.batch_number, i.expiry_date,
           i.quantity_on_hand, i.unit, i.location
      from public.stock_items i
      join public.drug_products p on p.id = i.drug_product_id
     where i.quantity_on_hand > 0
       and i.expiry_date <= public.facility_today() + 90
  loop
    v_count := v_count + public.notify_users(
      p_recipients    => v_recipients,
      p_category      => 'pharmacy_expiry',
      p_severity      => case when r.expiry_date < public.facility_today() then 'warning' else 'info' end,
      p_title         => case when r.expiry_date < public.facility_today() then 'Expired stock: ' else 'Expiring stock: ' end
                         || r.label,
      p_body          => 'Batch ' || r.batch_number || ' (' || trim_scale(r.quantity_on_hand) || ' ' || r.unit
                         || ', ' || r.location || ') '
                         || case when r.expiry_date < public.facility_today() then 'expired on ' else 'expires on ' end
                         || to_char(r.expiry_date, 'DD Mon YYYY') || '.',
      p_dedupe_suffix => r.id::text || ':' || v_week,
      p_action_route  => '/pharmacy-portal'
    );
  end loop;

  return v_count;
end;
$function$;

-- receive_stock: 1 date check(s)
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

-- medication_administration_stock: 4 date check(s)
create or replace function public.medication_administration_stock()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order    public.medication_orders;
  v_product  public.drug_products;
  v_dose     numeric;
  v_units    numeric;
  v_on_ward  numeric;
  v_ward     text;
  v_loc      text;
  v_held     numeric;
  v_left     numeric;
  v_take     numeric;
  v_item     public.stock_items;
  v_by       uuid := coalesce(auth.uid(), public.try_uuid(new.administered_by_id));
  v_name     text;
  v_witness  uuid := public.try_uuid(new.witness_id);
  v_wname    text;
begin
  if tg_op = 'UPDATE' then
    if new.status is not distinct from old.status
       and new.dose_given is not distinct from old.dose_given
       and new.administered_dose_unit is not distinct from old.administered_dose_unit then
      return new;
    end if;
    if old.stock_units is not null then
      perform public._put_dose_back(old);
      new.stock_source := null;
      new.stock_units := null;
    elsif old.status in ('given', 'delayed') then
      -- Charted before the dose took its own stock: what it took then is
      -- not known, so nothing is put back or taken again.
      return new;
    end if;
  end if;

  if new.status not in ('given', 'delayed') or new.event_type is not null then
    return new;
  end if;

  select * into v_order from public.medication_orders where id = new.medication_order_id;
  if not found or v_order.drug_product_id is null then
    return new;
  end if;
  select * into v_product from public.drug_products where id = v_order.drug_product_id;
  v_dose := nullif(substring(coalesce(new.dose_given, '') from '\d+(?:\.\d+)?'), '')::numeric;
  v_units := public._units_per_dose(v_dose, coalesce(nullif(btrim(new.administered_dose_unit), ''), v_order.unit), v_product);
  if v_units is null or v_units <= 0 then
    return new;
  end if;
  -- Whole units, but not past a whole number that the arithmetic missed.
  v_units := ceil(v_units - 0.000000001);

  -- The patient's own supply first, when it is counted in the same units.
  select * into v_order from public.medication_orders where id = v_order.id for update;
  v_on_ward := coalesce((v_order.supply ->> 'quantityOnWard')::numeric, 0);
  if v_on_ward >= v_units
     and lower(btrim(coalesce(v_order.supply ->> 'unit', ''))) = lower(btrim(v_product.dispensing_unit)) then
    perform set_config('app.medication_supply', 'on', true);
    update public.medication_orders
       set supply = supply || jsonb_build_object('quantityOnWard', v_on_ward - v_units),
           updated_at = now()
     where id = v_order.id;
    perform set_config('app.medication_supply', 'off', true);
    new.stock_source := 'supply';
    new.stock_units := v_units;
    return new;
  end if;

  -- Else the ward's shelf.
  select coalesce(ward_id::text, ward_number) into v_ward from public.encounters where id = new.encounter_id;
  if v_ward is null or btrim(v_ward) = '' then
    return new;
  end if;
  v_loc := 'ward:' || lower(btrim(v_ward));
  perform 1 from public.stock_items
   where drug_product_id = v_product.id and lower(btrim(location)) = v_loc
     and quantity_on_hand > 0 and (expiry_date is null or expiry_date >= public.facility_today())
     for update;
  select coalesce(sum(quantity_on_hand), 0) into v_held from public.stock_items
   where drug_product_id = v_product.id and lower(btrim(location)) = v_loc
     and quantity_on_hand > 0 and (expiry_date is null or expiry_date >= public.facility_today());
  if v_held < v_units then
    -- The dose was given; the shelf is wrong, or the stock came from
    -- somewhere else. The pharmacy is told rather than the dose refused.
    perform public.notify_users(
      p_recipients    => public.users_with_permission('manage_stock'),
      p_category      => 'pharmacy_ward_shortfall',
      p_severity      => 'warning',
      p_title         => 'Ward short: ' || v_product.generic_name || ' ' || v_product.strength,
      p_body          => 'A dose of ' || trim_scale(v_units) || ' ' || v_product.dispensing_unit
                         || ' was charted, and the ward holds ' || trim_scale(v_held) || ' in date.',
      p_dedupe_suffix => v_product.id::text || ':' || v_loc || ':' || public.facility_today()::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'medication_administration',
      p_source_id     => new.id,
      p_action_route  => '/pharmacy-portal/stock'
    );
    return new;
  end if;

  select name into v_name from public.profiles where id = v_by;
  if v_witness is not null then
    select name into v_wname from public.profiles where id = v_witness;
  end if;
  v_left := v_units;
  while v_left > 0 loop
    select * into v_item from public.stock_items
     where drug_product_id = v_product.id and lower(btrim(location)) = v_loc
       and quantity_on_hand > 0 and (expiry_date is null or expiry_date >= public.facility_today())
     order by expiry_date nulls last, batch_number
     limit 1;
    v_take := least(v_left, v_item.quantity_on_hand);
    insert into public.stock_movements
      (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, reason, witness_id, witness_name)
    values
      (v_item.id, 'administer', -v_take, new.id, coalesce(v_name, 'Ward'), v_by, 'Given to a patient',
       case when v_wname is null then null else v_witness end, v_wname);
    v_left := v_left - v_take;
  end loop;
  new.stock_source := 'ward';
  new.stock_units := v_units;
  return new;
end;
$function$;

-- deliver_stock_requisition: 2 date check(s)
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
        if v_item.expiry_date < public.facility_today() then
          raise exception 'Batch % expired on %.', v_item.batch_number, v_item.expiry_date using errcode = 'P0001';
        end if;
      else
        select * into v_item from public.stock_items
         where drug_product_id = v_line.drug_product_id
           and lower(trim(location)) = 'pharmacy'
           and quantity_on_hand > 0
           and (expiry_date is null or expiry_date >= public.facility_today())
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

-- transfer_stock: 1 date check(s)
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
  if v_item.expiry_date < public.facility_today() then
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

-- 3. What the portal shows, filtered here
create index if not exists medication_orders_live_idx
  on public.medication_orders (id) where status in ('active', 'onHold');

create or replace function public.pharmacy_live_orders()
returns setof public.medication_orders
language sql
stable
security invoker
set search_path = public
as $$
  select * from public.medication_orders
   where status in ('active', 'onHold')
      or coalesce((supply ->> 'quantityOnWard')::numeric, 0) > 0
   order by id;
$$;

comment on function public.pharmacy_live_orders() is
  'Live orders, and stopped ones still holding stock on the ward: the pharmacy queue. Read in pages; RLS applies.';

create or replace function public.pharmacy_recent_requisitions()
returns setof public.stock_requisitions
language sql
stable
security invoker
set search_path = public
as $$
  select * from public.stock_requisitions
   where status in ('requested', 'approved')
      or requested_at > now() - interval '90 days'
      or (delivered_at is not null and (received_at is null or received_at < delivered_at))
   order by id;
$$;

create or replace function public.pharmacy_recent_requisition_lines()
returns setof public.stock_requisition_lines
language sql
stable
security invoker
set search_path = public
as $$
  select l.* from public.stock_requisition_lines l
   where l.requisition_id in (select r.id from public.pharmacy_recent_requisitions() r)
   order by l.id;
$$;

revoke execute on function public.pharmacy_live_orders() from public, anon;
revoke execute on function public.pharmacy_recent_requisitions() from public, anon;
revoke execute on function public.pharmacy_recent_requisition_lines() from public, anon;
grant execute on function public.pharmacy_live_orders() to authenticated;
grant execute on function public.pharmacy_recent_requisitions() to authenticated;
grant execute on function public.pharmacy_recent_requisition_lines() to authenticated;
