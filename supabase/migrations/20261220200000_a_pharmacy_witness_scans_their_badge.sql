-- A pharmacy witness proves it with their badge and PIN, as a ward witness
-- does (20261217200000), on the pharmacist's device, without signing in.
--
-- Receiving, counting, writing off, moving, delivering to a ward and
-- dispensing a controlled drug took the witness as a member of staff
-- picked from a list (pharmacy_witness_candidates): one pharmacist alone
-- could record a colleague as having watched, and anyone at all - a lab
-- technician, a physiotherapist - counted as a witness.
--
--   1. witness_attestations gains a 'pharmacy' purpose, about a subject
--      rather than an order: the order dispensed, the product received,
--      the batch counted or moved, or the requisition delivered.
--   2. attest_witness takes that purpose from whoever may dispense or
--      manage stock; the witness must be pharmacy or clinical staff.
--   3. dispense_medication_order, receive_stock, adjust_stock,
--      transfer_stock and deliver_stock_requisition take the witness from
--      an attestation (p_witness_attestation_id) and nowhere else.
--   4. pharmacy_witness_candidates goes: there is no list to pick from.

-- ---------------------------------------------------------------------------
-- 1. Attestations about a pharmacy subject
-- ---------------------------------------------------------------------------
alter table public.witness_attestations alter column order_id drop not null;
alter table public.witness_attestations add column if not exists subject_id uuid;
alter table public.witness_attestations drop constraint if exists witness_attestations_purpose_check;
alter table public.witness_attestations add constraint witness_attestations_purpose_check
  check (purpose in ('medication', 'transfusion', 'pharmacy'));
alter table public.witness_attestations drop constraint if exists witness_attestations_subject_check;
alter table public.witness_attestations add constraint witness_attestations_subject_check
  check (case when purpose = 'pharmacy' then subject_id is not null and order_id is null
              else order_id is not null and subject_id is null end);

comment on column public.witness_attestations.subject_id is
  'For a pharmacy check: the order dispensed, the product received, the batch counted or moved, or the requisition delivered.';

