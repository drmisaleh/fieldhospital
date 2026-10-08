-- A dose comes off the shelf as it is charted, once, and goes back when the
-- charting is corrected.
--
-- The app took a dose off the ward's stock with a second call after the
-- dose was charted (administer_medication_stock), with the number of units
-- worked out on the device. The same charted dose could be sent again and
-- again, each time debiting the shelf under that dose's real witness; a
-- dose amended or entered in error never put its stock back; and a dose
-- given from the patient's own supply (dispensed to the ward for them) was
-- taken off the ward's shelf as well, while the patient's supply never went
-- down, so a return could claim everything ever issued.
--
--   1. _units_per_dose: how many dispensing units a dose takes, worked out
--      here as PrescriptionQuantity.unitsPerDose does in the app.
--   2. medication_administration_stock, before a dose row is written or
--      corrected: a dose given comes off the patient's own supply when it
--      holds enough, else off the ward's shelf, first to expire first; the
--      row says which and how much (stock_source, stock_units). A ward
--      that holds too little does not stop the dose - it was given - and
--      the pharmacy is told. A correction puts back what the dose took and
--      takes what the corrected dose takes.
--   3. administer_medication_stock goes: nothing takes a dose off the shelf
--      but its charting.

alter table public.medication_administration
  add column if not exists stock_source text check (stock_source in ('supply', 'ward')),
  add column if not exists stock_units numeric check (stock_units > 0);

comment on column public.medication_administration.stock_source is
  'Where the dose came off: the patient''s own supply on the ward, or the ward''s shelf. Null when it was not counted.';
comment on column public.medication_administration.stock_units is
  'How many dispensing units the dose took, put back if it is corrected.';

-- ---------------------------------------------------------------------------
-- 1. Units per dose
-- ---------------------------------------------------------------------------
-- [p_dose] [p_unit] in [p_product]'s dispensing units: a tablet count is its
-- own count; a tablet, capsule, suppository, vial, ampoule or bag divides by
-- its strength ("500 mg", "40 mg/mL (2 mL)", "500 mg/100 mL", "500 mg + 125
-- mg", "600 mg (1 MU)"). Null when it cannot be counted that way.
create or replace function public._units_per_dose(p_dose numeric, p_unit text, p_product public.drug_products)
returns numeric
language plpgsql
immutable
set search_path = public
as $$
declare
  v_s     text := btrim(coalesce(p_product.strength, ''));
  v_unit  text := lower(btrim(coalesce(p_product.dose_unit, '')));
  v_m     text[];
  v_per   numeric;
  v_per_u text;
  v_in    numeric;
begin
  if p_dose is null or p_dose <= 0 then
    return null;
  end if;
  if lower(btrim(coalesce(p_unit, ''))) = 'tablets' then
    return p_dose;
  end if;
  if p_product.id is null or p_product.form not in ('tablet', 'capsule', 'suppository', 'injection', 'infusion') then
    return null;
  end if;

  v_m := regexp_match(v_s, '^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg)\s*/\s*(\d+(?:\.\d+)?)\s*mL$', 'i');
  if v_m is not null then
    v_per := v_m[1]::numeric;
    v_per_u := lower(v_m[2]);
  else
    v_m := regexp_match(v_s, '^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg)\s*/\s*mL\s*\(\s*(\d+(?:\.\d+)?)\s*mL\s*\)$', 'i');
    if v_m is not null then
      v_per := v_m[1]::numeric * v_m[3]::numeric;
      v_per_u := lower(v_m[2]);
    else
      v_m := regexp_match(v_s, '^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg)\s*(?:\+|\(|$)', 'i');
      if v_m is not null then
        v_per := v_m[1]::numeric;
        v_per_u := lower(v_m[2]);
      end if;
    end if;
  end if;
  if v_per is null or v_per <= 0 or v_per_u <> v_unit then
    return null;
  end if;

  v_in := public._dose_amount_in(p_dose, p_unit, v_per_u);
  if v_in is null then
    return null;
  end if;
  return v_in / v_per;
end;
$$;

revoke execute on function public._units_per_dose(numeric, text, public.drug_products) from public, anon;

-- ---------------------------------------------------------------------------
-- 2. The dose and its stock, in one write
-- ---------------------------------------------------------------------------
-- Puts back what [p_dose] took: into the patient's supply, or onto the
-- batches it came off.
create or replace function public._put_dose_back(p_dose public.medication_administration)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.medication_orders;
  r       record;
begin
  if p_dose.stock_source = 'supply' then
    select * into v_order from public.medication_orders where id = p_dose.medication_order_id for update;
    if found and v_order.supply is not null then
      perform set_config('app.medication_supply', 'on', true);
      update public.medication_orders
         set supply = supply || jsonb_build_object(
               'quantityOnWard', coalesce((supply ->> 'quantityOnWard')::numeric, 0) + p_dose.stock_units),
             updated_at = now()
       where id = v_order.id;
      perform set_config('app.medication_supply', 'off', true);
    end if;
  elsif p_dose.stock_source = 'ward' then
    for r in
      select stock_item_id, -sum(quantity) as taken
        from public.stock_movements
       where reference_id = p_dose.id and kind = 'administer'
       group by stock_item_id
      having sum(quantity) < 0
    loop
      insert into public.stock_movements
        (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, reason)
      values
        (r.stock_item_id, 'administer', r.taken, p_dose.id,
         coalesce((select name from public.profiles where id = auth.uid()), 'Ward'), auth.uid(),
         'Dose corrected: back on the shelf');
    end loop;
  end if;
end;
$$;

revoke execute on function public._put_dose_back(public.medication_administration) from public, anon, authenticated;

create or replace function public.medication_administration_stock()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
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
     and quantity_on_hand > 0 and (expiry_date is null or expiry_date >= current_date)
     for update;
  select coalesce(sum(quantity_on_hand), 0) into v_held from public.stock_items
   where drug_product_id = v_product.id and lower(btrim(location)) = v_loc
     and quantity_on_hand > 0 and (expiry_date is null or expiry_date >= current_date);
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
      p_dedupe_suffix => v_product.id::text || ':' || v_loc || ':' || current_date::text,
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
       and quantity_on_hand > 0 and (expiry_date is null or expiry_date >= current_date)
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
$$;

revoke execute on function public.medication_administration_stock() from public, anon, authenticated;

drop trigger if exists medication_administration_stock on public.medication_administration;
create trigger medication_administration_stock
  before insert or update of status, dose_given, administered_dose_unit on public.medication_administration
  for each row execute function public.medication_administration_stock();

-- ---------------------------------------------------------------------------
-- 3. Nothing else takes a dose off the shelf
-- ---------------------------------------------------------------------------
drop function if exists public.administer_medication_stock(uuid, uuid, numeric, uuid, uuid, text, uuid);
