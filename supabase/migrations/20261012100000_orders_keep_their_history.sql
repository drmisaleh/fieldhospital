-- Migration: 20261012100000_orders_keep_their_history.sql
-- Description: Every change to an order is recorded - who, when, from what
--              to what - and an order is discontinued with a reason.
--
-- An order kept only where it stood now and when it last changed. Who marked
-- the chest drain performed, who stopped the neuro obs and why, when the
-- consult was seen: none of it was kept, so the question asked after an
-- incident had no answer in the record.
--
--   - action_events holds one row per event on an order: ordered, each
--     status change (from, to), acknowledged by nursing, result reviewed.
--     Written by a trigger on actions, whatever made the change - the app,
--     a server function, an older client - and never changed or deleted.
--   - discontinue_order stops an order with a reason, which is kept on its
--     event and in the order's details (discontinueReason). For whoever may
--     place orders, as stopping a standing order is (20261008100000).
--   - Orders written before this have no events. The app rebuilds what it
--     can of theirs from the times already on the order.

-- ---------------------------------------------------------------------------
-- 1. The record
-- ---------------------------------------------------------------------------
create table if not exists public.action_events (
  id            uuid primary key default gen_random_uuid(),
  action_id     uuid not null references public.actions (id) on delete cascade,
  encounter_id  uuid not null references public.encounters (id) on delete cascade,
  at            timestamptz not null default now(),
  kind          text not null check (kind in ('ordered', 'status', 'acknowledged', 'reviewed')),
  from_status   text,
  to_status     text,
  by            uuid references public.profiles (id),
  by_name       text,
  note          text
);

comment on table public.action_events is
  'Each event on an order: ordered, a status change, acknowledged, result '
  'reviewed. Written only by record_action_event.';

create index if not exists action_events_action_idx
  on public.action_events (action_id, at);

alter table public.action_events enable row level security;

drop policy if exists action_events_select on public.action_events;
create policy action_events_select on public.action_events
  for select using (public.is_active_user());

revoke insert, update, delete on public.action_events from anon, authenticated;
grant select on public.action_events to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Written as the order changes
-- ---------------------------------------------------------------------------
create or replace function public.record_action_event()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_by   uuid := auth.uid();
  v_name text;
begin
  if v_by is not null then
    select name into v_name from public.profiles where id = v_by;
  end if;

  if tg_op = 'INSERT' then
    v_by := coalesce(v_by, public.try_uuid(new.requested_by_id));
    if v_name is null and v_by is not null then
      select name into v_name from public.profiles where id = v_by;
    end if;
    insert into public.action_events (action_id, encounter_id, kind, to_status, by, by_name)
    values (new.id, new.encounter_id, 'ordered', new.status, v_by, v_name);
    return null;
  end if;

  if lower(new.status) is distinct from lower(old.status) then
    insert into public.action_events
      (action_id, encounter_id, kind, from_status, to_status, by, by_name, note)
    values
      (new.id, new.encounter_id, 'status', old.status, new.status, v_by, v_name,
       nullif(btrim(coalesce(current_setting('app.status_reason', true), '')), ''));
  end if;

  -- A real acknowledgement; one stamped on orders written before
  -- acknowledgement began names nobody, and is not an event.
  if new.acknowledged_by is not null and old.acknowledged_by is null then
    insert into public.action_events (action_id, encounter_id, at, kind, by, by_name)
    values (new.id, new.encounter_id, coalesce(new.acknowledged_at, now()), 'acknowledged',
            new.acknowledged_by, new.acknowledged_by_name);
  end if;

  if (new.details ->> 'resultReviewedAt') is not null
     and (new.details -> 'resultReviewedAt') is distinct from (old.details -> 'resultReviewedAt')
     and (new.details ->> 'resultReviewedById') is not null then
    insert into public.action_events (action_id, encounter_id, kind, by, by_name, note)
    values (new.id, new.encounter_id, 'reviewed',
            public.try_uuid(new.details ->> 'resultReviewedById'),
            new.details ->> 'resultReviewedBy',
            new.details ->> 'resultReviewCriticalResponse');
  end if;
  return null;
end;
$$;

comment on function public.record_action_event() is
  'Records each event on an order in action_events.';

revoke execute on function public.record_action_event() from public, anon;

drop trigger if exists actions_record_event on public.actions;
create trigger actions_record_event
  after insert or update on public.actions
  for each row execute function public.record_action_event();

-- ---------------------------------------------------------------------------
-- 3. Discontinuing, with a reason
-- ---------------------------------------------------------------------------
create or replace function public.discontinue_order(p_action_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action public.actions;
  v_reason text := nullif(btrim(p_reason), '');
  v_name   text;
begin
  if auth.uid() is null then
    raise exception 'Sign in to discontinue an order.' using errcode = '42501';
  end if;
  if not public.has_permission('create_clinical_plan') then
    raise exception 'Discontinuing an order is for whoever may place orders.'
      using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'An order is discontinued with a reason.' using errcode = 'P0001';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category::text = 'disposition' then
    raise exception 'A disposition order is withdrawn from the Disposition tab.'
      using errcode = '22023';
  end if;
  if lower(v_action.status) in (
    'completed', 'reviewed', 'discontinued', 'executed', 'seen',
    'performed', 'reported', 'cancelled'
  ) then
    raise exception 'This order is already closed.' using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.status_reason', v_reason, true);
  update public.actions
     set status  = 'discontinued',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'discontinueReason', v_reason,
           'discontinuedAt', date_trunc('milliseconds', now()),
           'discontinuedBy', coalesce(v_name, 'Staff'),
           'discontinuedById', auth.uid()
         )
   where id = v_action.id;
  perform set_config('app.status_reason', '', true);
end;
$$;

comment on function public.discontinue_order(uuid, text) is
  'Stops an open order with a reason, for whoever may place orders.';

revoke execute on function public.discontinue_order(uuid, text) from public, anon;
grant execute on function public.discontinue_order(uuid, text) to authenticated, service_role;
