-- Migration: 20261015100000_existing_standing_orders_are_due_from_now.sql
-- Description: Standing orders written before due times were kept are due
--              from now, not from when they were written.
--
-- A standing order never recorded as done is due from when it was ordered
-- (20261010100000). For one written before anything was recorded - neuro
-- obs ordered last week, carried out every hour since - that made it
-- "overdue by 6d" the day the app began keeping due times, and every such
-- order on the ward went red at once. (The user's choice, 2026-09-29.)
--
--   - Each standing order still open when this first runs is stamped
--     details.dueFrom = now: the app counts from there until it is next
--     recorded done. Nothing is recorded as done that was not.
--   - Only on the first run, so an order written since is never stamped.
--     standing_order_due_times_began() is created then, and returns when.
--   - Without actions_touch_updated_at, so no order jumps to the top of the
--     Completed list, and an order held for theatre is left to its release.

do $$
declare
  v_began timestamptz := date_trunc('milliseconds', now());
begin
  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = 'standing_order_due_times_began'
  ) then
    return;
  end if;

  alter table public.actions disable trigger actions_touch_updated_at;
  update public.actions
     set details = coalesce(details, '{}'::jsonb) || jsonb_build_object('dueFrom', v_began)
   where category::text in ('nursingInstruction', 'monitoring')
     and lower(status) not in (
       'completed', 'reviewed', 'discontinued', 'executed', 'seen',
       'performed', 'reported', 'cancelled', 'held'
     );
  alter table public.actions enable trigger actions_touch_updated_at;

  execute format(
    'create function public.standing_order_due_times_began() returns timestamptz '
    'language sql immutable set search_path = public as $f$ select %L::timestamptz $f$',
    v_began
  );
end;
$$;

comment on function public.standing_order_due_times_began() is
  'When standing orders began to be due from their last recorded check '
  '(20261015100000). Orders open then are due from this moment.';

revoke execute on function public.standing_order_due_times_began() from public, anon;
grant execute on function public.standing_order_due_times_began() to authenticated, service_role;
