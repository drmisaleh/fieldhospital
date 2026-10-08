-- An order is checked before the pharmacy supplies it, and a check stands
-- only for what was checked. (The soft gate: a dose can still be given on
-- the ward before the check, with its badge; the supply waits for it.)
--
--   1. dispense_medication_order refuses an issue, a refill or a take-home
--      supply of an order still to be verified, or queried. A return is
--      always taken back. STAT, emergency, single-dose and blood orders
--      need no check, as before.
--   2. An order changed in place - its drug, dose, unit, route, schedule,
--      course, form or instructions - goes back to be checked: the check
--      was made on what it said before (medication_orders_guard_verification).
--   3. Nobody checks their own prescription: verify_medication_order
--      refuses the prescriber, and an order written by someone who may
--      verify is no longer exempt from the check, so an admin or a
--      pharmacist who prescribes has it checked by someone else.

-- 2. A changed order is checked again
create or replace function public.medication_orders_guard_verification()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(current_setting('app.medication_verification', true), '') <> 'on' then
    new.verification_status := old.verification_status;
    new.verified_by         := old.verified_by;
    new.verified_by_id      := old.verified_by_id;
    new.verified_at         := old.verified_at;
    new.verification_note   := old.verification_note;
    new.prescribed_by_id    := old.prescribed_by_id;
    -- A check stands for what was checked: an order changed in place is
    -- checked again.
    if old.verification_status in ('verified', 'queried')
       and (new.medication_name, new.generic_name, new.dose, new.unit, new.route, new.schedule, new.course,
            new.drug_product_id, new.formulation, new.instructions, new.diluent_volume_ml, new.therapy_category)
           is distinct from
           (old.medication_name, old.generic_name, old.dose, old.unit, old.route, old.schedule, old.course,
            old.drug_product_id, old.formulation, old.instructions, old.diluent_volume_ml, old.therapy_category) then
      new.verification_status := 'pending';
      new.verified_by         := null;
      new.verified_by_id      := null;
      new.verified_at         := null;
      new.verification_note   := null;
    end if;
  end if;
  if coalesce(current_setting('app.medication_supply', true), '') <> 'on' then
    new.supply := old.supply;
  end if;
  return new;
end;
$function$;

-- 3a. A prescriber who may verify is checked like anyone else
create or replace function public.medication_orders_before_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_parent_supply jsonb;
begin
  new.prescribed_by_id  := coalesce(auth.uid(), new.prescribed_by_id);
  new.verified_by       := null;
  new.verified_by_id    := null;
  new.verified_at       := null;
  new.verification_note := null;
  new.verification_status := case
    when coalesce(new.therapy_category, 'medication') = 'bloodProduct' then 'notRequired'
    when new.priority::text in ('stat', 'emergency')
      or new.schedule ->> 'kind' = 'oneTime' then 'notRequired'
    else 'pending'
  end;

  new.supply := null;
  if new.parent_order_id is not null then
    select supply into v_parent_supply
      from public.medication_orders
     where id = new.parent_order_id;
    if coalesce((v_parent_supply ->> 'quantityOnWard')::numeric, 0) > 0 then
      new.supply := v_parent_supply;
      perform set_config('app.medication_supply', 'on', true);
      update public.medication_orders
         set supply = v_parent_supply
                      || jsonb_build_object('quantityOnWard', 0, 'suppliedUntil', null)
       where id = new.parent_order_id;
      perform set_config('app.medication_supply', 'off', true);
    end if;
  end if;
  return new;
end;
$function$;

-- 3b. Nobody checks their own prescription
create or replace function public.verify_medication_order(p_order_id uuid, p_status text, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order   public.medication_orders;
  v_uid     uuid := auth.uid();
  v_name    text;
  v_note    text := nullif(trim(coalesce(p_note, '')), '');
  v_patient text;
begin
  if not public.has_permission('verify_medication_order') then
    raise exception 'You do not have permission to verify medication orders.'
      using errcode = '42501';
  end if;
  if p_status not in ('verified', 'queried') then
    raise exception 'A check is either verified or queried, not %.', p_status
      using errcode = '22023';
  end if;
  if p_status = 'queried' and v_note is null then
    raise exception 'A query needs a question for the prescriber.'
      using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found then
    raise exception 'Medication order % was not found.', p_order_id using errcode = 'P0002';
  end if;
  if v_order.status not in ('active', 'onHold') then
    raise exception 'Only an active or held order can be checked; this one is %.', v_order.status
      using errcode = 'P0001';
  end if;

  if v_order.prescribed_by_id = v_uid then
    raise exception 'You prescribed this order; another pharmacist checks it.'
      using errcode = '42501', hint = 'own_prescription';
  end if;

  select name into v_name from public.profiles where id = v_uid;

  perform set_config('app.medication_verification', 'on', true);
  update public.medication_orders
     set verification_status = p_status,
         verified_by         = coalesce(v_name, 'Pharmacist'),
         verified_by_id      = v_uid,
         verified_at         = now(),
         verification_note   = v_note,
         updated_at          = now()
   where id = p_order_id;
  perform set_config('app.medication_verification', 'off', true);

  insert into public.medication_order_actions
    (id, medication_order_id, medication_name, action_type, performed_by_id, performed_at, notes, plan_id)
  values
    (gen_random_uuid(), p_order_id, v_order.medication_name,
     (case p_status when 'verified' then 'verify' else 'query' end)::public.medication_order_action_type,
     v_uid::text, now(), v_note, v_order.plan_id);

  if p_status = 'queried' and v_order.prescribed_by_id is not null then
    select name into v_patient from public.patients where id = v_order.patient_id;
    perform public.notify_users(
      p_recipients    => array[v_order.prescribed_by_id],
      p_category      => 'pharmacy_query',
      p_severity      => 'warning',
      p_title         => 'Pharmacy query: ' || v_order.medication_name,
      p_body          => coalesce(v_name, 'The pharmacist') || ' asks about '
                         || coalesce(v_patient, 'a patient') || '''s order: ' || v_note,
      -- Each query is its own notification; a second question is news.
      p_dedupe_suffix => p_order_id::text || ':' || floor(extract(epoch from clock_timestamp()))::text,
      p_patient_id    => v_order.patient_id,
      p_encounter_id  => v_order.encounter_id,
      p_source_table  => 'medication_orders',
      p_source_id     => p_order_id,
      p_action_route  => '/encounters/' || v_order.encounter_id::text || '/medications'
    );
  end if;
end;
$function$;

-- 1. A supply waits for the check
create or replace function public.dispense_medication_order(p_order_id uuid, p_kind text, p_quantity numeric, p_unit text, p_days_supply integer DEFAULT NULL::integer, p_batch_number text DEFAULT NULL::text, p_expiry_date date DEFAULT NULL::date, p_received_by text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_settle boolean DEFAULT false, p_stock_item_id uuid DEFAULT NULL::uuid, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid)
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
  -- The soft gate: a supply waits for the pharmacist's check.
  if p_kind <> 'return' and v_order.verification_status in ('pending', 'queried') then
    raise exception '%', case v_order.verification_status
        when 'queried' then 'This order is queried; it is supplied once the query is answered and it is verified.'
        else 'Verify this order before supplying it.' end
      using errcode = 'P0001', hint = 'not_verified';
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
