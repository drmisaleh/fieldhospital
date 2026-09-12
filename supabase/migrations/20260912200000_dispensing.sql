-- Migration: 20260912200000_dispensing.sql
-- Description: Dispensing against the order, the supply it leaves on the
-- ward, returns, and the pharmacy's resupply and return notifications
-- (docs/pharmacy-portal-design.md §3.3, phase 3).
--
--   - dispense_events: one row per issue, refill, return or take-home
--     supply, with the batch and expiry, who dispensed it and who on the ward
--     received it. Written only by dispense_medication_order.
--   - medication_orders.supply (jsonb): what is on the ward for the order,
--     in dispensing units (issued, less returns), when it was last issued,
--     and suppliedUntil, when it runs out. The pharmacist says how many days
--     a supply covers; a refill extends suppliedUntil from whichever is later,
--     now or the current date. Converting mg doses into tablets would need
--     numeric strengths the formulary does not hold, so the run-out date is
--     the pharmacist's, not a calculation.
--   - Like the pharmacy's check, the supply is the database's:
--     medication_orders_guard_verification now also keeps it unchanged on
--     updates that do not come from the dispense RPC, and a regimen change
--     carries it to the new order (and empties the old one) in
--     medication_orders_before_insert, so a dose change is not a return.
--   - dispense_medication_order(...) needs dispense_medication. Issue,
--     refill and take-home need a live order and an unexpired batch; a
--     return cannot exceed what is on the ward, and "settle" records that
--     nothing more will come back. Logs DISPENSE or DISPENSE RETURN on the
--     order. Dispensing does not wait for verification: a STAT dose needs
--     its supply before anyone has checked it.
--   - Notifications to dispense_medication holders: pharmacy_return when an
--     order stops with stock on the ward (deferred to commit, so a regimen
--     change's carry-over is seen first), and pharmacy_resupply from an
--     hourly sweep when a supply runs out within 24 hours.

-- ---------------------------------------------------------------------------
-- 1. Action types for the order's log. Not used in this transaction.
-- ---------------------------------------------------------------------------
alter type public.medication_order_action_type add value if not exists 'dispense';
alter type public.medication_order_action_type add value if not exists 'dispenseReturn';

-- ---------------------------------------------------------------------------
-- 2. The supply on the order.
-- ---------------------------------------------------------------------------
alter table public.medication_orders
  add column if not exists supply jsonb;

comment on column public.medication_orders.supply is
  'What the pharmacy has issued to the ward for this order, less returns: '
  '{quantityOnWard, unit, lastDispensedAt, suppliedUntil}. Set only by dispense_medication_order.';

-- ---------------------------------------------------------------------------
-- 3. Dispense events.
-- ---------------------------------------------------------------------------
create table if not exists public.dispense_events (
  id                  uuid primary key default gen_random_uuid(),
  medication_order_id uuid not null references public.medication_orders (id),
  patient_id          uuid not null references public.patients (id),
  encounter_id        uuid not null references public.encounters (id),
  drug_product_id     uuid references public.drug_products (id),
  stock_item_id       uuid,  -- phase 4 adds the stock_items foreign key
  medication_name     text not null,
  kind                text not null,
  quantity            numeric not null,
  unit                text not null,
  days_supply         int,
  batch_number        text,
  expiry_date         date,
  dispensed_by        text not null,
  dispensed_by_id     uuid,
  dispensed_at        timestamptz not null default now(),
  received_by         text,
  notes               text,
  constraint dispense_events_kind_check
    check (kind in ('initial', 'refill', 'return', 'takeHome')),
  -- A return of nothing is how "nothing more will come back" is recorded.
  constraint dispense_events_quantity_check
    check (quantity >= 0 and (quantity > 0 or kind = 'return')),
  constraint dispense_events_unit_check check (length(trim(unit)) > 0),
  constraint dispense_events_days_supply_check check (days_supply is null or days_supply > 0)
);

create index if not exists dispense_events_dispensed_at_idx
  on public.dispense_events (dispensed_at desc);
create index if not exists dispense_events_order_idx
  on public.dispense_events (medication_order_id);

comment on table public.dispense_events is
  'Everything the pharmacy has issued to, or taken back from, the wards. Written by dispense_medication_order.';

alter table public.dispense_events enable row level security;

drop policy if exists dispense_events_select on public.dispense_events;
create policy dispense_events_select on public.dispense_events
  for select using (public.is_active_user());
-- No insert, update or delete policy: only the RPC writes, and nothing edits.

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'dispense_events'
  ) then
    alter publication supabase_realtime add table public.dispense_events;
  end if;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; dispense_events is not streamed.';
