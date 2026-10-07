-- A lab, an imaging study, a procedure or a consult withdrawn before it was
-- done is cancelled, not discontinued.
--
-- The chart's Cancel (c1ff065) went through discontinue_order, so a CT
-- nobody did was stored as 'discontinued' - the word for a medication that
-- ran and was stopped - and the radiology portal and the lab bench, which
-- only know "completed or not", went on listing it as work to do.
--
--   1. cancel_order(p_action_id, p_reason): for whoever may place orders,
--      with a reason, on one of those four kinds that has no result yet.
--      Writes 'cancelled', keeps the reason on its history
--      (app.status_reason) and in its details (cancelReason, cancelledAt,
--      cancelledBy, cancelledById).
--   2. keep_order_details keeps those keys, as it keeps discontinueReason,
--      so a client writing details back cannot drop them.
--   3. A cancelled lab, study, procedure or consult stays cancelled: the
--      radiology form wrote 'completed' over whatever status it found, so
--      a report could be filed on a study nobody was to do.
--
-- discontinue_order stays as it was: Discontinue on a standing order, and
-- replace_order's "replaced by" when an order is modified. Orders already
-- withdrawn as 'discontinued' are left as they are; the app reads a
-- discontinued lab, study, procedure or consult as withdrawn.

-- ---------------------------------------------------------------------------
-- 1. Cancel
-- ---------------------------------------------------------------------------
create or replace function public.cancel_order(p_action_id uuid, p_reason text)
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
    raise exception 'Sign in to cancel an order.' using errcode = '42501';
  end if;
  if not public.has_permission('create_clinical_plan') then
    raise exception 'Cancelling an order is for whoever may place orders.'
      using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'An order is cancelled with a reason.' using errcode = 'P0001';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category::text not in ('laboratory', 'radiology', 'procedure', 'consultation') then
    raise exception 'Only a lab, an imaging study, a procedure or a consult is cancelled; other orders are discontinued.'
      using errcode = '22023';
  end if;
  if lower(v_action.status) in (
    'completed', 'reviewed', 'discontinued', 'executed', 'seen',
    'performed', 'reported', 'cancelled'
  ) then
    raise exception 'This order is already closed.' using errcode = 'P0001';
  end if;
  if (v_action.details ->> 'completedAt') is not null
     or exists (select 1 from public.lab_results r where r.action_id = v_action.id) then
    raise exception 'This order has a result; it can no longer be cancelled.'
      using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.status_reason', v_reason, true);
  update public.actions
     set status  = 'cancelled',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'cancelReason', v_reason,
           'cancelledAt', date_trunc('milliseconds', now()),
           'cancelledBy', coalesce(v_name, 'Staff'),
           'cancelledById', auth.uid()
         )
   where id = v_action.id;
  perform set_config('app.status_reason', '', true);
end;
$$;

comment on function public.cancel_order(uuid, text) is
  'Withdraws a lab, imaging study, procedure or consult not yet done, with a reason, for whoever may place orders.';

revoke execute on function public.cancel_order(uuid, text) from public, anon;
grant execute on function public.cancel_order(uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. The cancel keys are kept like the discontinue ones
-- ---------------------------------------------------------------------------
create or replace function public.keep_order_details()
returns trigger
language plpgsql
set search_path to 'public'
as $$
declare
  v_key text;
begin
  foreach v_key in array array[
    'orderMode', 'readBack', 'enteredBy', 'enteredById',
    'cosignedAt', 'cosignedBy', 'cosignedById',
    'discontinueReason', 'discontinuedAt', 'discontinuedBy', 'discontinuedById',
    'replacesId', 'replacedById',
    'releaseStatus', 'holdUntil', 'releasedAt', 'releasedBy', 'releasedById',
    'dueFrom',
    'protocol',
    -- Added (20261127100000).
    'releaseOn',
    -- Added (20261214200000).
    'cancelReason', 'cancelledAt', 'cancelledBy', 'cancelledById'
  ] loop
    if coalesce(old.details, '{}'::jsonb) ? v_key
       and not coalesce(new.details, '{}'::jsonb) ? v_key then
      new.details := coalesce(new.details, '{}'::jsonb)
                     || jsonb_build_object(v_key, old.details -> v_key);
    end if;
  end loop;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Cancelled is final
-- ---------------------------------------------------------------------------
create or replace function public.guard_cancelled_order()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if lower(old.status) = 'cancelled'
     and old.category::text in ('laboratory', 'radiology', 'procedure', 'consultation')
     and lower(new.status) is distinct from 'cancelled' then
    raise exception 'This order was cancelled; place a new one.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

comment on function public.guard_cancelled_order() is
  'A cancelled lab, imaging study, procedure or consult is not taken up again.';

drop trigger if exists actions_guard_cancelled_order on public.actions;
create trigger actions_guard_cancelled_order
  before update of status on public.actions
  for each row execute function public.guard_cancelled_order();
