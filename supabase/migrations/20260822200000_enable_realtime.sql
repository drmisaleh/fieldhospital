-- Phase 4 fix-forward: enable Realtime (postgres_changes) on every table
-- SupabaseDatabaseService subscribes to via `.stream(primaryKey: [...])`.
--
-- Discovered by actually running the app in a browser against the live
-- project (not something flutter analyze/flutter test could ever catch):
-- every stream subscription errored immediately on connect
-- (SupabaseStreamBuilder -> RealtimeChannel -> addError, 13 times on the
-- unauthenticated login screen alone). Root cause: Supabase's Realtime only
-- broadcasts postgres_changes for tables explicitly added to the
-- `supabase_realtime` publication — a table existing with RLS policies is
-- not sufficient on its own, and none of the Phase 1 migrations added any
-- table to that publication.
alter publication supabase_realtime add table
  public.patients,
  public.encounters,
  public.clinical_entries,
  public.vitals,
  public.wards,
  public.operation_theaters,
  public.anthropometrics,
  public.outpatient_clinics,
  public.diagnoses,
  public.plans,
  public.medication_orders,
  public.medication_administration,
  public.medication_occurrences,
  public.medication_order_actions,
  public.actions,
  public.fluid_records,
  public.profiles;