-- ---------------------------------------------------------------------------
-- 2. The check, for a pharmacy step too
-- ---------------------------------------------------------------------------
create or replace function public.attest_witness(p_order_id uuid, p_purpose text, p_badge_token text, p_badge_no text, p_manual_code text, p_pin text, p_device_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_uid       uuid := auth.uid();
  v_token     text;
  v_no        text;
  v_code      text;
  v_digits    text;
  v_identity  jsonb;
  v_witness   uuid;
  v_perms     text[];
  v_order     public.medication_orders;
  v_id        uuid;
  v_expires   timestamptz;
  v_my_name   text;
  v_what      text;
begin
  if v_uid is null then
    raise exception 'Sign in to ask for a witness.' using errcode = '42501';
  end if;
  if p_purpose not in ('medication', 'transfusion', 'pharmacy') then
    raise exception 'A witness checks a medication, a transfusion or a pharmacy step.' using errcode = '22023';
  end if;
  if p_purpose = 'pharmacy' then
    -- p_order_id names the subject: an order, a product, a batch or a
    -- requisition.
    if not (public.has_permission('dispense_medication') or public.has_permission('manage_stock')) then
      raise exception 'A pharmacy witness is asked for by whoever dispenses or manages stock.' using errcode = '42501';
    end if;
    v_what := coalesce(
      (select o.medication_name from public.medication_orders o where o.id = p_order_id),
      (select p.generic_name || ' ' || p.strength from public.drug_products p where p.id = p_order_id),
      (select p.generic_name || ' ' || p.strength || ' batch ' || i.batch_number
         from public.stock_items i join public.drug_products p on p.id = i.drug_product_id
        where i.id = p_order_id),
      (select 'the requisition for ' || r.location from public.stock_requisitions r where r.id = p_order_id));
    if v_what is null then
      raise exception 'There is nothing by that id to witness.' using errcode = 'P0002';
    end if;
  else
    if not public.has_permission('administer_medication') then
      raise exception 'A witness is asked for by whoever is giving the medication.' using errcode = '42501';
    end if;
    select * into v_order from public.medication_orders where id = p_order_id;
    if not found then
      raise exception 'That order no longer exists.' using errcode = 'P0002';
    end if;
    v_what := v_order.medication_name;
  end if;

  -- What badge-auth hashes: the QR token, or the printed number and code.
  if nullif(btrim(coalesce(p_badge_token, '')), '') is not null then
    if p_badge_token !~ '^[A-Za-z0-9_-]{20,128}$' then
      return jsonb_build_object('status', 'badge_unknown');
    end if;
    v_token := encode(digest(p_badge_token, 'sha256'), 'hex');
  else
    v_digits := regexp_replace(upper(coalesce(p_badge_no, '')), '[^A-Z0-9]', '', 'g');
    if v_digits like 'B%' then
      v_digits := substr(v_digits, 2);
    end if;
    v_code := regexp_replace(upper(coalesce(p_manual_code, '')), '[^A-Z0-9]', '', 'g');
    if v_digits !~ '^[0-9]{1,8}$' or v_code = '' then
      return jsonb_build_object('status', 'badge_unknown');
    end if;
    v_no := 'B-' || lpad(v_digits, 4, '0');
    v_code := encode(digest(v_code, 'sha256'), 'hex');
  end if;

  -- Never raises for a wrong PIN, so the lockout counter it keeps stands;
  -- nothing below raises either.
  v_identity := public.badge_verify_pin(v_token, v_no, v_code, p_pin, p_device_id);
  if v_identity ->> 'status' <> 'ok' then
    return v_identity - 'email';
  end if;
  v_witness := (v_identity ->> 'userId')::uuid;

  if v_witness = v_uid then
    return jsonb_build_object('status', 'same_person');
  end if;
  select r.permissions into v_perms
    from public.profiles p join public.roles r on r.id = p.role
   where p.id = v_witness;
  -- A pharmacy step is watched by pharmacy or clinical staff; a dose by
  -- someone who may give it.
  if not (case when p_purpose = 'pharmacy'
               then coalesce(v_perms, '{}') && array['administer_medication', 'dispense_medication',
                                                     'manage_stock', 'verify_medication_order']
               else 'administer_medication' = any (coalesce(v_perms, '{}')) end) then
    return jsonb_build_object('status', 'not_permitted', 'name', v_identity ->> 'name');
  end if;

  insert into public.witness_attestations (witness_id, requested_by, order_id, subject_id, purpose, badge_no, device_id)
  values (v_witness, v_uid,
          case when p_purpose = 'pharmacy' then null else v_order.id end,
          case when p_purpose = 'pharmacy' then p_order_id end,
          p_purpose, v_identity ->> 'badgeNo', nullif(p_device_id, ''))
  returning id, expires_at into v_id, v_expires;

  select name into v_my_name from public.profiles where id = v_uid;
  perform public._credential_audit(
    v_witness, 'witness_attested',
    format('Witnessed %s of %s for %s on %s', p_purpose, v_what,
           coalesce(v_my_name, 'a colleague'), coalesce(nullif(p_device_id, ''), 'unknown device')),
    null, v_witness::text, v_identity ->> 'name');

  return jsonb_build_object(
    'status', 'ok',
    'attestationId', v_id,
    'witnessId', v_witness,
    'name', v_identity ->> 'name',
    'roleName', v_identity ->> 'roleName',
    'badgeNo', v_identity ->> 'badgeNo',
    'expiresAt', v_expires);
end;
$function$;

-- The subject of a pharmacy attestation stands where an order would.
create or replace function public._consume_witness_attestation(p_id uuid, p_order_id uuid, p_purpose text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_row public.witness_attestations;
begin
  if p_id is null then
    return null;
  end if;
  select * into v_row from public.witness_attestations where id = p_id for update;
  if not found
     or v_row.requested_by <> auth.uid()
     or coalesce(v_row.order_id, v_row.subject_id) <> p_order_id
     or v_row.purpose <> p_purpose then
    raise exception 'That witness check is not for this.' using errcode = '42501', hint = 'witness_invalid';
  end if;
  if v_row.consumed_at is not null then
    raise exception 'That witness check has been used. Ask them to scan their badge again.'
      using errcode = '42501', hint = 'witness_used';
  end if;
  if v_row.expires_at < now() then
    raise exception 'That witness check has expired. Ask them to scan their badge again.'
      using errcode = '42501', hint = 'witness_expired';
  end if;
  update public.witness_attestations set consumed_at = now() where id = p_id;
  return v_row.witness_id;
end;
$function$;

revoke execute on function public._consume_witness_attestation(uuid, uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. The stock functions take the witness from an attestation
-- ---------------------------------------------------------------------------
create or replace function public.pharmacy_check_witness(p_drug_product_id uuid, p_witness_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_controlled boolean;
  v_name       text;
begin
  select is_controlled into v_controlled from public.drug_products where id = p_drug_product_id;
  if p_witness_id is not null then
    select name into v_name from public.profiles where id = p_witness_id and is_active;
  end if;
  if not coalesce(v_controlled, false) then
    return v_name;
  end if;
  if p_witness_id is null then
    raise exception 'A controlled drug needs a witness: ask them to scan their badge.'
      using errcode = '22023', hint = 'witness_required';
  end if;
  if p_witness_id = auth.uid() then
    raise exception 'The witness must be someone else.' using errcode = '22023';
  end if;
  if v_name is null then
    raise exception 'The witness must be an active member of staff.' using errcode = '22023';
  end if;
  return v_name;
end;
$function$;

drop function if exists public.dispense_medication_order(uuid,text,numeric,text,integer,text,date,text,text,boolean,uuid,uuid);
create function public.dispense_medication_order(p_order_id uuid, p_kind text, p_quantity numeric, p_unit text, p_days_supply integer DEFAULT NULL::integer, p_batch_number text DEFAULT NULL::text, p_expiry_date date DEFAULT NULL::date, p_received_by text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_settle boolean DEFAULT false, p_stock_item_id uuid DEFAULT NULL::uuid, p_witness_attestation_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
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

  return v_id;
end;
$function$;

revoke execute on function public.dispense_medication_order(uuid,text,numeric,text,integer,text,date,text,text,boolean,uuid,uuid) from public, anon;
grant execute on function public.dispense_medication_order(uuid,text,numeric,text,integer,text,date,text,text,boolean,uuid,uuid) to authenticated;

drop function if exists public.receive_stock(uuid,text,date,numeric,text,text,text,uuid);
create function public.receive_stock(p_drug_product_id uuid, p_batch_number text, p_expiry_date date, p_quantity numeric, p_unit text DEFAULT NULL::text, p_location text DEFAULT 'pharmacy'::text, p_reason text DEFAULT NULL::text, p_witness_attestation_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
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
  return v_item.id;
end;
$function$;

revoke execute on function public.receive_stock(uuid,text,date,numeric,text,text,text,uuid) from public, anon;
grant execute on function public.receive_stock(uuid,text,date,numeric,text,text,text,uuid) to authenticated;

drop function if exists public.adjust_stock(uuid,text,numeric,text,uuid);
create function public.adjust_stock(p_stock_item_id uuid, p_kind text, p_quantity numeric, p_reason text, p_witness_attestation_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_item    public.stock_items;
  v_delta   numeric;
  v_witness text;
  v_witness_id uuid;
  v_name    text;
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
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

revoke execute on function public.adjust_stock(uuid,text,numeric,text,uuid) from public, anon;
grant execute on function public.adjust_stock(uuid,text,numeric,text,uuid) to authenticated;

drop function if exists public.transfer_stock(uuid,text,numeric,text,uuid);
create function public.transfer_stock(p_stock_item_id uuid, p_to_location text, p_quantity numeric, p_reason text DEFAULT NULL::text, p_witness_attestation_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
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
  return v_target.id;
end;
$function$;

revoke execute on function public.transfer_stock(uuid,text,numeric,text,uuid) from public, anon;
grant execute on function public.transfer_stock(uuid,text,numeric,text,uuid) to authenticated;

drop function if exists public.deliver_stock_requisition(uuid,jsonb,uuid,text,uuid);
create function public.deliver_stock_requisition(p_requisition_id uuid, p_deliveries jsonb, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_delivered_by text DEFAULT NULL::text, p_delivered_by_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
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
  v_name := coalesce(nullif(trim(coalesce(p_delivered_by, '')), ''), v_name, 'Pharmacy');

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
        (v_item.id, 'transferOut', -v_take, p_requisition_id, v_name, coalesce(p_delivered_by_id, v_uid),
         'Requisition: to ' || v_req.location, case when v_witness is null then null else v_witness_id end, v_witness),
        (v_target.id, 'transferIn', v_take, p_requisition_id, v_name, coalesce(p_delivered_by_id, v_uid),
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

revoke execute on function public.deliver_stock_requisition(uuid,jsonb,uuid,text,uuid) from public, anon;
grant execute on function public.deliver_stock_requisition(uuid,jsonb,uuid,text,uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. No list to pick a witness from
-- ---------------------------------------------------------------------------
drop function if exists public.pharmacy_witness_candidates();
