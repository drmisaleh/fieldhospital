-- Migration: 20260904120000_fix_dynamic_rbac_enforcement.sql
-- Description: Completes the dynamic RBAC transition started in
--   20260904000000_dynamic_roles_and_permissions.sql.
--
-- That migration converted profiles.role to text and seeded roles outside the
-- old public.user_role enum ('surgeon', 'anesthetist', 'pharmacist'), and lets
-- admins create arbitrary role ids — but left 92 of 104 policies on the
-- enum-typed public.current_role() helper. Coercing 'surgeon' back to
-- public.user_role raises "invalid input value for enum user_role", so every
-- policy built on is_doctor()/is_nurse()/is_tech()/is_clinician() errors at
-- runtime for those users: reads succeed (auth.uid() is not null) but writes to
-- patients, encounters, vitals, actions, and the surgical tables all fail.
-- Its `drop type ... exception when others then null` block also swallowed the
-- dependency error that kept the enum alive, so the migration reported success.
--
-- This migration:
--   1. Hardens has_permission()/is_admin() (search_path, is_active gate).
--   2. Converts every remaining policy off the enum-typed helpers.
--   3. Drops the legacy helpers and the enum for real, without swallowing errors.
--   4. Gates reads on an active account.
--   5. Aligns the profiles role-change trigger with the manage_users permission.
--   6. Adds privilege-escalation guards to the roles table.
--
-- Deliberately NOT changed here: the seeded permission matrix. Two access
-- changes introduced by 20260904000000 are called out in the final section.

-- ---------------------------------------------------------------------------
-- 0. Preconditions — fail loudly rather than half-apply.
-- ---------------------------------------------------------------------------
do $$
begin
  if to_regclass('public.roles') is null then
    raise exception
      'public.roles is missing; apply 20260904000000_dynamic_roles_and_permissions.sql first';
  end if;

  if (
    select data_type from information_schema.columns
    where table_schema = 'public' and table_name = 'profiles' and column_name = 'role'
  ) is distinct from 'text' then
    raise exception
      'public.profiles.role is not text; apply 20260904000000_dynamic_roles_and_permissions.sql first';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 1. Core authorization helpers.
--
-- All three are SECURITY DEFINER with a pinned search_path: they read
-- public.profiles, which is itself RLS-protected, so a non-definer version
-- would recurse. The pinned search_path closes the usual DEFINER hijack.
--
-- is_active is now load-bearing. Before this migration, deactivating a staff
-- account wrote one column and nothing else — the account kept full read and
-- write access until its JWT expired.
-- ---------------------------------------------------------------------------

create or replace function public.is_active_user()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.profiles where id = auth.uid() and is_active
  );
$$;

comment on function public.is_active_user() is
  'True when the caller has a profile row and that account is not deactivated.';

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin' and is_active
  );
$$;

-- Admin remains a hardcoded role id rather than a permission: it is the
-- bootstrap identity that can always repair a broken permission matrix, so it
-- must not itself be revocable through the roles UI.
create or replace function public.has_permission(p_perm text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
             when not p.is_active then false
             when p.role = 'admin' then true
             else p_perm = any(coalesce(r.permissions, '{}'))
           end
    from public.profiles p
    left join public.roles r on r.id = p.role
    where p.id = auth.uid()
  ), false);
$$;

comment on function public.has_permission(text) is
  'True when the caller is active and their role grants p_perm. Admin bypasses.';

-- Permissions that confer administrative control. Used to stop a user from
-- self-registering directly into a powerful custom role.
create or replace function public.role_grants_admin_powers(p_role text)
returns boolean language sql stable security definer set search_path = public as $$
  select p_role = 'admin' or exists (
    select 1 from public.roles
    where id = p_role
      and permissions && array[
        'manage_users', 'manage_roles', 'view_audit_logs',
        'configure_facility', 'delete_records'
      ]
  );
$$;

-- ---------------------------------------------------------------------------
-- 2. profiles — self-service vs. staff administration.
--
-- The old policies were admin-only (is_admin()); they are now driven by
-- manage_users so the permission the router already gates the admin screen on
-- (AppPermissions.manageUsers) actually works against the database.
-- ---------------------------------------------------------------------------

