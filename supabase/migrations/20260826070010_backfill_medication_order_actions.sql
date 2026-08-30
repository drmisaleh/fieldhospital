-- Migration: Backfill historical initial order actions to 'add'
-- Description: Runs in separate transaction after enum value 'add' is committed.

UPDATE public.medication_order_actions
SET action_type = 'add'
WHERE action_type = 'start'
  AND (
    reason ILIKE '%initial prescription%'
    OR reason ILIKE '%order created%'
    OR reason ILIKE '%staged in plan%'
    OR notes ILIKE '%initial prescription%'
  );
