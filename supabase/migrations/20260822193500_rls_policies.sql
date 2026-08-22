-- Phase 1 schema design: Row Level Security.
--
-- IMPORTANT FINDING, not a silent port: firestore.rules only actually covers
-- 6 of the app's real collections (users, patients, a `patients/{id}/encounters`
-- *subcollection* path that doesn't match the app's real top-level `encounters`
-- collection with a patientId field, `lab_requests` — misspelled relative to
-- the real `laboratory_requests` — radiology_requests, audit_logs). Under
-- Firestore's default-deny semantics, the other 21+ collections (wards,
-- vitals, diagnoses, plans, medication_*, surgery_requests, etc.) would have
-- ZERO client access if these rules were strictly enforced, which the app
-- obviously doesn't experience — so this file is either stale, aspirational,
-- or not what's actually deployed. Rather than port it literally, this
-- migration designs a complete, consistent policy set across all tables,
-- generalizing the one clear pattern the rules file does express: everyone
-- authenticated can read; admin/doctor have broad write access; nurse and
-- tech (xrayTech/labTech) get write access scoped to their operational area;
-- delete is admin-only everywhere. Confirm this role model with the team
-- before relying on it — it is inferred, not transcribed.

-- ---------------------------------------------------------------------------
-- Helper: current user's role, bypassing RLS on profiles to avoid recursive
-- policy evaluation (a policy on profiles that queries profiles would
-- otherwise need to evaluate itself).
-- ---------------------------------------------------------------------------
create or replace function public.current_role()
returns public.user_role
language sql
stable
security definer
set search_path = public
as $$
  select role from public.profiles where id = auth.uid()
$$;

create or replace function public.is_admin() returns boolean language sql stable as
  $$ select public.current_role() = 'admin' $$;
create or replace function public.is_doctor() returns boolean language sql stable as
  $$ select public.current_role() = 'doctor' $$;
create or replace function public.is_nurse() returns boolean language sql stable as
  $$ select public.current_role() = 'nurse' $$;
create or replace function public.is_tech() returns boolean language sql stable as
  $$ select public.current_role() in ('xrayTech', 'labTech') $$;
create or replace function public.is_clinician() returns boolean language sql stable as
  $$ select public.current_role() in ('admin', 'doctor') $$;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;

create policy profiles_select on public.profiles
  for select using (auth.uid() is not null);

-- Admin can create any profile. A user can create their own profile but
-- cannot self-grant admin (mirrors firestore.rules' self-registration guard).
create policy profiles_insert on public.profiles
  for insert with check (
    public.is_admin() or (auth.uid() = id and role <> 'admin')
  );

-- Admin can update any profile. A user can update their own profile but the
-- `role` column may only be changed by an admin — enforced by comparing
-- against the existing row in a BEFORE trigger, since a plain WITH CHECK
-- cannot see the pre-update value.
create policy profiles_update on public.profiles
  for update using (public.is_admin() or auth.uid() = id);

create or replace function public.prevent_self_role_change()
returns trigger language plpgsql as $$
begin
  if not public.is_admin() and new.role <> old.role then
    raise exception 'Only an admin can change a profile role';
  end if;
  return new;
end;
$$;

create trigger profiles_prevent_self_role_change
  before update on public.profiles
  for each row execute function public.prevent_self_role_change();

create policy profiles_delete on public.profiles
  for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- Reference/logistics tables: wards, operation_theaters, outpatient_clinics.
-- No Firestore rule coverage existed for these at all; treating them as
-- admin-managed reference data (consistent with them being setup/config
-- screens, not day-to-day clinical documentation).
-- ---------------------------------------------------------------------------
alter table public.wards enable row level security;
alter table public.operation_theaters enable row level security;
alter table public.outpatient_clinics enable row level security;

create policy wards_select on public.wards for select using (auth.uid() is not null);
create policy wards_write on public.wards for all
  using (public.is_admin()) with check (public.is_admin());

create policy ot_select on public.operation_theaters for select using (auth.uid() is not null);
create policy ot_write on public.operation_theaters for all
  using (public.is_admin()) with check (public.is_admin());

create policy clinics_select on public.outpatient_clinics for select using (auth.uid() is not null);
create policy clinics_write on public.outpatient_clinics for all
  using (public.is_admin()) with check (public.is_admin());

-- ---------------------------------------------------------------------------
-- patients
-- ---------------------------------------------------------------------------
alter table public.patients enable row level security;

create policy patients_select on public.patients for select using (auth.uid() is not null);

create policy patients_insert on public.patients for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);

create policy patients_update on public.patients for update using (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);

create policy patients_delete on public.patients for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- encounters
-- ---------------------------------------------------------------------------
-- NOTE: firestore.rules restricted nurse writes to encounter "type" values
-- ('OPDVisit', 'ERVisit', 'Vitals', 'InpatientStay') that don't match the
-- real ServiceType enum (opd/er/admission) used by ClinicalService.toMap()
-- today — i.e. that sub-rule could never have matched a real write. Nurses
-- are given full write access here instead, matching how the app's actual
-- workflow uses this table (OPD/ER/admission are all core nursing
-- workflow, not a doctor-only action).
alter table public.encounters enable row level security;