-- Self-insert stays ungated by is_active_user(): a first login with no profile
-- row yet must be able to create one (SupabaseAuthService._loadOrCreateFallbackProfile).
drop policy if exists profiles_insert on public.profiles;
create policy profiles_insert on public.profiles for insert with check (
  public.has_permission('manage_users')
  or (auth.uid() = id and not public.role_grants_admin_powers(role))
);

drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles for update using (
  public.has_permission('manage_users')
  or (auth.uid() = id and public.is_active_user())
);

drop policy if exists profiles_delete on public.profiles;
create policy profiles_delete on public.profiles for delete using (
  public.has_permission('manage_users')
);

-- Was is_admin(), which contradicted granting manage_users to a non-admin:
-- such a user passed the router guard, reached the staff screen, and got a raw
-- trigger exception on saving a role change.
create or replace function public.prevent_self_role_change()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.role is distinct from old.role
     and not public.has_permission('manage_users') then
    raise exception 'Changing a profile role requires the manage_users permission';
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Reference/logistics tables — admin-managed setup data.
--    is_admin() -> configure_facility (admin-only today, now delegable).
-- ---------------------------------------------------------------------------
drop policy if exists wards_write on public.wards;
create policy wards_write on public.wards for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

drop policy if exists ot_write on public.operation_theaters;
create policy ot_write on public.operation_theaters for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

drop policy if exists clinics_write on public.outpatient_clinics;
create policy clinics_write on public.outpatient_clinics for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

-- ---------------------------------------------------------------------------
-- 4. Patients & encounters.
--    admin/doctor/nurse -> create_encounter / edit_encounter.
--    Adds surgeon and anesthetist, who hold both in the seed.
-- ---------------------------------------------------------------------------
drop policy if exists patients_insert on public.patients;
drop policy if exists patients_update on public.patients;
drop policy if exists patients_delete on public.patients;
create policy patients_insert on public.patients for insert
  with check (public.has_permission('create_encounter'));
create policy patients_update on public.patients for update
  using (public.has_permission('edit_encounter'));
create policy patients_delete on public.patients for delete
  using (public.has_permission('delete_records'));

drop policy if exists encounters_insert on public.encounters;
drop policy if exists encounters_update on public.encounters;
drop policy if exists encounters_delete on public.encounters;
create policy encounters_insert on public.encounters for insert
  with check (public.has_permission('create_encounter'));
create policy encounters_update on public.encounters for update
  using (public.has_permission('edit_encounter'));
create policy encounters_delete on public.encounters for delete
  using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 5. Measurement tables — each maps to its own recording permission, which is
--    what makes the granular AppPermissions codes enforceable server-side
--    rather than UI-only.
-- ---------------------------------------------------------------------------
drop policy if exists vitals_insert on public.vitals;
drop policy if exists vitals_update on public.vitals;
drop policy if exists vitals_delete on public.vitals;
create policy vitals_insert on public.vitals for insert
  with check (public.has_permission('record_vitals'));
create policy vitals_update on public.vitals for update
  using (public.has_permission('record_vitals'));
create policy vitals_delete on public.vitals for delete
  using (public.has_permission('delete_records'));

drop policy if exists anthro_insert on public.anthropometrics;
drop policy if exists anthro_update on public.anthropometrics;
drop policy if exists anthro_delete on public.anthropometrics;
create policy anthro_insert on public.anthropometrics for insert
  with check (public.has_permission('record_anthropometrics'));
create policy anthro_update on public.anthropometrics for update
  using (public.has_permission('record_anthropometrics'));
create policy anthro_delete on public.anthropometrics for delete
  using (public.has_permission('delete_records'));

drop policy if exists fluid_insert on public.fluid_records;
drop policy if exists fluid_update on public.fluid_records;
drop policy if exists fluid_delete on public.fluid_records;
create policy fluid_insert on public.fluid_records for insert
  with check (public.has_permission('record_fluids'));
create policy fluid_update on public.fluid_records for update
  using (public.has_permission('record_fluids'));
create policy fluid_delete on public.fluid_records for delete
  using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 6. clinical_entries — progress notes and narrative documentation.
