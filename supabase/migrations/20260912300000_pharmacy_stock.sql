-- Migration: 20260912300000_pharmacy_stock.sql
-- Description: Pharmacy stock by batch, its movement ledger, the controlled
-- drug register, dispensing from stock, and low-stock and expiry warnings
-- (docs/pharmacy-portal-design.md §3.4, phase 4).
--
--   - manage_stock: receipts, counts, write-offs, transfers and reorder
--     levels. Granted to pharmacist and admin.
--   - stock_items: one row per product, location and batch, with its expiry
--     and quantity on hand. The pharmacy's own stock is location 'pharmacy';
--     any other location (a ward's stock, theatre) is free text.
--   - stock_movements: every change to a batch, signed, with the balance it
--     left. A before-insert trigger applies the movement to the batch and
--     refuses one that would take it below zero; that is the whole integrity
--     story. Nothing updates or deletes a movement, so the balances read in
--     order are the controlled drug register.
--   - A controlled drug's every movement (receipt, count, write-off,
--     transfer, dispense, return) needs a witness: another active member of
--     staff (pharmacy_check_witness).
--   - drug_products.reorder_level: the pharmacy quantity (not expired) at or
--     below which the product is low. Set with set_reorder_level, so a
--     formulary edit cannot overwrite it.
--   - dispense_medication_order takes an optional stock batch: an issue
--     comes off it, a return goes back into it, and its batch, expiry and
--     unit are the event's. The batch must be the product prescribed and in
--     date. A controlled drug is witnessed whether or not it comes from
--     stock.
--   - sweep_pharmacy_stock, daily at 06:00 when pg_cron is available, tells
--     manage_stock holders about products at or below their reorder level
--     and batches with stock that expire within 90 days (or have), once a
--     week each.

-- ---------------------------------------------------------------------------
-- 1. Permission
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['manage_stock']) as code
),
updated_at = now()
where id in ('pharmacist', 'admin');

-- ---------------------------------------------------------------------------
-- 2. Reorder level on the product
-- ---------------------------------------------------------------------------
alter table public.drug_products
  add column if not exists reorder_level numeric;
alter table public.drug_products
  drop constraint if exists drug_products_reorder_level_check;
alter table public.drug_products
  add constraint drug_products_reorder_level_check check (reorder_level is null or reorder_level > 0);

comment on column public.drug_products.reorder_level is
  'Pharmacy stock (in date) at or below which the product is low. Set with set_reorder_level.';

-- ---------------------------------------------------------------------------
-- 3. Batches
-- ---------------------------------------------------------------------------
create table if not exists public.stock_items (
  id               uuid primary key default gen_random_uuid(),
  drug_product_id  uuid not null references public.drug_products (id),
  location         text not null default 'pharmacy',
  batch_number     text not null,
  expiry_date      date not null,
  quantity_on_hand numeric not null default 0,
  unit             text not null,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint stock_items_location_check check (length(trim(location)) > 0),
  constraint stock_items_batch_check check (length(trim(batch_number)) > 0),
  constraint stock_items_unit_check check (length(trim(unit)) > 0),
  constraint stock_items_quantity_check check (quantity_on_hand >= 0)
);

create unique index if not exists stock_items_batch_uidx
  on public.stock_items (drug_product_id, lower(trim(location)), batch_number);
create index if not exists stock_items_product_idx
  on public.stock_items (drug_product_id);

comment on table public.stock_items is
  'Stock by product, location and batch. quantity_on_hand is kept by stock_movements.';

-- ---------------------------------------------------------------------------
-- 4. The ledger
-- ---------------------------------------------------------------------------
create table if not exists public.stock_movements (
  id              uuid primary key default gen_random_uuid(),
  stock_item_id   uuid not null references public.stock_items (id),
  kind            text not null,
  quantity        numeric not null,
  balance_after   numeric not null default 0,
  reference_id    uuid,
  performed_by    text not null,
  performed_by_id uuid,
  performed_at    timestamptz not null default now(),
  reason          text,
  witness_id      uuid,
  witness_name    text,
  constraint stock_movements_kind_check
    check (kind in ('receipt', 'dispense', 'return', 'transferIn', 'transferOut',
                    'adjustment', 'expired', 'damaged')),
  constraint stock_movements_quantity_check check (quantity <> 0)
);

create index if not exists stock_movements_item_idx
  on public.stock_movements (stock_item_id, performed_at);

comment on table public.stock_movements is
  'Every change to a batch, signed, with the balance it left. Never updated or deleted.';

