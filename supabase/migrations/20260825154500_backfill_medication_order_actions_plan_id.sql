-- Migration: Backfill plan_id and plan_title on legacy medication_order_actions
-- Records which clinical plan performed each order status change/creation, so an
-- order's audit trail shows when a different plan than the one that created it
-- later modified it (avoids scattered, hard-to-trace cross-plan edits).

-- 1. Backfill START actions from their medication_orders.plan_id
update public.medication_order_actions moa
set plan_id = mo.plan_id
from public.medication_orders mo
where moa.medication_order_id = mo.id
  and moa.plan_id is null
  and mo.plan_id is not null;

-- 2. Backfill plan_title from public.plans where plan_id is set but plan_title is null
update public.medication_order_actions moa
set plan_title = p.title
from public.plans p
where moa.plan_id = p.id
  and moa.plan_title is null;
