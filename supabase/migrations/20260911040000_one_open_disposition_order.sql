-- Migration: 20260911040000_one_open_disposition_order.sql
-- Description: An encounter holds at most one open disposition order.
--
-- Nothing stopped a second disposition order being placed while the first
-- was still open - a plan's disposition section and a later discharge plan
-- could each add one - and the discharge dialog, the ER end-of-visit form and
-- the Disposition tab would each pick a different one. Now a disposition
-- order that is open (not executed, completed, cancelled or discontinued)
-- can only be added, or reopened, when the encounter has no other.
--
-- Enforced going forward only. Encounters that already hold more than one
-- open order keep them - cancelling clinical orders in a migration is not a
-- decision to make here - but cannot gain another until they are down to
-- none.
--
-- A trigger rather than a partial unique index for exactly that reason: the
-- index would have to be built over the existing rows, and would fail on the
-- first encounter that already has two.

create or replace function public.guard_one_open_disposition()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_closed constant text[] := array['executed', 'completed', 'cancelled', 'discontinued'];
begin
  if new.category <> 'disposition' or new.status = any(v_closed) then
    return new;
  end if;

  -- Moving between open statuses (ordered -> dispatched) is the same order,
  -- not a second one.
  if tg_op = 'UPDATE' and not (old.status = any(v_closed)) then
    return new;
  end if;

  -- Two orders placed at the same moment would each see no other open one;
  -- serialise per encounter so the second sees the first.
  perform pg_advisory_xact_lock(
    hashtextextended('open_disposition:' || new.encounter_id::text, 0)
  );

  if exists (
    select 1
      from public.actions
     where category = 'disposition'
       and encounter_id = new.encounter_id
       and id <> new.id
       and not (status = any(v_closed))
  ) then
    raise exception
      'This encounter already has an open disposition order. Carry it out or cancel it first.'
      using errcode = '23505';
  end if;

  return new;
end;
$$;

comment on function public.guard_one_open_disposition() is
  'Refuses a second open disposition order on an encounter.';

drop trigger if exists actions_one_open_disposition on public.actions;
create trigger actions_one_open_disposition
  before insert or update of status on public.actions
  for each row execute function public.guard_one_open_disposition();

do $$
begin
  if not exists (
    select 1 from pg_trigger
    where tgname = 'actions_one_open_disposition'
      and tgrelid = 'public.actions'::regclass
  ) then
    raise exception 'actions_one_open_disposition is missing after migration';
  end if;
end $$;
