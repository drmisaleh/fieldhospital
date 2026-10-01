-- Migration: 20261025100000_the_chart_tables_need_the_chart_permission.sql
-- Description: Reading a patient's clinical record needs view_patient_chart,
-- in the database and not only on the screen.
--
-- 20261024100000 made opening a chart a permission, but only the client
-- asked it: every active user could still read every vital sign, diagnosis,
-- allergy and note straight from the API, and the app downloaded most of
-- them at sign-in whoever was signed in. A screen that is locked while its
-- data is one request away is a courtesy, not a control.
--
-- WHAT IS LOCKED
--
-- The tables that are the chart and nothing else:
--
--   vitals, anthropometrics, fluid_records    measurements
--   diagnoses, plans                          clinical decisions
--   patient_allergies                         the allergy record
--   clinical_entries, clinical_note_versions  notes (the confidential-type
--                                             check they already make stays)
--
-- Each now reads with view_patient_chart. An audit of every bench screen
-- (2026-10-01) found that none of them - laboratory, radiology, blood bank,
-- pharmacy - reads any of these tables, and that no trigger on a table the
-- bench writes (actions, lab_results, the blood tables) reads them either.
-- The invoker functions that do read them (create_clinical_plan,
-- add_to_clinical_plan, modify_medication_order_atomic, the allergy guard)
-- are reached only by prescribers, who hold the permission.
--
-- WHAT IS NOT, YET
--
-- patients and encounters: every bench queue names the patient a request
-- belongs to. actions: the laboratory's queue is its orders. Those need a
-- narrower rule than "has the chart permission" and come separately.
--
-- FUNCTIONS THAT WOULD HAVE KEPT THE DOOR OPEN
--
-- A SECURITY DEFINER function reads past these policies, so two that hand
-- chart data to any signed-in caller are closed here as well:
--
--   allergy_conflicts,        any patient's active allergies, given an id.
--   allergy_conflicts_unsorted  Only the prescribing trigger
--                             (medication_orders_allergy_gate, itself a
--                             definer function) calls them, never the app, so
--                             signed-in users lose EXECUTE outright. The
--                             trigger runs as its owner and is unaffected.
--   blood_lookback_recipients the patients a donor's units went to. It now
--                             asks manage_blood_bank, the permission the donor
--                             register it starts from already needs.
--
-- DATABASE IMPACT
--   RLS            8 select policies narrowed to view_patient_chart
--   functions      allergy_conflicts(_unsorted) revoked from authenticated;
--                  blood_lookback_recipients checks manage_blood_bank
--   schema / data  no change
--   breaking       roles without view_patient_chart (seed: labTech,
--                  xrayTech) read none of these tables, by design

-- ---------------------------------------------------------------------------
-- 1. The chart tables
-- ---------------------------------------------------------------------------
alter policy vitals_select on public.vitals
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy anthro_select on public.anthropometrics
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy fluid_select on public.fluid_records
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy diagnoses_select on public.diagnoses
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy plans_select on public.plans
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy patient_allergies_select on public.patient_allergies
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy clinical_entries_select on public.clinical_entries
  using (
    public.is_active_user()
    and public.has_permission('view_patient_chart')
    and (
      not exists (
        select 1 from public.clinical_note_types t
         where t.code = clinical_entries.type and t.is_sensitive
      )
      or public.has_permission_strict('read_sensitive_note')
    )
  );

alter policy clinical_note_versions_select on public.clinical_note_versions
  using (
    public.is_active_user()
    and public.has_permission('view_patient_chart')
    and (
      not exists (
        select 1 from public.clinical_note_types t
         where t.code = clinical_note_versions.note_type and t.is_sensitive
      )
      or public.has_permission_strict('read_sensitive_note')
    )
  );

-- ---------------------------------------------------------------------------
-- 2. Allergy conflicts: the prescribing trigger's, nobody else's
-- ---------------------------------------------------------------------------
revoke execute on function public.allergy_conflicts(p_patient_id uuid, p_drug_product_id uuid, p_medication_name text, p_generic_name text) from public, anon, authenticated;
grant execute on function public.allergy_conflicts(p_patient_id uuid, p_drug_product_id uuid, p_medication_name text, p_generic_name text) to service_role;
revoke execute on function public.allergy_conflicts_unsorted(p_patient_id uuid, p_drug_product_id uuid, p_medication_name text, p_generic_name text) from public, anon, authenticated;
grant execute on function public.allergy_conflicts_unsorted(p_patient_id uuid, p_drug_product_id uuid, p_medication_name text, p_generic_name text) to service_role;

-- ---------------------------------------------------------------------------
-- 3. Donor lookback asks the blood bank's permission
--
-- Same columns, same order; plpgsql now, so it can refuse rather than
-- quietly return nothing.
-- ---------------------------------------------------------------------------
create or replace function public.blood_lookback_recipients(p_donor_id uuid)
returns table (
  patient_id uuid,
  patient_name text,
  donation_number text,
  component text,
  donated_at timestamptz,
  unit_status text
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_permission('manage_blood_bank') then
    raise exception 'Tracing a donor''s recipients needs manage_blood_bank.'
      using errcode = 'insufficient_privilege';
  end if;

  return query
  select u.reserved_for_patient_id,
         p.name,
         u.donation_number,
         u.component,
         coalesce(dn.collected_at, u.collected_at),
         u.status
    from public.blood_units u
    left join public.blood_donations dn on dn.id = u.donation_id
    left join public.patients p on p.id = u.reserved_for_patient_id
   where (dn.donor_id = p_donor_id or u.donor_id = p_donor_id)
     and u.status in ('issued', 'transfused')
   order by coalesce(dn.collected_at, u.collected_at) desc;
end;
$$;

revoke execute on function public.blood_lookback_recipients(p_donor_id uuid) from public, anon;
grant execute on function public.blood_lookback_recipients(p_donor_id uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Assertion
--
-- Fail rather than deploy with one chart table still open to everybody.
-- ---------------------------------------------------------------------------
do $$
declare
  v_open text;
begin
  select string_agg(tablename || '.' || policyname, ', ') into v_open
    from pg_policies
   where schemaname = 'public'
     and tablename in ('vitals', 'anthropometrics', 'fluid_records',
                       'diagnoses', 'plans', 'patient_allergies',
                       'clinical_entries', 'clinical_note_versions')
     and cmd in ('SELECT', 'ALL')
     and qual not like '%view_patient_chart%';
  if v_open is not null then
    raise exception 'Chart tables still readable without view_patient_chart: %', v_open;
  end if;
end $$;
