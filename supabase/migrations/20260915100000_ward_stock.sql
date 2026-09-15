-- Migration: 20260915100000_ward_stock.sql
-- Description: Ward stock and requisitions. Each inpatient ward holds its
-- own stock (stock_items already key by location; the pharmacy's is
-- 'pharmacy'), doses given on the ward consume it, and a ward short of a
-- product asks the pharmacy for more with a requisition.
--
--   - request_ward_stock: raise a requisition. Granted to every clinical
--     role. Approving and delivering one stays with manage_stock
--     (pharmacist, admin), the same permission that moves stock.
--   - stock_locations: the registry of places stock can be. Seeded with
--     'pharmacy' and one row per ward ('ward:<ward id>'), and kept in step
--     with wards by a trigger, so a new ward is stockable at once. ER, OT
--     and OPD join later as more rows.
--   - stock_movements.kind gains 'administer': a dose given to a patient
--     off the ward's own shelf. The same before-insert trigger applies it
--     and refuses a negative balance, and a controlled drug's every
--     movement still needs a witness.
--   - administer_medication_stock: what the ward's bedside uses. It reads
--     the encounter's ward_number, so the caller need only know the
--     encounter, and takes whole dispensing units off the ward's in-date
--     batches, first to expire first, across as many batches as it takes.
--     It refuses rather than going negative: the client checks first and
--     warns, the ledger never lies.
--   - stock_requisitions and its lines: a ward's ask. requested ->
--     approved or rejected by the pharmacy -> delivered, batch by batch,
--     each delivery a pair of transferIn/transferOut movements that name
--     the requisition. A line may be part-delivered; the requisition is
--     delivered once no line is still waiting.
--   - Ward stock is read with the existing stock_items policies; the
--     requisition tables are read by everyone signed in and written only
--     by these functions.

-- ---------------------------------------------------------------------------
-- 1. Permission
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['request_ward_stock']) as code
),
updated_at = now()
where id in ('admin', 'doctor', 'surgeon', 'anesthetist', 'nurse', 'pharmacist');

-- ---------------------------------------------------------------------------
-- 2. Locations
-- ---------------------------------------------------------------------------
create table if not exists public.stock_locations (
  code        text primary key,
  name        text not null,
  kind        text not null default 'ward'
                constraint stock_locations_kind_check
                check (kind in ('pharmacy', 'ward', 'er', 'ot', 'opd')),
  is_active   boolean not null default true,
  created_at  timestamptz not null default now()
);

comment on table public.stock_locations is
  'The places stock can be. stock_items.location is one of these codes; the pharmacy is ''pharmacy''.';

insert into public.stock_locations (code, name, kind)
values ('pharmacy', 'Pharmacy', 'pharmacy')
on conflict (code) do update set name = excluded.name;

insert into public.stock_locations (code, name, kind)
select 'ward:' || w.id, 'Ward ' || w.name, 'ward'
  from public.wards w
on conflict (code) do update set name = excluded.name;

-- Keep a location row for every ward, from here on.
create or replace function public.stock_location_for_ward()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.stock_locations (code, name, kind)
  values ('ward:' || new.id, 'Ward ' || new.name, 'ward')
  on conflict (code) do update set name = excluded.name, is_active = true;
  return new;
end;
$$;

drop trigger if exists wards_stock_location on public.wards;
create trigger wards_stock_location
  after insert or update of id, name on public.wards
  for each row execute function public.stock_location_for_ward();

alter table public.stock_locations enable row level security;
drop policy if exists stock_locations_select on public.stock_locations;
create policy stock_locations_select on public.stock_locations
  for select using (auth.uid() is not null);

-- ---------------------------------------------------------------------------
-- 3. The administer movement
-- ---------------------------------------------------------------------------
alter table public.stock_movements
  drop constraint if exists stock_movements_kind_check;
alter table public.stock_movements
  add constraint stock_movements_kind_check
    check (kind in ('receipt', 'dispense', 'return', 'transferIn', 'transferOut',
                    'adjustment', 'expired', 'damaged', 'administer'));

