-- Migration: 20261011100000_every_order_is_acknowledged.sql
-- Description: Nursing acknowledges every new order, not only a standing one.
--
-- Only a nursing instruction was acknowledged - as a status - so a STAT lab
-- or a chest drain ordered on the ward round had no "seen by nursing" at
-- all: the doctor could not tell whether anyone had read it, and nothing
-- told the nurse it was new.
--
--   - actions gains acknowledged_at, acknowledged_by and
--     acknowledged_by_name: who in nursing first saw the order. Columns, not
--     details, because the lab and imaging forms rewrite details whole.
--   - acknowledge_orders stamps them, for whoever carries out nursing care
--     (nursing_care_plans). It also moves a nursing instruction from ordered
--     to acknowledged, which is what acknowledging one always did.
--   - A nurse who acts on an order has seen it: any change a
--     nursing_care_plans holder makes to an order unacknowledged till then -
--     drawing its specimen, performing it - stamps it as well. An order a
--     nurse writes is theirs, acknowledged as it is written. Nobody else
--     writes the columns.
--   - Orders written before this are not asked about. They are stamped with
--     their own created_at and nobody's name, so nobody is recorded as having
--     read what nobody was asked to - as results were (20261004100000).

-- ---------------------------------------------------------------------------
-- 1. The columns, and the orders already written
--
-- Only on the first run: afterwards an order without an acknowledgement is
-- one written since, waiting for nursing. Without actions_touch_updated_at,
-- so no finished order jumps to the top of the Completed list.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'actions'
       and column_name = 'acknowledged_at'
  ) then
    alter table public.actions
      add column acknowledged_at      timestamptz,
      add column acknowledged_by      uuid references public.profiles (id),
      add column acknowledged_by_name text;

    alter table public.actions disable trigger actions_touch_updated_at;
    update public.actions set acknowledged_at = created_at;
    alter table public.actions enable trigger actions_touch_updated_at;
  end if;
end;
$$;

comment on column public.actions.acknowledged_at is
  'When nursing first saw the order. Set with no acknowledged_by for orders '
  'written before acknowledgement began (20261011100000).';

-- ---------------------------------------------------------------------------
-- 2. Acknowledging
-- ---------------------------------------------------------------------------
create or replace function public.acknowledge_orders(p_action_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name  text;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to acknowledge an order.' using errcode = '42501';
  end if;
  if not public.has_permission('nursing_care_plans') then
    raise exception 'Acknowledging an order is for whoever carries out nursing care.'
      using errcode = '42501';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.acknowledging_orders', 'on', true);
  -- The first acknowledgement stands. One written before acknowledgement
  -- began is replaced by a real one.
  update public.actions a
     set acknowledged_at      = case when a.acknowledged_by is null then now() else a.acknowledged_at end,
         acknowledged_by_name = case when a.acknowledged_by is null then coalesce(v_name, 'Staff')
                                     else a.acknowledged_by_name end,
         acknowledged_by      = coalesce(a.acknowledged_by, auth.uid()),
         status               = case when a.category::text = 'nursingInstruction'
                                      and lower(a.status) = 'ordered'
                                     then 'acknowledged' else a.status end
   where a.id = any (p_action_ids)
     and (a.acknowledged_by is null
          or (a.category::text = 'nursingInstruction' and lower(a.status) = 'ordered'));
  get diagnostics v_count = row_count;
  perform set_config('app.acknowledging_orders', '', true);
  return v_count;
end;
$$;

comment on function public.acknowledge_orders(uuid[]) is
  'Records that the signed-in nurse has seen these orders. Returns how many '
  'were acknowledged now.';

revoke execute on function public.acknowledge_orders(uuid[]) from public, anon;
grant execute on function public.acknowledge_orders(uuid[]) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Written by acknowledge_orders, or by a nurse acting on the order
-- ---------------------------------------------------------------------------
create or replace function public.guard_order_acknowledgement()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Migrations, seeds and the service role write what they write.
  if auth.uid() is null then
    return new;
  end if;
  if coalesce(current_setting('app.acknowledging_orders', true), '') = 'on' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    -- A nurse's own order is acknowledged as written; anyone else's waits.
    if public.has_permission('nursing_care_plans') then
      new.acknowledged_at := now();
      new.acknowledged_by := auth.uid();
      select coalesce(name, 'Staff') into new.acknowledged_by_name
        from public.profiles where id = auth.uid();
    else
      new.acknowledged_at := null;
      new.acknowledged_by := null;
      new.acknowledged_by_name := null;
    end if;
    return new;
  end if;

  if (new.acknowledged_at, new.acknowledged_by, new.acknowledged_by_name)
       is distinct from (old.acknowledged_at, old.acknowledged_by, old.acknowledged_by_name) then
    raise exception 'An order is acknowledged through acknowledge_orders, not by writing it.'
      using errcode = '42501';
  end if;

  -- A nurse who acts on an order has seen it.
  if old.acknowledged_at is null and public.has_permission('nursing_care_plans') then
    new.acknowledged_at := now();
    new.acknowledged_by := auth.uid();
    select coalesce(name, 'Staff') into new.acknowledged_by_name
      from public.profiles where id = auth.uid();
  end if;
  return new;
end;
$$;

comment on function public.guard_order_acknowledgement() is
  'Keeps an order''s acknowledgement to acknowledge_orders, and stamps it when '
  'a nurse writes or acts on the order.';

drop trigger if exists actions_guard_acknowledgement on public.actions;
create trigger actions_guard_acknowledgement
  before insert or update on public.actions
  for each row execute function public.guard_order_acknowledgement();