-- ---------------------------------------------------------------------------
drop policy if exists clinical_entries_insert on public.clinical_entries;
drop policy if exists clinical_entries_update on public.clinical_entries;
drop policy if exists clinical_entries_delete on public.clinical_entries;
create policy clinical_entries_insert on public.clinical_entries for insert
  with check (public.has_permission('enter_progress_note'));
create policy clinical_entries_update on public.clinical_entries for update
  using (public.has_permission('enter_progress_note'));
create policy clinical_entries_delete on public.clinical_entries for delete
  using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 7. Delete policies left on is_admin() by 20260904000000.
-- ---------------------------------------------------------------------------
drop policy if exists diagnoses_delete on public.diagnoses;
create policy diagnoses_delete on public.diagnoses for delete
  using (public.has_permission('delete_records'));

drop policy if exists plans_delete on public.plans;
create policy plans_delete on public.plans for delete
  using (public.has_permission('delete_records'));

drop policy if exists med_orders_delete on public.medication_orders;
create policy med_orders_delete on public.medication_orders for delete
  using (public.has_permission('delete_records'));

drop policy if exists med_admin_delete on public.medication_administration;
create policy med_admin_delete on public.medication_administration for delete
  using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 8. medication_occurrences — the MAR schedule.
-- ---------------------------------------------------------------------------
drop policy if exists med_occ_insert on public.medication_occurrences;
drop policy if exists med_occ_update on public.medication_occurrences;
drop policy if exists med_occ_delete on public.medication_occurrences;
create policy med_occ_insert on public.medication_occurrences for insert
  with check (public.has_permission('administer_medication'));
create policy med_occ_update on public.medication_occurrences for update
  using (public.has_permission('administer_medication'));
create policy med_occ_delete on public.medication_occurrences for delete
  using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 9. medication_order_actions — the order lifecycle audit trail. Anyone who
--    can act on an order can log the action; correcting a log entry stays
--    behind delete_records (admin-only in the seed, as before).
-- ---------------------------------------------------------------------------
drop policy if exists med_order_actions_insert on public.medication_order_actions;
drop policy if exists med_order_actions_update on public.medication_order_actions;
drop policy if exists med_order_actions_delete on public.medication_order_actions;
create policy med_order_actions_insert on public.medication_order_actions for insert
  with check (
    public.has_permission('prescribe_medication')
    or public.has_permission('modify_medication_order')
    or public.has_permission('administer_medication')
  );
create policy med_order_actions_update on public.medication_order_actions for update
  using (public.has_permission('delete_records'));
create policy med_order_actions_delete on public.medication_order_actions for delete
  using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 10. actions — category-aware, preserving the original access exactly:
--       is_clinician()          -> create_clinical_plan  (admin, doctor, surgeon)
--       is_nurse() + 4 cats     -> nursing_care_plans    (admin, nurse)
--       is_tech() + laboratory  -> enter_lab_results     (admin, labTech)
--       is_tech() + radiology   -> upload_imaging        (admin, xrayTech)
--     Splitting is_tech() by category stops a lab tech writing radiology rows
--     and vice versa, which the combined role check allowed.
-- ---------------------------------------------------------------------------
drop policy if exists actions_insert on public.actions;
drop policy if exists actions_update on public.actions;
drop policy if exists actions_delete on public.actions;

create policy actions_insert on public.actions for insert with check (
  public.has_permission('create_clinical_plan')
  or (public.has_permission('nursing_care_plans')
      and category in ('bedsideIntervention', 'monitoring', 'nursingInstruction', 'followUp'))
  or (public.has_permission('enter_lab_results') and category = 'laboratory')
  or (public.has_permission('upload_imaging') and category = 'radiology')
);

create policy actions_update on public.actions for update using (
  public.has_permission('create_clinical_plan')
  or (public.has_permission('nursing_care_plans')
      and category in ('bedsideIntervention', 'monitoring', 'nursingInstruction', 'followUp'))
  or (public.has_permission('enter_lab_results') and category = 'laboratory')
  or (public.has_permission('upload_imaging') and category = 'radiology')
);

create policy actions_delete on public.actions for delete
  using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 11. Surgical tables.