-- ---------------------------------------------------------------------------
-- 4. Requisitions
-- ---------------------------------------------------------------------------
create table if not exists public.stock_requisitions (
  id              uuid primary key default gen_random_uuid(),
  location        text not null references public.stock_locations (code),
  status          text not null default 'requested'
                    constraint stock_requisitions_status_check
                    check (status in ('requested', 'approved', 'rejected', 'delivered', 'cancelled')),
  priority        text not null default 'routine'
                    constraint stock_requisitions_priority_check
                    check (priority in ('routine', 'urgent')),
  note            text,
  requested_by    text not null,
  requested_by_id uuid,
  requested_at    timestamptz not null default now(),
  decided_by      text,
  decided_by_id   uuid,
  decided_at      timestamptz,
  decision_note   text,
  delivered_at    timestamptz
);

create index if not exists stock_requisitions_status_idx
  on public.stock_requisitions (status, requested_at desc);
create index if not exists stock_requisitions_location_idx
  on public.stock_requisitions (location);

comment on table public.stock_requisitions is
  'A location''s ask for stock, usually a ward''s. Written only by the functions below.';

create table if not exists public.stock_requisition_lines (
  id                 uuid primary key default gen_random_uuid(),
  requisition_id     uuid not null references public.stock_requisitions (id) on delete cascade,
  drug_product_id    uuid not null references public.drug_products (id),
  quantity           numeric not null
                       constraint stock_requisition_lines_quantity_check check (quantity > 0),
  unit               text not null default '',
  status             text not null default 'pending'
                       constraint stock_requisition_lines_status_check
                       check (status in ('pending', 'delivered', 'rejected')),
  delivered_quantity numeric not null default 0
                       constraint stock_requisition_lines_delivered_check check (delivered_quantity >= 0),
  note               text,
  created_at         timestamptz not null default now()
);

create index if not exists stock_requisition_lines_req_idx
  on public.stock_requisition_lines (requisition_id);

comment on table public.stock_requisition_lines is
  'One product of a requisition, and how much of it has arrived. delivered_quantity counts dispensing units.';

alter table public.stock_requisitions enable row level security;
alter table public.stock_requisition_lines enable row level security;

drop policy if exists stock_requisitions_select on public.stock_requisitions;
create policy stock_requisitions_select on public.stock_requisitions
  for select using (auth.uid() is not null);
drop policy if exists stock_requisition_lines_select on public.stock_requisition_lines;
create policy stock_requisition_lines_select on public.stock_requisition_lines
  for select using (auth.uid() is not null);

