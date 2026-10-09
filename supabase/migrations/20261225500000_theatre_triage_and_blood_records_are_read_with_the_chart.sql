-- Theatre, triage and blood records are read with the chart.
--
-- The chart-access migrations (20261025100000-20261029100000) gated the
-- clinical tables on view_patient_chart, but these were left readable by
-- any active user (the 2026-10-09 review). A laboratory or X-ray technician,
-- who holds no chart, could read every patient's anaesthetic record,
-- operation, recovery, theatre nursing and WHO checklist, triage history,
-- bed and ER room moves, blood group, standing-order checks and the ward's
-- handover notes.
--
-- Each is now read with the chart, or with the portal that works on it:
--   anesthesia_records, surgery_procedures, pacu_records,
--   perioperative_nurse_records, who_surgical_checklists
--                                  view_patient_chart or access_ot_portal
--   triage_events, er_room_moves   view_patient_chart or access_er_portal
--   bed_moves, ward_handovers      view_patient_chart or access_inpatient_portal
--   patient_blood_groups, blood_mtp_activations
--                                  view_patient_chart or access_blood_bank
--   standing_order_checks          view_patient_chart
--   therapy_group_sessions         as its attendance is: the chart, or the
--                                  physiotherapy or MHPSS portal or sessions
-- has_permission already asks for an active profile, so is_active_user()
-- is not asked again; each call is wrapped in a select so it runs once per
-- query, not once per row.
--
-- Today every role but labTech and xrayTech holds view_patient_chart, and
-- labTech keeps the blood records through access_blood_bank. Writes are
-- unchanged.
--
-- DATABASE IMPACT
--   RLS     13 select policies narrowed
--   tables / data / functions / indexes  none

alter policy anesthesia_records_select on public.anesthesia_records using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_ot_portal')));

alter policy surgery_procedures_select on public.surgery_procedures using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_ot_portal')));

alter policy pacu_records_select on public.pacu_records using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_ot_portal')));

alter policy nurse_records_select on public.perioperative_nurse_records using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_ot_portal')));

alter policy who_checklists_select on public.who_surgical_checklists using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_ot_portal')));

alter policy triage_events_select on public.triage_events using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_er_portal')));

alter policy er_room_moves_select on public.er_room_moves using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_er_portal')));

alter policy bed_moves_select on public.bed_moves using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_inpatient_portal')));

alter policy ward_handovers_select on public.ward_handovers using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_inpatient_portal')));

alter policy patient_blood_groups_select on public.patient_blood_groups using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_blood_bank')));

alter policy blood_mtp_activations_select on public.blood_mtp_activations using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_blood_bank')));

alter policy standing_order_checks_select on public.standing_order_checks using (
  (select public.has_permission('view_patient_chart')));

alter policy therapy_group_sessions_select on public.therapy_group_sessions using (
  (select public.has_permission('view_patient_chart'))
  or (select public.has_permission('access_physio_portal'))
  or (select public.has_permission('record_physio_session'))
  or (select public.has_permission('access_mhpss_portal'))
  or (select public.has_permission('record_mhpss_session')));