--     Mappings are chosen to preserve the access the pre-RBAC policies granted:
--     perioperative nursing records stay reachable by nurses (manage_pacu)
--     as well as by the OT clinicians (edit_surgical_checklist).
-- ---------------------------------------------------------------------------
drop policy if exists surgery_procedures_insert on public.surgery_procedures;
drop policy if exists surgery_procedures_update on public.surgery_procedures;
drop policy if exists surgery_procedures_delete on public.surgery_procedures;
create policy surgery_procedures_insert on public.surgery_procedures for insert
  with check (
    public.has_permission('schedule_surgery')
    or public.has_permission('edit_operative_note')
  );
create policy surgery_procedures_update on public.surgery_procedures for update
  using (
    public.has_permission('schedule_surgery')
    or public.has_permission('edit_operative_note')
  );
create policy surgery_procedures_delete on public.surgery_procedures for delete
  using (public.has_permission('delete_records'));

drop policy if exists who_checklists_delete on public.who_surgical_checklists;
create policy who_checklists_delete on public.who_surgical_checklists for delete
  using (public.has_permission('delete_records'));

drop policy if exists anesthesia_records_delete on public.anesthesia_records;
create policy anesthesia_records_delete on public.anesthesia_records for delete
  using (public.has_permission('delete_records'));

drop policy if exists nurse_records_insert on public.perioperative_nurse_records;
drop policy if exists nurse_records_update on public.perioperative_nurse_records;
drop policy if exists nurse_records_delete on public.perioperative_nurse_records;
create policy nurse_records_insert on public.perioperative_nurse_records for insert
  with check (
    public.has_permission('edit_surgical_checklist')
    or public.has_permission('manage_pacu')
  );
create policy nurse_records_update on public.perioperative_nurse_records for update
  using (
    public.has_permission('edit_surgical_checklist')
    or public.has_permission('manage_pacu')
  );
create policy nurse_records_delete on public.perioperative_nurse_records for delete
  using (public.has_permission('delete_records'));

drop policy if exists pacu_records_insert on public.pacu_records;
drop policy if exists pacu_records_update on public.pacu_records;
drop policy if exists pacu_records_delete on public.pacu_records;
create policy pacu_records_insert on public.pacu_records for insert
  with check (public.has_permission('manage_pacu'));
create policy pacu_records_update on public.pacu_records for update
  using (public.has_permission('manage_pacu'));
create policy pacu_records_delete on public.pacu_records for delete
  using (public.has_permission('delete_records'));

-- ---------------------------------------------------------------------------
-- 12. Reads require an active account.
--     Every select policy was `auth.uid() is not null`, which let a deactivated
--     account keep reading the full patient record.
-- ---------------------------------------------------------------------------
alter policy profiles_select              on public.profiles                      using (public.is_active_user());
alter policy roles_select                 on public.roles                         using (public.is_active_user());
alter policy wards_select                 on public.wards                         using (public.is_active_user());
alter policy ot_select                    on public.operation_theaters            using (public.is_active_user());
alter policy clinics_select               on public.outpatient_clinics            using (public.is_active_user());
alter policy patients_select              on public.patients                      using (public.is_active_user());
alter policy encounters_select            on public.encounters                    using (public.is_active_user());
alter policy vitals_select                on public.vitals                        using (public.is_active_user());
alter policy anthro_select                on public.anthropometrics               using (public.is_active_user());
alter policy fluid_select                 on public.fluid_records                 using (public.is_active_user());
alter policy clinical_entries_select      on public.clinical_entries              using (public.is_active_user());
alter policy diagnoses_select             on public.diagnoses                     using (public.is_active_user());
alter policy plans_select                 on public.plans                         using (public.is_active_user());
alter policy med_orders_select            on public.medication_orders             using (public.is_active_user());
alter policy med_admin_select             on public.medication_administration     using (public.is_active_user());
alter policy med_occ_select               on public.medication_occurrences        using (public.is_active_user());
alter policy med_order_actions_select     on public.medication_order_actions      using (public.is_active_user());
alter policy actions_select               on public.actions                       using (public.is_active_user());
alter policy surgery_procedures_select    on public.surgery_procedures            using (public.is_active_user());
alter policy who_checklists_select        on public.who_surgical_checklists       using (public.is_active_user());
alter policy anesthesia_records_select    on public.anesthesia_records            using (public.is_active_user());
alter policy nurse_records_select         on public.perioperative_nurse_records   using (public.is_active_user());
alter policy pacu_records_select          on public.pacu_records                  using (public.is_active_user());

