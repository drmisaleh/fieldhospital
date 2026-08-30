-- Migration: Unconditional backfill of medication order actions to 'add'
-- Description: Updates all initial medication prescription actions from 'start' to 'add',
--              leaving only explicit continuous infusion start logs (if any).

UPDATE public.medication_order_actions
SET action_type = 'add'
WHERE action_type = 'start'
  AND (reason IS NULL OR reason NOT ILIKE '%continuous infusion started%');