create policy encounters_select on public.encounters for select using (auth.uid() is not null);

create policy encounters_insert on public.encounters for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);

create policy encounters_update on public.encounters for update using (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);

create policy encounters_delete on public.encounters for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- Clinical measurement tables: vitals, anthropometrics, fluid_records.
-- Nursing-scoped clinical documentation.
-- ---------------------------------------------------------------------------
alter table public.vitals enable row level security;
alter table public.anthropometrics enable row level security;
alter table public.fluid_records enable row level security;

create policy vitals_select on public.vitals for select using (auth.uid() is not null);
create policy vitals_insert on public.vitals for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy vitals_update on public.vitals for update using (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy vitals_delete on public.vitals for delete using (public.is_admin());

create policy anthro_select on public.anthropometrics for select using (auth.uid() is not null);
create policy anthro_insert on public.anthropometrics for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy anthro_update on public.anthropometrics for update using (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy anthro_delete on public.anthropometrics for delete using (public.is_admin());

create policy fluid_select on public.fluid_records for select using (auth.uid() is not null);
create policy fluid_insert on public.fluid_records for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy fluid_update on public.fluid_records for update using (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy fluid_delete on public.fluid_records for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- clinical_entries — broad clinical documentation privilege
-- ---------------------------------------------------------------------------
alter table public.clinical_entries enable row level security;

create policy clinical_entries_select on public.clinical_entries for select using (auth.uid() is not null);
create policy clinical_entries_insert on public.clinical_entries for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy clinical_entries_update on public.clinical_entries for update using (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy clinical_entries_delete on public.clinical_entries for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- diagnoses, plans — clinician authorship (admin/doctor)
-- ---------------------------------------------------------------------------
alter table public.diagnoses enable row level security;
alter table public.plans enable row level security;

create policy diagnoses_select on public.diagnoses for select using (auth.uid() is not null);
create policy diagnoses_insert on public.diagnoses for insert with check (public.is_clinician());
create policy diagnoses_update on public.diagnoses for update using (public.is_clinician());
create policy diagnoses_delete on public.diagnoses for delete using (public.is_admin());

create policy plans_select on public.plans for select using (auth.uid() is not null);
create policy plans_insert on public.plans for insert with check (public.is_clinician());
create policy plans_update on public.plans for update using (public.is_clinician());
create policy plans_delete on public.plans for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- medication_orders — prescribing is a clinician act (admin/doctor)
-- ---------------------------------------------------------------------------
alter table public.medication_orders enable row level security;

create policy med_orders_select on public.medication_orders for select using (auth.uid() is not null);
create policy med_orders_insert on public.medication_orders for insert with check (public.is_clinician());
create policy med_orders_update on public.medication_orders for update using (public.is_clinician());
create policy med_orders_delete on public.medication_orders for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- medication_administration, medication_occurrences — MAR is nursing work
-- ---------------------------------------------------------------------------
alter table public.medication_administration enable row level security;
alter table public.medication_occurrences enable row level security;

create policy med_admin_select on public.medication_administration for select using (auth.uid() is not null);
create policy med_admin_insert on public.medication_administration for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy med_admin_update on public.medication_administration for update using (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy med_admin_delete on public.medication_administration for delete using (public.is_admin());

create policy med_occ_select on public.medication_occurrences for select using (auth.uid() is not null);
create policy med_occ_insert on public.medication_occurrences for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy med_occ_update on public.medication_occurrences for update using (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy med_occ_delete on public.medication_occurrences for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- medication_order_actions — audit log; whoever performs the lifecycle
-- action can insert, but not edit/delete their own audit entries (only
-- admin can, e.g. to correct a mistaken log).
-- ---------------------------------------------------------------------------
alter table public.medication_order_actions enable row level security;

create policy med_order_actions_select on public.medication_order_actions for select using (auth.uid() is not null);
create policy med_order_actions_insert on public.medication_order_actions for insert with check (
  public.is_admin() or public.is_doctor() or public.is_nurse()
);
create policy med_order_actions_update on public.medication_order_actions for update using (public.is_admin());
create policy med_order_actions_delete on public.medication_order_actions for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- actions — category-aware write access:
--   admin/doctor: any category
--   nurse: nursing-scoped categories
--   tech (xrayTech/labTech): diagnostic categories
--   everything else (consultation/procedure/surgery/referral/disposition):
--     clinician-only, higher-acuity decisions
-- ---------------------------------------------------------------------------
alter table public.actions enable row level security;

create policy actions_select on public.actions for select using (auth.uid() is not null);

create policy actions_insert on public.actions for insert with check (
  public.is_clinician()
  or (public.is_nurse() and category in ('bedsideIntervention', 'monitoring', 'nursingInstruction', 'followUp'))
  or (public.is_tech() and category in ('laboratory', 'radiology'))
);

create policy actions_update on public.actions for update using (
  public.is_clinician()
  or (public.is_nurse() and category in ('bedsideIntervention', 'monitoring', 'nursingInstruction', 'followUp'))
  or (public.is_tech() and category in ('laboratory', 'radiology'))
);

create policy actions_delete on public.actions for delete using (public.is_admin());