-- ---------------------------------------------------------------------------
-- 13. Retire the enum-typed helpers and the enum itself.
--     These DROPs are intentionally not IF EXISTS / CASCADE: if any policy
--     still references a helper, PostgreSQL refuses the drop and this
--     migration fails. That failure is the proof that step 2-11 is complete.
-- ---------------------------------------------------------------------------
drop function public.is_clinician();
drop function public.is_tech();
drop function public.is_nurse();
drop function public.is_doctor();
drop function public.current_role();
drop type public.user_role;

-- ---------------------------------------------------------------------------
-- 14. roles table — privilege-escalation guards.
--
--     roles_write is `for all using (has_permission('manage_roles'))` with no
--     constraint on *which* role is edited, so a non-admin holding manage_roles
--     could add manage_users/delete_records to their own role, rewrite the
--     admin role, or delete a seeded one (is_system was enforced only in the
--     Dart MockAuthService, never server-side).
--
--     The guard is skipped when auth.uid() is null, i.e. for migrations and
--     service_role connections, which have no JWT subject.
-- ---------------------------------------------------------------------------
create or replace function public.guard_role_write()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_added text;
  v_old_perms text[] := '{}';
begin
  if auth.uid() is null then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  if tg_op = 'DELETE' then
    if old.id = 'admin' then
      raise exception 'The admin role cannot be deleted';
    end if;
    if old.is_system then
      raise exception 'System role "%" cannot be deleted', old.id;
    end if;
    return old;
  end if;

  if tg_op = 'UPDATE' then
    v_old_perms := coalesce(old.permissions, '{}');
    if new.id is distinct from old.id then
      raise exception 'A role id cannot be changed once created';
    end if;
    if new.is_system is distinct from old.is_system and not public.is_admin() then
      raise exception 'Only an admin can change the system flag on a role';
    end if;
    if old.id = 'admin' and not public.is_admin() then
      raise exception 'Only an admin can modify the admin role';
    end if;
  elsif tg_op = 'INSERT' then
    if new.is_system and not public.is_admin() then
      raise exception 'Only an admin can create a system role';
    end if;
  end if;

  -- No granting a permission the actor does not hold themselves.
  -- has_permission() short-circuits true for admin, so admins are unaffected.
  select t.p into v_added
  from unnest(coalesce(new.permissions, '{}')) as t(p)
  where not (t.p = any(v_old_perms))
    and not public.has_permission(t.p)
  limit 1;

  if v_added is not null then
    raise exception
      'Cannot grant permission "%" — it is not held by the granting account', v_added;
  end if;

  return new;
end;
$$;

drop trigger if exists roles_guard_write on public.roles;
create trigger roles_guard_write
  before insert or update or delete on public.roles
  for each row execute function public.guard_role_write();

-- ---------------------------------------------------------------------------
-- 15. Clinical access changes introduced by 20260904000000 — NOT applied here.
--
--     Converting the surgical dossier policies to edit_surgical_checklist and
--     edit_anesthesia_record narrowed who can write them, relative to the
--     pre-RBAC `is_clinician() or is_nurse()` rule:
--
--       * WHO surgical checklist: nurses lost write access. The circulating
--         nurse conventionally runs Sign In / Time Out / Sign Out.
--       * Anesthesia record: doctors and nurses lost write access; only
--         anesthetist and admin hold edit_anesthesia_record.
--
--     Both are clinical-policy calls, so this migration does not decide them.
--     Uncomment whichever matches how the facility actually staffs the OT.
--
-- update public.roles
--    set permissions = permissions || array['edit_surgical_checklist', 'access_ot_portal'],
--        updated_at  = now()
--  where id = 'nurse'
--    and not permissions @> array['edit_surgical_checklist'];
--
-- update public.roles
--    set permissions = permissions || array['edit_anesthesia_record'],
--        updated_at  = now()
--  where id = 'doctor'
--    and not permissions @> array['edit_anesthesia_record'];
