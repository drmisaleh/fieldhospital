-- Migration: 20261026100000_each_department_reads_its_own_orders.sql
-- Description: Orders are chart data. A department without the chart reads
-- its own orders and nobody else's.
--
-- Every active user could read every order in the hospital: each patient's
-- medication, procedures, consultations, nursing instructions, discharge
-- plans and the clinical notes written on them. 20261025100000 closed the
-- chart's other tables to anyone without view_patient_chart, but orders could
-- not simply follow, because the bench works from them: the laboratory's
-- queue is its lab orders, radiology's its imaging orders.
--
-- So an order is read by someone who may read the chart, or by the
-- department whose order it is:
--
--   laboratory  access_lab_portal, enter_lab_results or collect_specimen
--               (the bench, and whoever draws the sample)
--   radiology   access_radiology_portal or upload_imaging
--   surgery     access_ot_portal (the theatre board is its surgery orders)
--   disposition access_pharmacy_portal (the pharmacy's Discharges tab)
--
-- The same split the update policy has made since 20260904120000, where
-- enter_lab_results may only change laboratory orders and upload_imaging
-- only radiology ones. An audit of the bench screens (2026-10-01) found each
-- reads only its own category; the blood bank reads none, and its emergency
-- release writes orders through a SECURITY DEFINER function, past this.
--
-- action_events, the history of each order, follows its order: it is read
-- exactly when the order itself is.
--
-- The permission checks are wrapped in a select so Postgres evaluates them
-- once per query rather than once per row; orders are the largest table the
-- app streams.
--
-- DATABASE IMPACT
--   RLS            actions_select, action_events_select narrowed
--   schema / data  no change
--   breaking       roles without view_patient_chart see only their own
--                  department's orders (seed: labTech lab, xrayTech
--                  radiology), by design

-- ---------------------------------------------------------------------------
-- 1. Orders
-- ---------------------------------------------------------------------------
alter policy actions_select on public.actions
  using (
    public.is_active_user()
    and (
      (select public.has_permission('view_patient_chart'))
      or (category = 'laboratory'
          and ((select public.has_permission('access_lab_portal'))
               or (select public.has_permission('enter_lab_results'))
               or (select public.has_permission('collect_specimen'))))
      or (category = 'radiology'
          and ((select public.has_permission('access_radiology_portal'))
               or (select public.has_permission('upload_imaging'))))
      or (category = 'surgery'
          and (select public.has_permission('access_ot_portal')))
      or (category = 'disposition'
          and (select public.has_permission('access_pharmacy_portal')))
    )
  );

comment on policy actions_select on public.actions is
  'Orders are chart data: read with view_patient_chart, or by the department '
  'whose order it is (laboratory, radiology, surgery, pharmacy discharges).';

-- ---------------------------------------------------------------------------
-- 2. Order history follows its order
--
-- The subquery runs under the caller's own row-level security on actions,
-- so an event is visible exactly when its order is.
-- ---------------------------------------------------------------------------
alter policy action_events_select on public.action_events
  using (
    public.is_active_user()
    and exists (select 1 from public.actions a where a.id = action_events.action_id)
  );

-- ---------------------------------------------------------------------------
-- 3. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from pg_policies
     where schemaname = 'public' and tablename = 'actions'
       and policyname = 'actions_select'
       and qual like '%view_patient_chart%'
  ) then
    raise exception 'actions_select does not ask view_patient_chart; every order is still open.';
  end if;
end $$;
