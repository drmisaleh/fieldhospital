-- A controlled drug's count is checked by a second person, and a count is
-- made without seeing the record.
--
--   1. stock_count_discrepancies: a count of a controlled drug that differs
--      from the record waits for someone other than the counter to approve
--      it (resolve_stock_discrepancy); the pharmacy is notified. Other
--      drugs' counts apply at once, as before.
--   2. A count says what the difference is (p_reason_code): a counting or
--      paperwork error, breakage, expiry, a suspected loss, stock found, or
--      something else.
--   3. A drug stops being controlled only through release_controlled_product,
--      with a reason and a witness's badge and PIN: an admin could untick
--      it in the formulary and so lift the witness from every movement.

create table if not exists public.stock_count_discrepancies (
  id             uuid primary key default gen_random_uuid(),
  stock_item_id  uuid not null references public.stock_items (id),
  on_record      numeric not null,
  counted        numeric not null check (counted >= 0),
  reason_code    text not null,
  reason         text not null,
  counted_by     text not null,
  counted_by_id  uuid,
  counted_at     timestamptz not null default now(),
  witness_id     uuid,
  witness_name   text,
  status         text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  decided_by     text,
  decided_by_id  uuid,
  decided_at     timestamptz,
  decision_note  text,
  movement_id    uuid
);
create index if not exists stock_count_discrepancies_pending_idx
  on public.stock_count_discrepancies (stock_item_id) where status = 'pending';

alter table public.stock_count_discrepancies enable row level security;
revoke all on public.stock_count_discrepancies from anon, authenticated;
grant select on public.stock_count_discrepancies to authenticated;
drop policy if exists stock_count_discrepancies_read on public.stock_count_discrepancies;
create policy stock_count_discrepancies_read on public.stock_count_discrepancies
  for select to authenticated
  using (public.has_permission('manage_stock') or public.has_permission('access_pharmacy_portal'));

do $$
begin
  if not exists (select 1 from pg_publication_tables
                  where pubname = 'supabase_realtime' and tablename = 'stock_count_discrepancies') then
    alter publication supabase_realtime add table public.stock_count_discrepancies;
  end if;
end;
$$;

comment on table public.stock_count_discrepancies is
  'A controlled drug''s count that differs from the record, waiting for a second person. Written only by adjust_stock and resolve_stock_discrepancy.';