end $$;

-- ---------------------------------------------------------------------------
-- 4. The guard now keeps the supply too (20260912100000 kept the check).
-- ---------------------------------------------------------------------------
create or replace function public.medication_orders_guard_verification()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if coalesce(current_setting('app.medication_verification', true), '') <> 'on' then
    new.verification_status := old.verification_status;
    new.verified_by         := old.verified_by;
    new.verified_by_id      := old.verified_by_id;
    new.verified_at         := old.verified_at;
    new.verification_note   := old.verification_note;
    new.prescribed_by_id    := old.prescribed_by_id;
  end if;
  if coalesce(current_setting('app.medication_supply', true), '') <> 'on' then
    new.supply := old.supply;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. New orders start with no supply, except a regimen change, which takes
--    the supply of the order it replaces (and empties that one).
-- ---------------------------------------------------------------------------
create or replace function public.medication_orders_before_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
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
    when exists (
      select 1
        from public.profiles p
        join public.roles r on r.id = p.role
       where p.id = auth.uid()
         and 'verify_medication_order' = any (r.permissions)
    ) then 'notRequired'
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
$$;

-- ---------------------------------------------------------------------------
-- 6. Dispensing.
-- ---------------------------------------------------------------------------
create or replace function public.dispense_medication_order(
  p_order_id     uuid,
  p_kind         text,
  p_quantity     numeric,
  p_unit         text,
  p_days_supply  int     default null,
  p_batch_number text    default null,
  p_expiry_date  date    default null,
  p_received_by  text    default null,
  p_notes        text    default null,
  p_settle       boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order   public.medication_orders;
  v_uid     uuid := auth.uid();
  v_name    text;
  v_unit    text := trim(coalesce(p_unit, ''));
  v_now     timestamptz := now();
  v_on_ward numeric;
  v_left    numeric;
  v_until   timestamptz;
  v_supply  jsonb;
  v_id      uuid;
  v_what    text;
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
  if v_unit = '' then
    raise exception 'Enter the unit dispensed.' using errcode = '22023';
  end if;
  if p_days_supply is not null and p_days_supply <= 0 then
    raise exception 'Days covered must be above zero.' using errcode = '22023';
  end if;
  if p_kind <> 'return' and p_expiry_date is not null and p_expiry_date < current_date then
    raise exception 'That batch expired on %.', p_expiry_date using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found then
    raise exception 'Medication order % was not found.', p_order_id using errcode = 'P0002';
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

  select name into v_name from public.profiles where id = v_uid;

  insert into public.dispense_events (
    medication_order_id, patient_id, encounter_id, drug_product_id, medication_name,
    kind, quantity, unit, days_supply, batch_number, expiry_date,
    dispensed_by, dispensed_by_id, dispensed_at, received_by, notes
  ) values (
    p_order_id, v_order.patient_id, v_order.encounter_id, v_order.drug_product_id, v_order.medication_name,
    p_kind, p_quantity, v_unit, p_days_supply, nullif(trim(coalesce(p_batch_number, '')), ''), p_expiry_date,
    coalesce(v_name, 'Pharmacy'), v_uid, v_now,
    nullif(trim(coalesce(p_received_by, '')), ''), nullif(trim(coalesce(p_notes, '')), '')
  )
  returning id into v_id;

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
  -- A take-home supply leaves with the patient and changes nothing on the ward.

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
    || case when p_days_supply is not null then ' for ' || p_days_supply || ' days' else '' end
    || case when p_kind = 'return' and coalesce(p_settle, false) then '; nothing more to come back' else '' end;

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
  'Issues, refills, takes back or sends home a supply for an order, and keeps medication_orders.supply.';

grant execute on function
  public.dispense_medication_order(uuid, text, numeric, text, int, text, date, text, text, boolean)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 7. An order stopped with stock on the ward -> the pharmacy, to collect it.
--    Deferred to commit: a regimen change stops the old order before it
--    inserts the new one, which takes the stock; by commit the old order
--    holds none and nobody is told.
-- ---------------------------------------------------------------------------
create or replace function public.notify_pharmacy_on_order_stopped()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_supply  jsonb;
  v_qty     numeric;
  v_patient text;
begin
  if new.status not in ('discontinued', 'completed', 'cancelled')
     or old.status not in ('active', 'onHold') then
    return null;
  end if;
  if coalesce(new.therapy_category, 'medication') = 'bloodProduct' then
    return null;
  end if;

  select supply into v_supply from public.medication_orders where id = new.id;
  v_qty := coalesce((v_supply ->> 'quantityOnWard')::numeric, 0);
  if v_qty <= 0 then
    return null;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  perform public.notify_users(
    p_recipients    => public.users_with_permission('dispense_medication'),
    p_category      => 'pharmacy_return',
    p_severity      => 'info',
    p_title         => 'Return to pharmacy: ' || new.medication_name,
    p_body          => coalesce(v_patient, 'A patient') || '''s order was stopped with '
                       || trim_scale(v_qty) || ' ' || coalesce(v_supply ->> 'unit', '') || ' on the ward.',
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'medication_orders',
    p_source_id     => new.id,
    p_action_route  => '/pharmacy-portal'
  );
  return null;
end;
$$;

drop trigger if exists medication_orders_notify_return on public.medication_orders;
create constraint trigger medication_orders_notify_return
  after update of status on public.medication_orders
  deferrable initially deferred
  for each row
  execute function public.notify_pharmacy_on_order_stopped();

-- ---------------------------------------------------------------------------
-- 8. Resupply: live orders whose supply runs out within a day. One
--    notification per supply period (the dedupe suffix carries suppliedUntil).
-- ---------------------------------------------------------------------------
create or replace function public.sweep_pharmacy_resupply()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recipients uuid[] := public.users_with_permission('dispense_medication');
  v_count      integer := 0;
  r            record;
begin
  if cardinality(v_recipients) = 0 then
    return 0;
  end if;

  for r in
    select o.id, o.medication_name, o.patient_id, o.encounter_id,
           (o.supply ->> 'suppliedUntil')::timestamptz as until,
           p.name as patient
      from public.medication_orders o
      left join public.patients p on p.id = o.patient_id
     where o.status in ('active', 'onHold')
       and coalesce(o.therapy_category, 'medication') <> 'bloodProduct'
       and o.supply ->> 'suppliedUntil' is not null
       and (o.supply ->> 'suppliedUntil')::timestamptz <= now() + interval '24 hours'
  loop
    v_count := v_count + public.notify_users(
      p_recipients    => v_recipients,
      p_category      => 'pharmacy_resupply',
      p_severity      => case when r.until <= now() then 'warning' else 'info' end,
      p_title         => 'Resupply: ' || r.medication_name,
      p_body          => 'The supply for ' || coalesce(r.patient, 'a patient')
                         || case when r.until <= now() then ' has run out.' else ' runs out within a day.' end,
      p_dedupe_suffix => r.id::text || ':' || floor(extract(epoch from r.until))::text,
      p_patient_id    => r.patient_id,
      p_encounter_id  => r.encounter_id,
      p_source_table  => 'medication_orders',
      p_source_id     => r.id,
      p_action_route  => '/pharmacy-portal'
    );
  end loop;
  return v_count;
end;
$$;

comment on function public.sweep_pharmacy_resupply is
  'Tells the pharmacy about live orders whose ward supply runs out within 24 hours. Returns the notifications created.';

-- Guarded as in 20260908190000: without pg_cron the sweep is installed but
-- not scheduled.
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
      'pharmacy-resupply-sweep',
      '0 * * * *',
      $job$ select public.sweep_pharmacy_resupply(); $job$
    );
    raise notice 'Scheduled pharmacy-resupply-sweep hourly.';
  else
    raise notice 'pg_cron absent: sweep_pharmacy_resupply() is installed but NOT scheduled.';
  end if;
end;
$$;

-- To stop it: select cron.unschedule('pharmacy-resupply-sweep');
-- To see what it would do: select public.sweep_pharmacy_resupply();
