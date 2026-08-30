-- Migration: Add 'add' and 'holdOverride' to medication_order_action_type enum
-- Description: Unifies initial prescription creation under 'add' across all medication types
--              while reserving 'start' specifically for bedside continuous infusion starts.

ALTER TYPE public.medication_order_action_type ADD VALUE IF NOT EXISTS 'add';
ALTER TYPE public.medication_order_action_type ADD VALUE IF NOT EXISTS 'holdOverride';

COMMENT ON TYPE public.medication_order_action_type IS
'Medication lifecycle action types: add (initial prescription), start (infusion start), adjust, hold, resume, stop, autoComplete, prnOverride, holdOverride';
