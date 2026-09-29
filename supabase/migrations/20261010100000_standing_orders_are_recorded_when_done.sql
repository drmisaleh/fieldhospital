-- Migration: 20261010100000_standing_orders_are_recorded_when_done.sql
-- Description: Each time a standing order is carried out is recorded, so the
--              ward can see when it is next due and whether it is overdue.
--
-- A standing order (a nursing instruction or a monitoring order) stays in
-- progress until it is discontinued (20261008100000), which put it where the
-- next nurse looks - but "Neuro obs hourly" looked the same whether it was
-- last done ten minutes or six hours ago. Nothing recorded when it was done.
--
--   - standing_order_checks holds one row per time an order was carried out:
--     who, when, and an optional note. Append-only; nothing corrects or
--     deletes a row, as nothing un-does an observation.
--   - record_standing_order_check writes it, for anyone who may carry out
--     nursing care or place orders, on a standing order still in force. It
--     stamps who from the session, never from the caller.
--   - The app works out from the latest row (and, for a vital-signs
--     monitoring order, the latest vitals) when the order is next due, from
--     the order's frequency.

-- ---------------------------------------------------------------------------
-- 1. The record
-- ---------------------------------------------------------------------------
create table if not exists public.standing_order_checks (
  id            uuid primary key default gen_random_uuid(),
  action_id     uuid not null references public.actions (id) on delete cascade,
  patient_id    uuid not null references public.patients (id) on delete cascade,
  encounter_id  uuid not null references public.encounters (id) on delete cascade,
  done_at       timestamptz not null default now(),
  done_by       uuid references public.profiles (id),
  done_by_name  text,
  note          text,
  created_at    timestamptz not null default now()
);

comment on table public.standing_order_checks is
  'Each time a nursing instruction or monitoring order was carried out. '
  'Written only by record_standing_order_check.';

create index if not exists standing_order_checks_encounter_idx
  on public.standing_order_checks (encounter_id, done_at desc);
create index if not exists standing_order_checks_action_idx
  on public.standing_order_checks (action_id, done_at desc);

alter table public.standing_order_checks enable row level security;

-- Read as orders are read. No insert, update or delete policy: rows arrive
-- through record_standing_order_check alone, and are never changed.
drop policy if exists standing_order_checks_select on public.standing_order_checks;
create policy standing_order_checks_select on public.standing_order_checks
  for select using (public.is_active_user());

revoke insert, update, delete on public.standing_order_checks from anon, authenticated;
grant select on public.standing_order_checks to authenticated;

-- Live on the ward: a check recorded on one tablet moves the order on every
-- other.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'standing_order_checks'
     ) then
    alter publication supabase_realtime add table public.standing_order_checks;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Recording one
-- ---------------------------------------------------------------------------
create or replace function public.record_standing_order_check(
  p_action_id uuid,
  p_note      text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action public.actions;
  v_name   text;
  v_id     uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in to record a standing order.' using errcode = '42501';
  end if;
  if not (public.has_permission('nursing_care_plans')
          or public.has_permission('create_clinical_plan')) then
    raise exception 'Recording a standing order is for whoever carries out nursing care.'
      using errcode = '42501';
  end if;

  select * into v_action from public.actions where id = p_action_id;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category::text not in ('nursingInstruction', 'monitoring') then
    raise exception 'Only a nursing instruction or a monitoring order is recorded as done.'
      using errcode = '22023';
  end if;
  -- The statuses guard_standing_order counts as closing one.
  if lower(v_action.status) in (
    'completed', 'reviewed', 'discontinued', 'executed', 'seen',
    'performed', 'reported', 'cancelled'
  ) then
    raise exception 'This order is no longer in force.' using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  insert into public.standing_order_checks
    (action_id, patient_id, encounter_id, done_by, done_by_name, note)
  values
    (v_action.id, v_action.patient_id, v_action.encounter_id, auth.uid(),
     coalesce(v_name, 'Staff'), nullif(btrim(p_note), ''))
  returning id into v_id;
  return v_id;
end;
$$;

comment on function public.record_standing_order_check(uuid, text) is
  'Records that a nursing instruction or monitoring order in force was carried '
  'out now, by the signed-in user.';

revoke execute on function public.record_standing_order_check(uuid, text) from public, anon;
grant execute on function public.record_standing_order_check(uuid, text) to authenticated, service_role;
