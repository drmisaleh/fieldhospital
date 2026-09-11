-- Migration: 20260912100000_medication_verification.sql
-- Description: The pharmacist's check of each prescription
-- (docs/pharmacy-portal-design.md §3.2, phase 2).
--
--   - verify_medication_order: a new permission, granted to pharmacist and
--     admin. The pharmacy's new-prescription notification moves to it from
--     access_pharmacy_portal.
--   - medication_orders gains verification_status (pending, verified,
--     queried, notRequired), who verified it and when, the pharmacist's note,
--     and prescribed_by_id. The prescriber columns were dropped in
--     20260823230000, so without prescribed_by_id a query has nobody to go
--     to; it is backfilled from each order's earliest action.
--   - The database owns all of these. medication_orders_before_insert stamps
--     them on every new row: the prescriber is auth.uid(), and the status is
--     notRequired for stat, emergency and one-time orders, blood products,
--     and orders written by someone who verifies orders themselves; pending
--     otherwise. A regimen change is a new row, so it is checked again.
--     medication_orders_guard_verification keeps them unchanged on any update
--     that does not come through verify_medication_order, so an ordinary save
--     from a stale client cannot undo a pharmacist's check.
--   - verify_medication_order(order, 'verified' | 'queried', note) records
--     the check on a live order, logs a VERIFY or QUERY action on the order,
--     and sends a query to the prescriber. A query needs a note.
--   - A soft gate: nothing here stops a dose being given. Existing rows are
--     notRequired, so the pharmacy starts from today's orders.

-- ---------------------------------------------------------------------------
-- 1. Permission
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['verify_medication_order']) as code
),
updated_at = now()
where id in ('pharmacist', 'admin');

-- ---------------------------------------------------------------------------
-- 2. Action types for the order's log. Not used in this transaction.
-- ---------------------------------------------------------------------------
alter type public.medication_order_action_type add value if not exists 'verify';
alter type public.medication_order_action_type add value if not exists 'query';

-- ---------------------------------------------------------------------------
-- 3. Columns. Added with notRequired so existing rows need no check, then
--    defaulted to pending for new ones (the insert trigger sets it anyway).
-- ---------------------------------------------------------------------------
alter table public.medication_orders
  add column if not exists verification_status text not null default 'notRequired',
  add column if not exists verified_by         text,
  add column if not exists verified_by_id      uuid,
  add column if not exists verified_at         timestamptz,
  add column if not exists verification_note   text,
  add column if not exists prescribed_by_id    uuid;

alter table public.medication_orders
  alter column verification_status set default 'pending';

alter table public.medication_orders
  drop constraint if exists medication_orders_verification_status_check;
alter table public.medication_orders
  add constraint medication_orders_verification_status_check
  check (verification_status in ('pending', 'verified', 'queried', 'notRequired'));

comment on column public.medication_orders.verification_status is
  'The pharmacy''s check: pending, verified, queried or notRequired. Set only by triggers and verify_medication_order.';
comment on column public.medication_orders.prescribed_by_id is
  'Who wrote the order (auth.uid() at insert). Receives pharmacy queries.';

create index if not exists medication_orders_verification_pending_idx
  on public.medication_orders (verification_status)
  where verification_status in ('pending', 'queried');

-- Backfill the prescriber from each order's earliest action that names a
-- user.
update public.medication_orders o
   set prescribed_by_id = a.uid
  from (
    select distinct on (medication_order_id)
           medication_order_id, public.try_uuid(performed_by_id) as uid
      from public.medication_order_actions
     where public.try_uuid(performed_by_id) is not null
     order by medication_order_id, performed_at
  ) a
 where a.medication_order_id = o.id
   and o.prescribed_by_id is null;

-- ---------------------------------------------------------------------------
-- 4. New orders: stamp the prescriber and the starting status.
-- ---------------------------------------------------------------------------
create or replace function public.medication_orders_before_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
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
    -- Someone who verifies orders has checked their own. By role, not
    -- has_permission(), which admits admins to everything.
    when exists (
      select 1
        from public.profiles p
        join public.roles r on r.id = p.role
       where p.id = auth.uid()
         and 'verify_medication_order' = any (r.permissions)
    ) then 'notRequired'
    else 'pending'
  end;
  return new;
end;
$$;

drop trigger if exists medication_orders_before_insert on public.medication_orders;
create trigger medication_orders_before_insert
  before insert on public.medication_orders
  for each row
  execute function public.medication_orders_before_insert();

-- ---------------------------------------------------------------------------
-- 5. Updates: only verify_medication_order changes the check.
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
  return new;
end;
$$;

drop trigger if exists medication_orders_guard_verification on public.medication_orders;
create trigger medication_orders_guard_verification
  before update on public.medication_orders
  for each row
  execute function public.medication_orders_guard_verification();

-- ---------------------------------------------------------------------------
-- 6. The pharmacist's check.
-- ---------------------------------------------------------------------------
create or replace function public.verify_medication_order(
  p_order_id uuid,
  p_status   text,
  p_note     text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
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
$$;

comment on function public.verify_medication_order is
  'The pharmacist''s check of a live order: verified, or queried with a note that goes to the prescriber.';

grant execute on function public.verify_medication_order(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 7. New prescriptions now go to whoever verifies them (was
--    access_pharmacy_portal in 20260912000000). Otherwise unchanged.
-- ---------------------------------------------------------------------------
create or replace function public.notify_pharmacy_on_medication_order()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient  text;
  v_severity text;
  v_title    text;
begin
  if new.status not in ('active', 'onHold') then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status <> 'draft' then
    return new;
  end if;
  if coalesce(new.therapy_category, 'medication') = 'bloodProduct' then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  v_patient := coalesce(v_patient, 'a patient');

  v_severity := case
    when new.priority::text in ('stat', 'emergency', 'urgent')
      or new.schedule ->> 'kind' = 'oneTime' then 'warning'
    else 'info'
  end;

  v_title := case when new.parent_order_id is null
                  then 'New prescription: '
                  else 'Changed prescription: '
             end || new.medication_name;

  perform public.notify_users(
    p_recipients    => public.users_with_permission('verify_medication_order'),
    p_category      => 'pharmacy_order',
    p_severity      => v_severity,
    p_title         => v_title,
    p_body          => 'For ' || v_patient || ' - '
                       || trim(coalesce(new.dose, '') || ' ' || coalesce(new.unit, ''))
                       || ' ' || coalesce(new.route, '') || ', '
                       || new.priority::text || ' priority.',
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'medication_orders',
    p_source_id     => new.id,
    p_action_route  => '/pharmacy-portal'
  );
  return new;
end;
$$;

comment on function public.notify_pharmacy_on_medication_order is
  'Tells the pharmacy (verify_medication_order) about each prescription as it goes live.';
