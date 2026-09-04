-- Migration: 20260904000000_dynamic_roles_and_permissions.sql
-- Description: Dynamic Roles & Permissions architecture replacing static user_role enum.

-- 1. Create dynamic roles table
create table if not exists public.roles (
  id text primary key,
  name text not null,
  description text,
  is_system boolean not null default false,
  permissions text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.roles is 'Dynamic staff roles and their granted permissions.';

-- 2. Seed initial system & operational roles
insert into public.roles (id, name, description, is_system, permissions) values
  ('admin', 'Administrator', 'Full system access and user/role administration', true, array[
    'create_encounter', 'edit_encounter', 'close_encounter', 'triage_patient',
    'record_vitals', 'record_anthropometrics', 'record_fluids', 'nursing_care_plans',
    'add_diagnosis', 'create_clinical_plan', 'enter_progress_note',
    'prescribe_medication', 'modify_medication_order', 'administer_medication', 'dispense_medication',
    'access_ot_portal', 'schedule_surgery', 'edit_surgical_checklist', 'edit_anesthesia_record', 'edit_operative_note', 'manage_pacu',
    'access_er_portal', 'access_opd_portal', 'access_inpatient_portal',
    'access_lab_portal', 'enter_lab_results', 'access_radiology_portal', 'upload_imaging',
    'manage_users', 'manage_roles', 'view_audit_logs', 'configure_facility', 'delete_records'
  ]),
  ('doctor', 'Medical Doctor', 'Clinical evaluation, diagnosis, prescribing, and ordering', true, array[
    'create_encounter', 'edit_encounter', 'close_encounter', 'triage_patient',
    'record_vitals', 'record_anthropometrics', 'record_fluids',
    'add_diagnosis', 'create_clinical_plan', 'enter_progress_note',
    'prescribe_medication', 'modify_medication_order', 'administer_medication',
    'access_er_portal', 'access_opd_portal', 'access_inpatient_portal', 'access_ot_portal',
    'schedule_surgery', 'edit_surgical_checklist', 'edit_operative_note', 'manage_pacu'
  ]),
  ('surgeon', 'Surgeon', 'Surgical procedures, operative notes, and OT management', false, array[
    'create_encounter', 'edit_encounter', 'close_encounter',
    'add_diagnosis', 'create_clinical_plan', 'enter_progress_note',
    'prescribe_medication', 'modify_medication_order',
    'access_ot_portal', 'access_inpatient_portal', 'schedule_surgery',
    'edit_surgical_checklist', 'edit_operative_note', 'manage_pacu'
  ]),
  ('anesthetist', 'Anesthesiologist / Anesthetist', 'Pre-op assessment, intra-op anesthesia monitoring, and PACU care', false, array[
    'create_encounter', 'edit_encounter',
    'record_vitals', 'record_fluids', 'enter_progress_note',
    'prescribe_medication', 'administer_medication',
    'access_ot_portal', 'edit_surgical_checklist', 'edit_anesthesia_record', 'manage_pacu'
  ]),
  ('nurse', 'Clinical Nurse', 'Vitals, bedside interventions, MAR medication administration, and intake', true, array[
    'create_encounter', 'edit_encounter', 'triage_patient',
    'record_vitals', 'record_anthropometrics', 'record_fluids', 'nursing_care_plans', 'enter_progress_note',
    'administer_medication',
    'access_er_portal', 'access_opd_portal', 'access_inpatient_portal', 'manage_pacu'
  ]),
  ('pharmacist', 'Pharmacist', 'Medication dispensing, pharmacy inventory, and verification', false, array[
    'dispense_medication', 'administer_medication', 'access_inpatient_portal'
  ]),
  ('labTech', 'Laboratory Technician', 'Lab queue, specimen management, and test results entry', true, array[
    'access_lab_portal', 'enter_lab_results'
  ]),
  ('xrayTech', 'Radiology Technician', 'Radiology queue and imaging completion', true, array[
    'access_radiology_portal', 'upload_imaging'
  ])
on conflict (id) do update set
  name = excluded.name,
  description = excluded.description,
  permissions = excluded.permissions,
  is_system = excluded.is_system;

-- 3. Transition profiles.role to text FK
-- profiles_insert reads the role column, so Postgres refuses the type change
-- while it exists ("cannot alter type of a column used in a policy
-- definition"). Drop it first and restore it as a text comparison after.
drop policy if exists profiles_insert on public.profiles;

-- Remove default before altering type
alter table public.profiles alter column role drop default;
alter table public.profiles alter column role type text using role::text;
alter table public.profiles alter column role set default 'nurse';

create policy profiles_insert on public.profiles
  for insert with check (
    public.is_admin() or (auth.uid() = id and role <> 'admin')
  );

-- Add foreign key constraint to roles table
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'fk_profiles_role'
  ) then
    alter table public.profiles
      add constraint fk_profiles_role
      foreign key (role) references public.roles(id)
      on update cascade;
  end if;
end $$;

-- NOTE: public.user_role is intentionally NOT dropped here. public.current_role()
-- still declares it as its return type, so the drop would fail — and the
-- policies that depend on current_role() have not been converted yet. Both are
-- handled in 20260904120000_fix_dynamic_rbac_enforcement.sql.

-- 4. Dynamic Permission check function
create or replace function public.has_permission(p_perm text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare
  v_role text;
  v_perms text[];
begin
  select role into v_role from public.profiles where id = auth.uid();
  if v_role is null then
    return false;
  end if;
  if v_role = 'admin' then
    return true;
  end if;
  select permissions into v_perms from public.roles where id = v_role;
  return p_perm = any(v_perms);
end;
$$;

-- Keep public.is_admin() compatible with text role
create or replace function public.is_admin() returns boolean language sql stable security definer as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$;

-- 5. Modernized RLS policies referencing dynamic permissions
-- Diagnoses, Plans, Medication Orders
drop policy if exists diagnoses_insert on public.diagnoses;
drop policy if exists diagnoses_update on public.diagnoses;
create policy diagnoses_insert on public.diagnoses for insert with check (public.has_permission('add_diagnosis'));
create policy diagnoses_update on public.diagnoses for update using (public.has_permission('add_diagnosis'));

drop policy if exists plans_insert on public.plans;
drop policy if exists plans_update on public.plans;
create policy plans_insert on public.plans for insert with check (public.has_permission('create_clinical_plan'));
create policy plans_update on public.plans for update using (public.has_permission('create_clinical_plan'));

drop policy if exists med_orders_insert on public.medication_orders;
drop policy if exists med_orders_update on public.medication_orders;
create policy med_orders_insert on public.medication_orders for insert with check (public.has_permission('prescribe_medication'));
create policy med_orders_update on public.medication_orders for update using (public.has_permission('modify_medication_order'));

-- Medication Administration
drop policy if exists med_admin_insert on public.medication_administration;
drop policy if exists med_admin_update on public.medication_administration;
create policy med_admin_insert on public.medication_administration for insert with check (public.has_permission('administer_medication'));
create policy med_admin_update on public.medication_administration for update using (public.has_permission('administer_medication'));

-- Surgical Dossier Tables
drop policy if exists who_checklists_insert on public.who_surgical_checklists;
drop policy if exists who_checklists_update on public.who_surgical_checklists;
create policy who_checklists_insert on public.who_surgical_checklists for insert with check (public.has_permission('edit_surgical_checklist'));
create policy who_checklists_update on public.who_surgical_checklists for update using (public.has_permission('edit_surgical_checklist'));

drop policy if exists anesthesia_records_insert on public.anesthesia_records;
drop policy if exists anesthesia_records_update on public.anesthesia_records;
create policy anesthesia_records_insert on public.anesthesia_records for insert with check (public.has_permission('edit_anesthesia_record'));
create policy anesthesia_records_update on public.anesthesia_records for update using (public.has_permission('edit_anesthesia_record'));

-- Roles table RLS
alter table public.roles enable row level security;
drop policy if exists roles_select on public.roles;
drop policy if exists roles_write on public.roles;
create policy roles_select on public.roles for select using (auth.uid() is not null);
create policy roles_write on public.roles for all
  using (public.has_permission('manage_roles'))
  with check (public.has_permission('manage_roles'));
