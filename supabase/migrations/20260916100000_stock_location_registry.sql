-- Migration: 20260916100000_stock_location_registry.sql
-- Description: stock_items.location must be a registered stock location.
--
-- stock_locations (20260915100000) is the registry of places stock can be,
-- but nothing tied stock_items to it: location was free text with only a
-- length check. The pharmacy's receive and transfer dialogs asked for that
-- text, so a pharmacist stocking a ward typed "Ward 3" and got a batch at
-- location 'Ward 3'. A ward's shelf is 'ward:<ward id>', so that batch was
-- on no ward's shelf and was not the pharmacy's either: no dose ever came
-- off it, no portal ever showed it, and it could not be dispensed. It was
-- simply lost.
--
--   - Existing locations are folded onto the registry's own spelling where
--     one matches case-insensitively ('Pharmacy' -> 'pharmacy'), so the
--     stock the pharmacy already holds is untouched.
--   - Whatever is left is a place the registry never knew about. It is
--     added as an inactive location, which keeps the stock visible and its
--     ledger intact while keeping it out of the dialogs' lists, so a
--     pharmacist can count it back in or transfer it somewhere real.
--   - stock_items.location then references stock_locations (code).
--   - receive_stock and transfer_stock resolve the location they are given
--     against the registry, case-insensitively, and refuse an unknown or
--     inactive one by name rather than leaving it to the constraint.

-- ---------------------------------------------------------------------------
-- 1. Fold existing locations onto the registry's spelling
-- ---------------------------------------------------------------------------
update public.stock_items i
   set location = l.code
  from public.stock_locations l
 where lower(trim(i.location)) = lower(trim(l.code))
   and i.location <> l.code;

-- ---------------------------------------------------------------------------
-- 2. Register what is left, inactive: stock in a place nobody declared
-- ---------------------------------------------------------------------------
insert into public.stock_locations (code, name, kind, is_active)
select distinct i.location, i.location, 'ward', false
  from public.stock_items i
 where not exists (select 1 from public.stock_locations l where l.code = i.location)
on conflict (code) do nothing;

-- ---------------------------------------------------------------------------
-- 3. The constraint
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'stock_items_location_fkey') then
    alter table public.stock_items
      add constraint stock_items_location_fkey
      foreign key (location) references public.stock_locations (code);
  end if;
end $$;

comment on column public.stock_items.location is
  'Where the batch is: a stock_locations code. The pharmacy is ''pharmacy'', a ward is ''ward:<ward id>''.';

-- ---------------------------------------------------------------------------
-- 4. Resolving a location by name
-- ---------------------------------------------------------------------------
-- The registered code for p_location, matched case-insensitively. Raises
-- when there is no such place, or it is no longer in use.
create or replace function public.stock_location_code(p_location text)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_given text := trim(coalesce(p_location, ''));
  v_loc   public.stock_locations;
begin
  if v_given = '' then
    raise exception 'Choose where the stock is.' using errcode = '22023';
  end if;
  select * into v_loc from public.stock_locations where lower(trim(code)) = lower(v_given);
  if not found then
    raise exception 'There is no stock location called %. Choose one from the list.', v_given
      using errcode = '22023';
  end if;
  if not v_loc.is_active then
    raise exception '% is no longer in use; choose another location.', v_loc.name using errcode = '22023';
  end if;
  return v_loc.code;
end;
$$;

grant execute on function public.stock_location_code(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Receiving and transferring go through it
-- ---------------------------------------------------------------------------
-- Otherwise unchanged from 20260912300000.
create or replace function public.receive_stock(
  p_drug_product_id uuid,
  p_batch_number    text,
  p_expiry_date     date,
  p_quantity        numeric,
  p_unit            text default null,
  p_location        text default 'pharmacy',
  p_reason          text default null,
  p_witness_id      uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_product  public.drug_products;
  v_item     public.stock_items;
  v_batch    text := trim(coalesce(p_batch_number, ''));
  v_location text;
  v_unit     text;
  v_witness  text;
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
  v_witness := public.pharmacy_check_witness(v_product.id, p_witness_id);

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
     case when v_witness is null then null else p_witness_id end, v_witness);
  return v_item.id;
end;
$$;

create or replace function public.transfer_stock(
  p_stock_item_id uuid,
  p_to_location   text,
  p_quantity      numeric,
  p_reason        text default null,
  p_witness_id    uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item    public.stock_items;
  v_target  public.stock_items;
  v_to      text;
  v_ref     uuid := gen_random_uuid();
  v_witness text;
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

  v_witness := public.pharmacy_check_witness(v_item.drug_product_id, p_witness_id);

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
     coalesce(v_reason, 'To ' || v_to), case when v_witness is null then null else p_witness_id end, v_witness),
    (v_target.id, 'transferIn', p_quantity, v_ref, coalesce(v_name, 'Pharmacy'), auth.uid(),
     coalesce(v_reason, 'From ' || v_item.location), case when v_witness is null then null else p_witness_id end, v_witness);
  return v_target.id;
end;
$$;

grant execute on function public.receive_stock(uuid, text, date, numeric, text, text, text, uuid) to authenticated;
grant execute on function public.transfer_stock(uuid, text, numeric, text, uuid) to authenticated;

-- To find stock that was left in a place nobody declared:
--   select i.*, l.name from public.stock_items i
--     join public.stock_locations l on l.code = i.location
--    where not l.is_active and i.quantity_on_hand > 0;