-- ---------------------------------------------------------------------------
-- 5. Raising a requisition
-- ---------------------------------------------------------------------------
-- p_lines: [{"drugProductId": "<uuid>", "quantity": 20, "unit": "tablet", "note": null}, ...]
create or replace function public.create_stock_requisition(
  p_location        text,
  p_lines           jsonb,
  p_priority        text default 'routine',
  p_note            text default null,
  p_requested_by    text default null,
  p_requested_by_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id      uuid := gen_random_uuid();
  v_line    jsonb;
  v_product public.drug_products;
  v_uid     uuid := auth.uid();
  v_name    text;
begin
  if not public.has_permission('request_ward_stock') then
    raise exception 'You do not have permission to request stock.' using errcode = '42501';
  end if;
  if p_priority not in ('routine', 'urgent') then
    raise exception 'Unknown priority: %.', p_priority using errcode = '22023';
  end if;
  if jsonb_typeof(p_lines) <> 'array' or p_lines = '[]'::jsonb then
    raise exception 'A requisition needs at least one product.' using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = v_uid;
  v_name := nullif(trim(coalesce(p_requested_by, v_name, '')), '');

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

  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Approving or rejecting one
-- ---------------------------------------------------------------------------
create or replace function public.decide_stock_requisition(
  p_requisition_id uuid,
  p_approve        boolean,
  p_note           text default null,
  p_decided_by     text default null,
  p_decided_by_id  uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req  public.stock_requisitions;
  v_uid  uuid := auth.uid();
  v_name text;
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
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
         decided_by = coalesce(nullif(trim(coalesce(p_decided_by, '')), ''), v_name, 'Pharmacy'),
         decided_by_id = coalesce(p_decided_by_id, v_uid),
         decided_at = now(),
         decision_note = nullif(trim(coalesce(p_note, '')), '')
   where id = p_requisition_id;

  if not p_approve then
    update public.stock_requisition_lines set status = 'rejected'
     where requisition_id = p_requisition_id and status = 'pending';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Delivering one
-- ---------------------------------------------------------------------------
-- p_deliveries: [{"lineId": "<uuid>", "quantity": 20, "stockItemId": null}, ...]
-- A line without a stockItemId is taken from the pharmacy's in-date batches,
-- first to expire first, across as many as it takes.
create or replace function public.deliver_stock_requisition(
  p_requisition_id  uuid,
  p_deliveries      jsonb,
  p_witness_id      uuid default null,
  p_delivered_by    text default null,
  p_delivered_by_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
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

    v_witness := public.pharmacy_check_witness(v_line.drug_product_id, p_witness_id);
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
         'Requisition: to ' || v_req.location, case when v_witness is null then null else p_witness_id end, v_witness),
        (v_target.id, 'transferIn', v_take, p_requisition_id, v_name, coalesce(p_delivered_by_id, v_uid),
         'Requisition: from the pharmacy', case when v_witness is null then null else p_witness_id end, v_witness);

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
$$;

-- ---------------------------------------------------------------------------
-- 8. A dose off the ward's shelf
-- ---------------------------------------------------------------------------
-- Takes p_units dispensing units of the product off the ward the encounter
-- is on, first to expire first across in-date batches. Raises when the ward
-- holds less than that (the client checks first and warns, this refuses) or
-- the patient is not on a ward. p_reference_id is the administration.
create or replace function public.administer_medication_stock(
  p_encounter_id    uuid,
  p_drug_product_id uuid,
  p_units           numeric,
  p_reference_id    uuid default null,
  p_witness_id      uuid default null,
  p_performed_by    text default null,
  p_performed_by_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ward    text;
  v_item    public.stock_items;
  v_left    numeric;
  v_take    numeric;
  v_witness text;
  v_name    text;
  v_uid     uuid := auth.uid();
begin
  if not public.has_permission('administer_medication') then
    raise exception 'You do not have permission to administer medication.' using errcode = '42501';
  end if;
  if p_units is null or p_units <= 0 then
    raise exception 'Nothing to take off the ward''s stock.' using errcode = '22023';
  end if;
  select ward_number into v_ward from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id using errcode = 'P0002';
  end if;
  if v_ward is null or trim(v_ward) = '' then
    raise exception 'This patient is not on a ward, so ward stock was not changed.'
      using errcode = 'P0001';
  end if;

  -- What the ward actually holds, before anything is written.
  if coalesce((select sum(quantity_on_hand)
                 from public.stock_items
                where drug_product_id = p_drug_product_id
                  and lower(trim(location)) = 'ward:' || lower(trim(v_ward))
                  and quantity_on_hand > 0
                  and (expiry_date is null or expiry_date >= current_date)), 0) < p_units then
    raise exception 'The ward holds less than % of that product in date.', trim_scale(p_units)
      using errcode = 'P0001';
  end if;

  v_left := p_units;
  v_witness := public.pharmacy_check_witness(p_drug_product_id, p_witness_id);
  select name into v_name from public.profiles where id = v_uid;
  v_name := coalesce(nullif(trim(coalesce(p_performed_by, '')), ''), v_name, 'Ward');

  while v_left > 0 loop
    select * into v_item from public.stock_items
     where drug_product_id = p_drug_product_id
       and lower(trim(location)) = 'ward:' || lower(trim(v_ward))
       and quantity_on_hand > 0
       and (expiry_date is null or expiry_date >= current_date)
     order by expiry_date nulls last, batch_number
     limit 1
     for update;
    v_take := least(v_left, v_item.quantity_on_hand);

    insert into public.stock_movements
      (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, reason, witness_id, witness_name)
    values
      (v_item.id, 'administer', -v_take, p_reference_id, v_name,
       coalesce(p_performed_by_id, v_uid), 'Given to a patient',
       case when v_witness is null then null else p_witness_id end, v_witness);

    v_left := v_left - v_take;
  end loop;
end;
$$;

grant execute on function public.create_stock_requisition(text, jsonb, text, text, text, uuid) to authenticated;
grant execute on function public.decide_stock_requisition(uuid, boolean, text, text, uuid) to authenticated;
grant execute on function public.deliver_stock_requisition(uuid, jsonb, uuid, text, uuid) to authenticated;
grant execute on function public.administer_medication_stock(uuid, uuid, numeric, uuid, uuid, text, uuid) to authenticated;