-- Migration: 20260904200000_enforce_encounter_transition_permissions.sql
-- Description: Enforces triage_patient and close_encounter in the database.
--
-- After 20260904120000, 23 of the 33 permissions in AppPermissions are enforced
-- by RLS. These two were not, because they are not row-level concerns: both are
-- transitions on a column of an existing encounters row, and encounters_update
-- only asks for edit_encounter. A nurse — who holds edit_encounter but neither
-- of these — could discharge a patient or rewrite a triage level, with only the
-- Flutter UI standing in the way.
--
-- A policy cannot express "this column may not change", so this uses a trigger,
-- the same shape as prevent_self_role_change and guard_role_write.
--
-- Not enforced here, and why (see the migration footer for detail):
--   dispense_medication  - no dispensing table exists in the schema yet
--   view_audit_logs      - audit trails are jsonb columns, not rows
--   access_*_portal (6)  - navigation permissions; row filters would break the
--                          portals they are named after

-- ---------------------------------------------------------------------------
-- Guard: triage and discharge transitions on encounters.
--
-- Compares against the pre-image, so rewriting an unchanged value is free —
-- which matters because the client updates encounters with a full row
-- (SupabaseDatabaseService.updateEncounter), not a delta.
--
-- Skipped when auth.uid() is null, i.e. for migrations and service_role.
-- ---------------------------------------------------------------------------
create or replace function public.guard_encounter_transitions()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_discharge_changed boolean;
begin
  if auth.uid() is null then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.triage_level is not null
       and not public.has_permission('triage_patient') then
      raise exception
        'Assigning a triage level requires the triage_patient permission';
    end if;

    if (new.discharge_date_time is not null or new.discharge_type is not null)
       and not public.has_permission('close_encounter') then
      raise exception
        'Recording a discharge requires the close_encounter permission';
    end if;

    return new;
  end if;

  if new.triage_level is distinct from old.triage_level
     and not public.has_permission('triage_patient') then
    raise exception
      'Changing the triage level requires the triage_patient permission';
  end if;

  -- Covers reopening as well as discharging: clearing a discharge is the same
  -- clinical authority as setting one.
  v_discharge_changed :=
        new.discharge_date_time is distinct from old.discharge_date_time
     or new.discharge_type      is distinct from old.discharge_type;

  if v_discharge_changed and not public.has_permission('close_encounter') then
    raise exception
      'Discharging or reopening an encounter requires the close_encounter permission';
  end if;

  return new;
end;
$$;

comment on function public.guard_encounter_transitions() is
  'Requires triage_patient to change triage_level and close_encounter to change discharge fields.';

drop trigger if exists encounters_guard_transitions on public.encounters;
create trigger encounters_guard_transitions
  before insert or update on public.encounters
  for each row execute function public.guard_encounter_transitions();

-- ---------------------------------------------------------------------------
-- The remaining permissions, and why they are not enforced in RLS.
--
-- dispense_medication
--   Nothing to enforce against. The schema has medication_orders,
--   medication_administration, medication_occurrences and
--   medication_order_actions, but no dispensing record of any kind. The
--   permission describes a pharmacy feature that has not been built. It becomes
--   enforceable the moment a dispensing table exists, and should be added to
--   that table's policies then rather than approximated now.
--
-- view_audit_logs
--   Audit trails live in `history` jsonb columns on profiles, wards,
--   operation_theaters and outpatient_clinics. RLS filters rows, not columns,
--   so no policy can hide `history` while leaving the rest of the row readable
--   -- and column-level GRANTs cannot help either, because they are granted to
--   the `authenticated` role as a whole and cannot vary per user. Enforcing it
--   needs a schema change: either move audit events into their own table with
--   its own policy, or expose them through a SECURITY DEFINER function and stop
--   selecting the column from the client. Left as a deliberate decision.
--
-- access_er_portal, access_opd_portal, access_inpatient_portal,
-- access_ot_portal, access_lab_portal, access_radiology_portal
--   These gate navigation, not data, and are already enforced where they mean
--   something: the router's _sectionPermissions table and the dashboard tiles.
--   Pushing them into RLS would mean filtering encounters by type, which breaks
--   the app -- a laboratory technician holds only access_lab_portal and
--   enter_lab_results, yet the lab portal renders order.encounter for every
--   request it lists. Filtering encounters on portal permissions would empty
--   the very portal the permission is named after. The rows behind each portal
--   are already protected by the action permissions that apply to them
--   (record_vitals, enter_lab_results, upload_imaging, and so on), which is the
--   layer where the restriction is meaningful.
-- ---------------------------------------------------------------------------
