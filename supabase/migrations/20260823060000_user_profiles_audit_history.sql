-- User Profiles Audit Trail
-- Adds history jsonb audit trail to profiles table for tracking modifications, role changes, activations, and deactivations.

alter table public.profiles 
  add column if not exists history jsonb not null default '[]'::jsonb;