-- ---------------------------------------------------------------------------
-- 5. Dispense events: the batch they came from, and the witness
-- ---------------------------------------------------------------------------
alter table public.dispense_events
  add column if not exists witness_id   uuid,
  add column if not exists witness_name text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'dispense_events_stock_item_fkey') then
    alter table public.dispense_events
      add constraint dispense_events_stock_item_fkey
      foreign key (stock_item_id) references public.stock_items (id);
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 6. Read by any active user; written only by the functions below.
-- ---------------------------------------------------------------------------
alter table public.stock_items enable row level security;
alter table public.stock_movements enable row level security;

drop policy if exists stock_items_select on public.stock_items;
create policy stock_items_select on public.stock_items
  for select using (public.is_active_user());

drop policy if exists stock_movements_select on public.stock_movements;
create policy stock_movements_select on public.stock_movements
  for select using (public.is_active_user());

do $$
declare
  t text;
begin
  foreach t in array array['stock_items', 'stock_movements'] loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; stock tables are not streamed.';
end $$;

-- ---------------------------------------------------------------------------
-- 7. A movement applies itself to its batch, or is refused.
-- ---------------------------------------------------------------------------
create or replace function public.stock_movements_apply()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item public.stock_items;
  v_new  numeric;
begin
  select * into v_item from public.stock_items where id = new.stock_item_id for update;
  if not found then
    raise exception 'Stock batch % was not found.', new.stock_item_id using errcode = 'P0002';
  end if;
  v_new := v_item.quantity_on_hand + new.quantity;
  if v_new < 0 then
    raise exception 'Only % % of batch % is in stock.',
      trim_scale(v_item.quantity_on_hand), v_item.unit, v_item.batch_number using errcode = 'P0001';
  end if;
  update public.stock_items
     set quantity_on_hand = v_new, updated_at = now()
   where id = v_item.id;
  new.balance_after := v_new;
  return new;
end;
$$;

drop trigger if exists stock_movements_apply on public.stock_movements;
create trigger stock_movements_apply
  before insert on public.stock_movements
  for each row
  execute function public.stock_movements_apply();

-- ---------------------------------------------------------------------------
-- 8. Witnesses
-- ---------------------------------------------------------------------------

