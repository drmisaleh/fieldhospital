-- Migration: Add plan_id and plan_title to medication_order_actions
-- Records which clinical plan performed each order status change/creation, so an
-- order's audit trail shows when a different plan than the one that created it
-- later modified it (avoids scattered, hard-to-trace cross-plan edits).

alter table if exists public.medication_order_actions
  add column if not exists plan_id uuid references public.plans (id),
  add column if not exists plan_title text;

create index if not exists medication_order_actions_plan_id_idx
  on public.medication_order_actions (plan_id);
