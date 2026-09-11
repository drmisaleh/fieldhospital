-- Migration: 20260911140000_replace_discharge_plan_with_disposition_plan.sql
-- Description: Replaces 'dischargePlan' with 'dispositionPlan' in the plan_type enum.
--              In PostgreSQL, RENAME VALUE renames the label directly without hitting
--              SQLSTATE 55P04 (unsafe use of new enum value in the same transaction)
--              and automatically migrates all existing rows in public.plans.

ALTER TYPE public.plan_type RENAME VALUE 'dischargePlan' TO 'dispositionPlan';