drop function if exists public.adjust_stock(uuid, text, numeric, text, uuid, uuid);
create function public.adjust_stock(p_stock_item_id uuid, p_kind text, p_quantity numeric, p_reason text, p_witness_attestation_id uuid DEFAULT NULL::uuid, p_request_id uuid DEFAULT NULL::uuid, p_reason_code text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seen    jsonb;
  v_item    public.stock_items;
  v_delta   numeric;
  v_witness text;
  v_witness_id uuid;
  v_name    text;
  v_controlled boolean;
  v_id      uuid;
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  -- A retry of a request already taken returns what it returned.
  v_seen := public._pharmacy_request(p_request_id, 'adjust');
  if v_seen is not null then
    return;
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
    if p_reason_code is null or p_reason_code not in
       ('countingError', 'documentationError', 'breakage', 'expired', 'suspectedLoss', 'found', 'other') then
      raise exception 'Say what the difference is: a counting or paperwork error, breakage, expiry, a suspected loss, stock found, or something else.'
        using errcode = '22023';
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

  -- A controlled drug's count that differs is a discrepancy: it waits for a
  -- second person to approve it, and the pharmacy is told. The balance is
  -- not overwritten by the one who counted.
  select is_controlled into v_controlled from public.drug_products where id = v_item.drug_product_id;
  if p_kind = 'adjustment' and coalesce(v_controlled, false) then
    insert into public.stock_count_discrepancies
      (stock_item_id, on_record, counted, reason_code, reason, counted_by, counted_by_id, witness_id, witness_name)
    values
      (v_item.id, v_item.quantity_on_hand, p_quantity, p_reason_code, trim(p_reason),
       coalesce(v_name, 'Pharmacy'), auth.uid(), v_witness_id, v_witness)
    returning id into v_id;
    perform public.notify_users(
      p_recipients    => array(select u from unnest(public.users_with_permission('manage_stock')) u
                                where u is distinct from auth.uid()),
      p_category      => 'pharmacy_count_discrepancy',
      p_severity      => 'critical',
      p_title         => 'Controlled drug count differs: '
                         || (select generic_name || ' ' || strength from public.drug_products where id = v_item.drug_product_id),
      p_body          => coalesce(v_name, 'A pharmacist') || ' counted ' || trim_scale(p_quantity) || ' ' || v_item.unit
                         || ' of batch ' || v_item.batch_number || '; the record says ' || trim_scale(v_item.quantity_on_hand)
                         || '. It waits for a second person to approve.',
      p_dedupe_suffix => v_id::text,
      p_source_table  => 'stock_count_discrepancies',
      p_source_id     => v_id,
      p_action_route  => '/pharmacy-portal/stock'
    );
    return;
  end if;

  insert into public.stock_movements
    (stock_item_id, kind, quantity, performed_by, performed_by_id, reason, witness_id, witness_name)
  values
    (v_item.id, p_kind, v_delta, coalesce(v_name, 'Pharmacy'), auth.uid(),
     case when p_kind = 'adjustment' then p_reason_code || ': ' else '' end || trim(p_reason),
     case when v_witness is null then null else v_witness_id end, v_witness);
end;
$function$;

revoke execute on function public.adjust_stock(uuid, text, numeric, text, uuid, uuid, text) from public, anon;
grant execute on function public.adjust_stock(uuid, text, numeric, text, uuid, uuid, text) to authenticated;

-- A second person's decision on a discrepancy: approved, the count becomes
-- the balance (by the difference counted, so what moved since stays
-- counted); rejected, nothing changes and it is counted again.
create or replace function public.resolve_stock_discrepancy(p_id uuid, p_approve boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row   public.stock_count_discrepancies;
  v_item  public.stock_items;
  v_uid   uuid := auth.uid();
  v_name  text;
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  v_move  uuid;
begin
  if not public.has_permission('manage_stock') then
    raise exception 'You do not have permission to manage stock.' using errcode = '42501';
  end if;
  select * into v_row from public.stock_count_discrepancies where id = p_id for update;
  if not found then
    raise exception 'That count is no longer there.' using errcode = 'P0002';
  end if;
  if v_row.status <> 'pending' then
    raise exception 'That count has been decided already.' using errcode = 'P0001';
  end if;
  if v_row.counted_by_id = v_uid then
    raise exception 'You made this count; someone else approves it.' using errcode = '42501', hint = 'own_count';
  end if;
  if not p_approve and v_note is null then
    raise exception 'Say why it is not approved.' using errcode = '22023';
  end if;
  select name into v_name from public.profiles where id = v_uid;

  if p_approve then
    select * into v_item from public.stock_items where id = v_row.stock_item_id for update;
    insert into public.stock_movements
      (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, reason, witness_id, witness_name)
    values
      (v_item.id, 'adjustment', v_row.counted - v_row.on_record, v_row.id, v_row.counted_by, v_row.counted_by_id,
       v_row.reason_code || ': ' || v_row.reason || '; approved by ' || coalesce(v_name, 'the pharmacy')
         || coalesce(': ' || v_note, ''),
       v_row.witness_id, v_row.witness_name)
    returning id into v_move;
  end if;

  update public.stock_count_discrepancies
     set status = case when p_approve then 'approved' else 'rejected' end,
         decided_by = coalesce(v_name, 'Pharmacy'), decided_by_id = v_uid, decided_at = now(),
         decision_note = v_note, movement_id = v_move
   where id = p_id;
end;
$$;

revoke execute on function public.resolve_stock_discrepancy(uuid, boolean, text) from public, anon;
grant execute on function public.resolve_stock_discrepancy(uuid, boolean, text) to authenticated;

-- 3. A drug stops being controlled through its own witnessed step
create or replace function public.drug_products_guard_controlled()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.is_controlled and not new.is_controlled
     and coalesce(current_setting('app.controlled_change', true), '') <> 'on' then
    raise exception 'A controlled drug stops being controlled through its own step, with a reason and a witness.'
      using errcode = '42501', hint = 'controlled_change';
  end if;
  return new;
end;
$$;

drop trigger if exists drug_products_guard_controlled on public.drug_products;
create trigger drug_products_guard_controlled
  before update of is_controlled on public.drug_products
  for each row execute function public.drug_products_guard_controlled();

create or replace function public.release_controlled_product(
  p_product_id uuid,
  p_reason text,
  p_witness_attestation_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_product public.drug_products;
  v_reason  text := nullif(btrim(coalesce(p_reason, '')), '');
  v_witness uuid;
  v_wname   text;
  v_name    text;
begin
  if not public.has_permission('configure_facility') then
    raise exception 'You do not have permission to change the formulary.' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why it is no longer controlled.' using errcode = '22023';
  end if;
  select * into v_product from public.drug_products where id = p_product_id for update;
  if not found then
    raise exception 'Product % was not found.', p_product_id using errcode = 'P0002';
  end if;
  if not v_product.is_controlled then
    raise exception 'That product is not controlled.' using errcode = 'P0001';
  end if;
  v_witness := public._consume_witness_attestation(p_witness_attestation_id, p_product_id, 'pharmacy');
  if v_witness is null then
    raise exception 'A controlled drug stops being controlled with a witness: ask them to scan their badge.'
      using errcode = '22023', hint = 'witness_required';
  end if;
  select name into v_wname from public.profiles where id = v_witness;
  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.controlled_change', 'on', true);
  update public.drug_products set is_controlled = false where id = p_product_id;
  perform set_config('app.controlled_change', 'off', true);

  insert into public.audit_events (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, reason, changes)
  values ('drug_products', p_product_id::text, 'uncontrolled_' || gen_random_uuid()::text, now(),
          coalesce(auth.uid()::text, ''), coalesce(v_name, ''), 'releaseControlled',
          v_reason || '; witnessed by ' || coalesce(v_wname, 'a colleague'),
          jsonb_build_object('isControlled', jsonb_build_object('from', true, 'to', false)));
end;
$$;

revoke execute on function public.release_controlled_product(uuid, text, uuid) from public, anon;
grant execute on function public.release_controlled_product(uuid, text, uuid) to authenticated;