-- The witness's name, and for a controlled drug, the rules: someone, not
-- the person doing it, on the active staff.
create or replace function public.pharmacy_check_witness(p_drug_product_id uuid, p_witness_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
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
    raise exception 'A controlled drug needs a witness.' using errcode = '22023';
  end if;
  if p_witness_id = auth.uid() then
    raise exception 'The witness must be someone else.' using errcode = '22023';
  end if;
  if v_name is null then
    raise exception 'The witness must be an active member of staff.' using errcode = '22023';
  end if;
  return v_name;
end;
$$;

-- Who can witness: the active staff other than the caller. A function
-- because profiles may not be readable to everyone who handles stock.
create or replace function public.pharmacy_witness_candidates()
returns table (id uuid, name text, role text)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, p.name, coalesce(r.name, p.role)
    from public.profiles p
    left join public.roles r on r.id = p.role
   where public.is_active_user()
     and p.is_active
     and p.id is distinct from auth.uid()
   order by p.name;
$$;

grant execute on function public.pharmacy_witness_candidates() to authenticated;

-- ---------------------------------------------------------------------------
-- 9. Receipts, counts, write-offs, transfers, reorder levels
-- ---------------------------------------------------------------------------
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
  v_location text := coalesce(nullif(trim(coalesce(p_location, '')), ''), 'pharmacy');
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

-- A count (p_kind 'adjustment', p_quantity the quantity counted) or a
-- write-off ('expired' or 'damaged', p_quantity the quantity removed).
create or replace function public.adjust_stock(
  p_stock_item_id uuid,
  p_kind          text,
  p_quantity      numeric,
  p_reason        text,
  p_witness_id    uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item    public.stock_items;
  v_delta   numeric;
  v_witness text;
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

  v_witness := public.pharmacy_check_witness(v_item.drug_product_id, p_witness_id);
  select name into v_name from public.profiles where id = auth.uid();
  insert into public.stock_movements
    (stock_item_id, kind, quantity, performed_by, performed_by_id, reason, witness_id, witness_name)
  values
    (v_item.id, p_kind, v_delta, coalesce(v_name, 'Pharmacy'), auth.uid(), trim(p_reason),
     case when v_witness is null then null else p_witness_id end, v_witness);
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
  v_to      text := trim(coalesce(p_to_location, ''));
  v_ref     uuid := gen_random_uuid();
  v_witness text;
  v_name    text;
  v_reason  text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  if v_to = '' then
    raise exception 'Enter where the stock is going.' using errcode = '22023';
  end if;
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Enter a quantity above zero.' using errcode = '22023';
  end if;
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

create or replace function public.set_reorder_level(p_drug_product_id uuid, p_level numeric)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  if p_level is not null and p_level <= 0 then
    raise exception 'A reorder level must be above zero.' using errcode = '22023';
  end if;
  update public.drug_products set reorder_level = p_level where id = p_drug_product_id;
  if not found then
    raise exception 'Product % was not found.', p_drug_product_id using errcode = 'P0002';
  end if;
end;
$$;

grant execute on function public.receive_stock(uuid, text, date, numeric, text, text, text, uuid) to authenticated;
grant execute on function public.adjust_stock(uuid, text, numeric, text, uuid) to authenticated;
grant execute on function public.transfer_stock(uuid, text, numeric, text, uuid) to authenticated;
grant execute on function public.set_reorder_level(uuid, numeric) to authenticated;

-- ---------------------------------------------------------------------------
-- 10. Dispensing from stock (replaces 20260912200000's version, which had
--     no batch or witness).
-- ---------------------------------------------------------------------------
drop function if exists public.dispense_medication_order(uuid, text, numeric, text, int, text, date, text, text, boolean);

create or replace function public.dispense_medication_order(
  p_order_id      uuid,
  p_kind          text,
  p_quantity      numeric,
  p_unit          text,
  p_days_supply   int     default null,
  p_batch_number  text    default null,
  p_expiry_date   date    default null,
  p_received_by   text    default null,
  p_notes         text    default null,
  p_settle        boolean default false,
  p_stock_item_id uuid    default null,
  p_witness_id    uuid    default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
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

  v_witness := public.pharmacy_check_witness(coalesce(v_item.drug_product_id, v_order.drug_product_id), p_witness_id);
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
    case when v_witness is null then null else p_witness_id end, v_witness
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
       case when v_witness is null then null else p_witness_id end, v_witness);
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
$$;

comment on function public.dispense_medication_order is
  'Issues, refills, takes back or sends home a supply for an order, optionally from a stock batch, '
  'and keeps medication_orders.supply.';

grant execute on function
  public.dispense_medication_order(uuid, text, numeric, text, int, text, date, text, text, boolean, uuid, uuid)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 11. Low stock and expiry, daily
-- ---------------------------------------------------------------------------
create or replace function public.sweep_pharmacy_stock()
returns integer
language plpgsql
security definer
set search_path = public
as $$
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
                      filter (where i.expiry_date >= current_date
                                and lower(trim(i.location)) = 'pharmacy'), 0) as on_hand
      from public.drug_products p
      left join public.stock_items i on i.drug_product_id = p.id
     where p.is_active
       and p.reorder_level is not null
     group by p.id
    having coalesce(sum(i.quantity_on_hand)
                      filter (where i.expiry_date >= current_date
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
       and i.expiry_date <= current_date + 90
  loop
    v_count := v_count + public.notify_users(
      p_recipients    => v_recipients,
      p_category      => 'pharmacy_expiry',
      p_severity      => case when r.expiry_date < current_date then 'warning' else 'info' end,
      p_title         => case when r.expiry_date < current_date then 'Expired stock: ' else 'Expiring stock: ' end
                         || r.label,
      p_body          => 'Batch ' || r.batch_number || ' (' || trim_scale(r.quantity_on_hand) || ' ' || r.unit
                         || ', ' || r.location || ') '
                         || case when r.expiry_date < current_date then 'expired on ' else 'expires on ' end
                         || to_char(r.expiry_date, 'DD Mon YYYY') || '.',
      p_dedupe_suffix => r.id::text || ':' || v_week,
      p_action_route  => '/pharmacy-portal'
    );
  end loop;

  return v_count;
end;
$$;

comment on function public.sweep_pharmacy_stock is
  'Tells manage_stock holders about low stock and batches expiring within 90 days, once a week each. '
  'Returns the notifications created.';

do $$
begin
  begin
    create extension if not exists pg_cron;
  exception when others then
    raise notice 'pg_cron could not be created here (%). Enable it, then run '
                 'the cron.schedule call below by hand.', sqlerrm;
  end;

  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'pharmacy-stock-sweep',
      '0 6 * * *',
      $job$ select public.sweep_pharmacy_stock(); $job$
    );
    raise notice 'Scheduled pharmacy-stock-sweep daily at 06:00.';
  else
    raise notice 'pg_cron absent: sweep_pharmacy_stock() is installed but NOT scheduled.';
  end if;
end;
$$;

-- To stop it: select cron.unschedule('pharmacy-stock-sweep');
-- To see what it would do: select public.sweep_pharmacy_stock();
