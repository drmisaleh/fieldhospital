-- Migration: 20261008100000_standing_orders_stay_until_discontinued.sql
-- Description: A nursing instruction or a monitoring order stays in force
--              until whoever may place orders discontinues it.
--
-- Both used to be closed by a nurse's "Mark done" (or "Done"), which put an
-- instruction meant for every shift - "Keep nil by mouth", "Neuro obs
-- hourly" - among the completed orders, where the next nurse did not look.
-- The app now offers a nurse only Acknowledge, which leaves the order in
-- progress, and whoever may place orders Discontinue.
--
-- actions_update lets nursing_care_plans write these rows, as acknowledging
-- needs, so it would let a nurse close one too - from an older app still
-- offering "Mark done", or anywhere else. This refuses that: an order that
-- is or was a standing order is closed only by someone holding
-- create_clinical_plan. Reopening one, or acknowledging it, is untouched.
--
-- Orders already closed are left as they are.

create or replace function public.guard_standing_order()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Migrations and the service role.
  if auth.uid() is null then
    return new;
  end if;
  -- Changing its category is not a way out of this.
  if old.category::text not in ('nursingInstruction', 'monitoring')
     and new.category::text not in ('nursingInstruction', 'monitoring') then
    return new;
  end if;
  if lower(new.status) = lower(old.status) then
    return new;
  end if;
  -- The statuses ClinicalAction.isCompleted counts as done, and cancelled.
  if lower(new.status) not in (
    'completed', 'reviewed', 'discontinued', 'executed', 'seen',
    'performed', 'reported', 'cancelled'
  ) then
    return new;
  end if;
  if public.has_permission('create_clinical_plan') then
    return new;
  end if;
  raise exception 'A standing order stays in force until whoever may place orders discontinues it.'
    using errcode = '42501';
end;
$$;

comment on function public.guard_standing_order() is
  'Refuses closing a nursing instruction or monitoring order to anyone '
  'without create_clinical_plan: it stays in force until discontinued.';

drop trigger if exists actions_guard_standing_order on public.actions;
create trigger actions_guard_standing_order
  before update of status, category on public.actions
  for each row execute function public.guard_standing_order();
