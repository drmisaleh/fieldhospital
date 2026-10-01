-- Migration: 20261027100000_medication_orders_are_chart_data.sql
-- Description: Medication orders, and everything recorded against them, are
-- read with the chart; the pharmacy reads its queue and its dispensing log.
--
-- Every active user could read every prescription in the hospital, the
-- record of each dose given, and the bedside observations of every
-- transfusion (that last table only asked for a login, not even an active
-- account). 20261025100000 and 20261026100000 closed the rest of the chart
-- and the other orders; these were the remaining clinical tables still open.
--
--   medication_orders          chart, or the pharmacy: its queue is the
--   dispense_events            active orders and its log the dispensing
--                              (access_pharmacy_portal, verify_medication_order
--                              or dispense_medication)
--   medication_order_actions   chart only: the verification and change log
--   medication_administration  chart only: the administration record
--   medication_occurrences     chart only: the dose schedule
--   transfusion_observations   chart only: bedside transfusion observations
--
-- An audit of the client (2026-10-01) found the pharmacy portal reads only
-- medication_orders and dispense_events; every other reader of these tables
-- is the medication controller inside the chart. No view reads them, and the
-- blood bank reaches transfusion records only through SECURITY DEFINER
-- functions (record_transfusion_event). The invoker functions that read them
-- (modify_medication_order, add_to_clinical_plan, the albumin batch guard)
-- are prescribers' and nurses', who hold the chart.
--
-- DATABASE IMPACT
--   RLS            6 select policies narrowed
--   schema / data  no change
--   breaking       roles without view_patient_chart or a pharmacy permission
--                  (seed: labTech, xrayTech) read none of these, by design

-- ---------------------------------------------------------------------------
-- 1. What the pharmacy works from
-- ---------------------------------------------------------------------------
alter policy med_orders_select on public.medication_orders
  using (
    public.is_active_user()
    and ((select public.has_permission('view_patient_chart'))
         or (select public.has_permission('access_pharmacy_portal'))
         or (select public.has_permission('verify_medication_order'))
         or (select public.has_permission('dispense_medication')))
  );

alter policy dispense_events_select on public.dispense_events
  using (
    public.is_active_user()
    and ((select public.has_permission('view_patient_chart'))
         or (select public.has_permission('access_pharmacy_portal'))
         or (select public.has_permission('verify_medication_order'))
         or (select public.has_permission('dispense_medication')))
  );

-- ---------------------------------------------------------------------------
-- 2. The chart's own
-- ---------------------------------------------------------------------------
alter policy med_order_actions_select on public.medication_order_actions
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy med_admin_select on public.medication_administration
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy med_occ_select on public.medication_occurrences
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

alter policy transfusion_observations_select on public.transfusion_observations
  using (public.is_active_user() and public.has_permission('view_patient_chart'));

-- ---------------------------------------------------------------------------
-- 3. Assertion
-- ---------------------------------------------------------------------------
do $$
declare
  v_open text;
begin
  select string_agg(tablename || '.' || policyname, ', ') into v_open
    from pg_policies
   where schemaname = 'public'
     and tablename in ('medication_orders', 'dispense_events',
                       'medication_order_actions', 'medication_administration',
                       'medication_occurrences', 'transfusion_observations')
     and cmd in ('SELECT', 'ALL')
     and qual not like '%view_patient_chart%';
  if v_open is not null then
    raise exception 'Medication tables still readable without view_patient_chart: %', v_open;
  end if;
end $$;
