-- =============================================================================
-- SECURITY DEFINER functions refuse callers who are not signed in
-- =============================================================================
-- Every function in public is executable by PUBLIC (Postgres's built-in
-- default) and by anon (Supabase's default privileges). A SECURITY DEFINER
-- function runs as its owner, past row-level security, so the only thing
-- standing between it and a request carrying nothing but the anon key - which
-- ships inside the web app - is whatever check it makes itself. An audit
-- (2026-09-29) of the 61 such functions still open to anon found ~40 that
-- refuse through has_permission() and ~20 that do not, among them:
--
--   notify_users            put a forged critical alert in any staff inbox
--                           (reproduced in a scratch database)
--   record_blood_unit_event write blood-bank audit entries
--   next_icrc_id            burn the day's patient numbers (reproduced)
--   users_with_permission,  list staff ids, the recipients the two above need
--   on_duty_staff, ...
--   allergy_conflicts,      patient and donor details for a known id
--   blood_unit_provenance, ...
--   sweep_*, escalate_...   the cron jobs, on demand
--
-- Nothing is called while signed out: sign-in goes through GoTrue and the
-- badge-auth edge function (service role), and no row-level security policy
-- for anon or public calls these. So every one of them is revoked from PUBLIC
-- and anon and granted back, explicitly, to whoever held it before:
-- authenticated and service_role.
--
-- Six are internal - called only by other SECURITY DEFINER functions and by
-- pg_cron, never by the app, a policy, a default or an invoker function - and
-- lose authenticated too, so a signed-in user cannot send notifications or
-- write blood-bank events outside the flows that do so.
--
-- Left callable by anon on purpose: has_permission, has_permission_strict,
-- is_active_user and is_admin. They answer false for anon and policies call
-- them.
--
-- Built from a scratch database of the committed migrations with Supabase's
-- default grants simulated. test/rpc_anon_grants_test.dart now requires any
-- new SECURITY DEFINER function to refuse anon the same way.

-- Signed-in staff keep these; anon and PUBLIC lose them.
revoke execute on function public.activate_mtp(p_patient_id uuid, p_reason text) from public, anon;
grant execute on function public.activate_mtp(p_patient_id uuid, p_reason text) to authenticated, service_role;
revoke execute on function public.add_mci_event(p_name text, p_incident_type text, p_notes text) from public, anon;
grant execute on function public.add_mci_event(p_name text, p_incident_type text, p_notes text) to authenticated, service_role;
revoke execute on function public.adjust_stock(p_stock_item_id uuid, p_kind text, p_quantity numeric, p_reason text, p_witness_id uuid) from public, anon;
grant execute on function public.adjust_stock(p_stock_item_id uuid, p_kind text, p_quantity numeric, p_reason text, p_witness_id uuid) to authenticated, service_role;
revoke execute on function public.administer_medication_stock(p_encounter_id uuid, p_drug_product_id uuid, p_units numeric, p_reference_id uuid, p_witness_id uuid, p_performed_by text, p_performed_by_id uuid) from public, anon;
grant execute on function public.administer_medication_stock(p_encounter_id uuid, p_drug_product_id uuid, p_units numeric, p_reference_id uuid, p_witness_id uuid, p_performed_by text, p_performed_by_id uuid) to authenticated, service_role;
revoke execute on function public.advance_lab_specimen(p_action_id uuid, p_to_state text, p_notes text) from public, anon;
grant execute on function public.advance_lab_specimen(p_action_id uuid, p_to_state text, p_notes text) to authenticated, service_role;
revoke execute on function public.allergy_conflicts(p_patient_id uuid, p_drug_product_id uuid, p_medication_name text, p_generic_name text) from public, anon;
grant execute on function public.allergy_conflicts(p_patient_id uuid, p_drug_product_id uuid, p_medication_name text, p_generic_name text) to authenticated, service_role;
revoke execute on function public.allergy_conflicts_unsorted(p_patient_id uuid, p_drug_product_id uuid, p_medication_name text, p_generic_name text) from public, anon;
grant execute on function public.allergy_conflicts_unsorted(p_patient_id uuid, p_drug_product_id uuid, p_medication_name text, p_generic_name text) to authenticated, service_role;
revoke execute on function public.blood_group_refusal_reason(p_component text, p_abo text, p_rh text, p_patient_id uuid) from public, anon;
grant execute on function public.blood_group_refusal_reason(p_component text, p_abo text, p_rh text, p_patient_id uuid) to authenticated, service_role;
revoke execute on function public.blood_lookback_recipients(p_donor_id uuid) from public, anon;
grant execute on function public.blood_lookback_recipients(p_donor_id uuid) to authenticated, service_role;
revoke execute on function public.blood_unit_provenance(p_blood_unit_id uuid) from public, anon;
grant execute on function public.blood_unit_provenance(p_blood_unit_id uuid) to authenticated, service_role;
revoke execute on function public.create_stock_requisition(p_location text, p_lines jsonb, p_priority text, p_note text, p_requested_by text, p_requested_by_id uuid) from public, anon;
grant execute on function public.create_stock_requisition(p_location text, p_lines jsonb, p_priority text, p_note text, p_requested_by text, p_requested_by_id uuid) to authenticated, service_role;
revoke execute on function public.decide_stock_requisition(p_requisition_id uuid, p_approve boolean, p_note text, p_decided_by text, p_decided_by_id uuid) from public, anon;
grant execute on function public.decide_stock_requisition(p_requisition_id uuid, p_approve boolean, p_note text, p_decided_by text, p_decided_by_id uuid) to authenticated, service_role;
revoke execute on function public.declare_mci_incident(p_name text, p_incident_type text, p_notes text, p_tag_prefix text, p_events jsonb) from public, anon;
grant execute on function public.declare_mci_incident(p_name text, p_incident_type text, p_notes text, p_tag_prefix text, p_events jsonb) to authenticated, service_role;
revoke execute on function public.deliver_stock_requisition(p_requisition_id uuid, p_deliveries jsonb, p_witness_id uuid, p_delivered_by text, p_delivered_by_id uuid) from public, anon;
grant execute on function public.deliver_stock_requisition(p_requisition_id uuid, p_deliveries jsonb, p_witness_id uuid, p_delivered_by text, p_delivered_by_id uuid) to authenticated, service_role;
revoke execute on function public.discard_blood_unit(p_blood_unit_id uuid, p_reason text) from public, anon;
grant execute on function public.discard_blood_unit(p_blood_unit_id uuid, p_reason text) to authenticated, service_role;
revoke execute on function public.dispense_medication_order(p_order_id uuid, p_kind text, p_quantity numeric, p_unit text, p_days_supply integer, p_batch_number text, p_expiry_date date, p_received_by text, p_notes text, p_settle boolean, p_stock_item_id uuid, p_witness_id uuid) from public, anon;
grant execute on function public.dispense_medication_order(p_order_id uuid, p_kind text, p_quantity numeric, p_unit text, p_days_supply integer, p_batch_number text, p_expiry_date date, p_received_by text, p_notes text, p_settle boolean, p_stock_item_id uuid, p_witness_id uuid) to authenticated, service_role;
revoke execute on function public.emergency_candidates(p_component text, p_patient_id uuid) from public, anon;
grant execute on function public.emergency_candidates(p_component text, p_patient_id uuid) to authenticated, service_role;
revoke execute on function public.emergency_release(p_patient_id uuid, p_component text, p_count integer, p_reason text, p_authoriser_id uuid) from public, anon;
grant execute on function public.emergency_release(p_patient_id uuid, p_component text, p_count integer, p_reason text, p_authoriser_id uuid) to authenticated, service_role;
revoke execute on function public.enroll_encounter_in_mci(p_encounter_id uuid, p_incident_id uuid, p_tag text) from public, anon;
grant execute on function public.enroll_encounter_in_mci(p_encounter_id uuid, p_incident_id uuid, p_tag text) to authenticated, service_role;
revoke execute on function public.expire_blood_units() from public, anon;
grant execute on function public.expire_blood_units() to authenticated, service_role;
revoke execute on function public.issue_blood_unit(p_blood_unit_id uuid, p_patient_id uuid, p_destination text) from public, anon;
grant execute on function public.issue_blood_unit(p_blood_unit_id uuid, p_patient_id uuid, p_destination text) to authenticated, service_role;
revoke execute on function public.mci_rapid_intake(p_incident_id uuid, p_tag text, p_gender text, p_age_years integer, p_unidentified_label text, p_triage_level text, p_chief_complaint text, p_systolic integer, p_diastolic integer, p_heart_rate integer, p_respiratory_rate integer, p_spo2 integer, p_conscious_level text, p_injuries jsonb, p_event_id uuid) from public, anon;
grant execute on function public.mci_rapid_intake(p_incident_id uuid, p_tag text, p_gender text, p_age_years integer, p_unidentified_label text, p_triage_level text, p_chief_complaint text, p_systolic integer, p_diastolic integer, p_heart_rate integer, p_respiratory_rate integer, p_spo2 integer, p_conscious_level text, p_injuries jsonb, p_event_id uuid) to authenticated, service_role;
revoke execute on function public.merge_mci_patient(p_source_id uuid, p_target_id uuid, p_notes text) from public, anon;
grant execute on function public.merge_mci_patient(p_source_id uuid, p_target_id uuid, p_notes text) to authenticated, service_role;
revoke execute on function public.merge_patients(p_source_id uuid, p_target_id uuid, p_reason text) from public, anon;
grant execute on function public.merge_patients(p_source_id uuid, p_target_id uuid, p_reason text) to authenticated, service_role;
revoke execute on function public.next_icrc_id(p_day date) from public, anon;
grant execute on function public.next_icrc_id(p_day date) to authenticated, service_role;
revoke execute on function public.on_duty_staff() from public, anon;
grant execute on function public.on_duty_staff() to authenticated, service_role;
revoke execute on function public.patient_childbearing_potential(p_patient_id uuid) from public, anon;
grant execute on function public.patient_childbearing_potential(p_patient_id uuid) to authenticated, service_role;
revoke execute on function public.pharmacy_check_witness(p_drug_product_id uuid, p_witness_id uuid) from public, anon;
grant execute on function public.pharmacy_check_witness(p_drug_product_id uuid, p_witness_id uuid) to authenticated, service_role;
revoke execute on function public.pharmacy_witness_candidates() from public, anon;
grant execute on function public.pharmacy_witness_candidates() to authenticated, service_role;
revoke execute on function public.read_mhpss_note(p_note_id uuid, p_context text) from public, anon;
grant execute on function public.read_mhpss_note(p_note_id uuid, p_context text) to authenticated, service_role;
revoke execute on function public.read_mhpss_note_for_contact(p_session_id uuid, p_context text) from public, anon;
grant execute on function public.read_mhpss_note_for_contact(p_session_id uuid, p_context text) to authenticated, service_role;
revoke execute on function public.receive_blood_unit(p_donation_number text, p_component text, p_abo text, p_rh text, p_volume_ml numeric, p_collected_at timestamp with time zone, p_expires_at timestamp with time zone, p_is_fresh boolean, p_location_code text, p_donor_id uuid, p_supplier_ref text, p_screening jsonb, p_screening_source text) from public, anon;
grant execute on function public.receive_blood_unit(p_donation_number text, p_component text, p_abo text, p_rh text, p_volume_ml numeric, p_collected_at timestamp with time zone, p_expires_at timestamp with time zone, p_is_fresh boolean, p_location_code text, p_donor_id uuid, p_supplier_ref text, p_screening jsonb, p_screening_source text) to authenticated, service_role;
revoke execute on function public.receive_stock(p_drug_product_id uuid, p_batch_number text, p_expiry_date date, p_quantity numeric, p_unit text, p_location text, p_reason text, p_witness_id uuid) from public, anon;
grant execute on function public.receive_stock(p_drug_product_id uuid, p_batch_number text, p_expiry_date date, p_quantity numeric, p_unit text, p_location text, p_reason text, p_witness_id uuid) to authenticated, service_role;
revoke execute on function public.record_blood_group(p_patient_id uuid, p_abo text, p_rh text, p_specimen_id text, p_antibody_screen_positive boolean, p_antibody_specificity text, p_notes text) from public, anon;
grant execute on function public.record_blood_group(p_patient_id uuid, p_abo text, p_rh text, p_specimen_id text, p_antibody_screen_positive boolean, p_antibody_specificity text, p_notes text) to authenticated, service_role;
revoke execute on function public.record_blood_unit_screening(p_blood_unit_id uuid, p_screening jsonb) from public, anon;
grant execute on function public.record_blood_unit_screening(p_blood_unit_id uuid, p_screening jsonb) to authenticated, service_role;
revoke execute on function public.record_crossmatch(p_blood_unit_id uuid, p_patient_id uuid, p_specimen_id text, p_specimen_collected_at timestamp with time zone, p_compatible boolean, p_method text, p_notes text) from public, anon;
grant execute on function public.record_crossmatch(p_blood_unit_id uuid, p_patient_id uuid, p_specimen_id text, p_specimen_collected_at timestamp with time zone, p_compatible boolean, p_method text, p_notes text) to authenticated, service_role;
revoke execute on function public.record_transfusion_event(p_order_id uuid, p_observation jsonb, p_administration jsonb, p_vitals jsonb, p_hold_reason text) from public, anon;
grant execute on function public.record_transfusion_event(p_order_id uuid, p_observation jsonb, p_administration jsonb, p_vitals jsonb, p_hold_reason text) to authenticated, service_role;
revoke execute on function public.register_newborn(p_newborn_id uuid, p_name text, p_national_id text, p_date_of_birth date) from public, anon;
grant execute on function public.register_newborn(p_newborn_id uuid, p_name text, p_national_id text, p_date_of_birth date) to authenticated, service_role;
revoke execute on function public.release_blood_unit(p_blood_unit_id uuid, p_reason text) from public, anon;
grant execute on function public.release_blood_unit(p_blood_unit_id uuid, p_reason text) to authenticated, service_role;
revoke execute on function public.reserve_blood_unit(p_blood_unit_id uuid, p_patient_id uuid) from public, anon;
grant execute on function public.reserve_blood_unit(p_blood_unit_id uuid, p_patient_id uuid) to authenticated, service_role;
revoke execute on function public.responders_with_permission(p_perm text) from public, anon;
grant execute on function public.responders_with_permission(p_perm text) to authenticated, service_role;
revoke execute on function public.retriage_encounter(p_encounter_id uuid, p_new_level text, p_reason text) from public, anon;
grant execute on function public.retriage_encounter(p_encounter_id uuid, p_new_level text, p_reason text) to authenticated, service_role;
revoke execute on function public.return_blood_unit(p_blood_unit_id uuid, p_reason text) from public, anon;
grant execute on function public.return_blood_unit(p_blood_unit_id uuid, p_reason text) to authenticated, service_role;
revoke execute on function public.review_patient_allergies(p_patient_id uuid) from public, anon;
grant execute on function public.review_patient_allergies(p_patient_id uuid) to authenticated, service_role;
revoke execute on function public.role_grants_admin_powers(p_role text) from public, anon;
grant execute on function public.role_grants_admin_powers(p_role text) to authenticated, service_role;
revoke execute on function public.roster_eligible_staff(p_duty_role_id uuid) from public, anon;
grant execute on function public.roster_eligible_staff(p_duty_role_id uuid) to authenticated, service_role;
revoke execute on function public.roster_staff_conflicts(p_staff_id uuid, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_exclude_shift uuid) from public, anon;
grant execute on function public.roster_staff_conflicts(p_staff_id uuid, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_exclude_shift uuid) to authenticated, service_role;
revoke execute on function public.set_patient_allergy_status(p_patient_id uuid, p_status text) from public, anon;
grant execute on function public.set_patient_allergy_status(p_patient_id uuid, p_status text) to authenticated, service_role;
revoke execute on function public.set_reorder_level(p_drug_product_id uuid, p_level numeric) from public, anon;
grant execute on function public.set_reorder_level(p_drug_product_id uuid, p_level numeric) to authenticated, service_role;
revoke execute on function public.stand_down_mci_incident(p_incident_id uuid) from public, anon;
grant execute on function public.stand_down_mci_incident(p_incident_id uuid) to authenticated, service_role;
revoke execute on function public.stock_location_code(p_location text) from public, anon;
grant execute on function public.stock_location_code(p_location text) to authenticated, service_role;
revoke execute on function public.transfer_stock(p_stock_item_id uuid, p_to_location text, p_quantity numeric, p_reason text, p_witness_id uuid) from public, anon;
grant execute on function public.transfer_stock(p_stock_item_id uuid, p_to_location text, p_quantity numeric, p_reason text, p_witness_id uuid) to authenticated, service_role;
revoke execute on function public.transfusion_start_refusal_reason(p_blood_unit_id uuid, p_patient_id uuid) from public, anon;
grant execute on function public.transfusion_start_refusal_reason(p_blood_unit_id uuid, p_patient_id uuid) to authenticated, service_role;
revoke execute on function public.users_with_permission(p_perm text) from public, anon;
grant execute on function public.users_with_permission(p_perm text) to authenticated, service_role;
revoke execute on function public.verify_medication_order(p_order_id uuid, p_status text, p_note text) from public, anon;
grant execute on function public.verify_medication_order(p_order_id uuid, p_status text, p_note text) to authenticated, service_role;

-- Internal: called only by other SECURITY DEFINER functions and pg_cron.
revoke execute on function public.escalate_unacknowledged(p_after interval, p_lookback interval) from public, anon, authenticated;
grant execute on function public.escalate_unacknowledged(p_after interval, p_lookback interval) to service_role;
revoke execute on function public.notify_users(p_recipients uuid[], p_category text, p_severity text, p_title text, p_body text, p_dedupe_suffix text, p_patient_id uuid, p_encounter_id uuid, p_source_table text, p_source_id uuid, p_action_route text) from public, anon, authenticated;
grant execute on function public.notify_users(p_recipients uuid[], p_category text, p_severity text, p_title text, p_body text, p_dedupe_suffix text, p_patient_id uuid, p_encounter_id uuid, p_source_table text, p_source_id uuid, p_action_route text) to service_role;
revoke execute on function public.record_blood_unit_event(p_unit public.blood_units, p_to_status text, p_reason text, p_patient_id uuid, p_details jsonb) from public, anon, authenticated;
grant execute on function public.record_blood_unit_event(p_unit public.blood_units, p_to_status text, p_reason text, p_patient_id uuid, p_details jsonb) to service_role;
revoke execute on function public.sweep_medication_doses(p_due_horizon interval, p_overdue_grace interval, p_lookback interval) from public, anon, authenticated;
grant execute on function public.sweep_medication_doses(p_due_horizon interval, p_overdue_grace interval, p_lookback interval) to service_role;
revoke execute on function public.sweep_pharmacy_resupply() from public, anon, authenticated;
grant execute on function public.sweep_pharmacy_resupply() to service_role;
revoke execute on function public.sweep_pharmacy_stock() from public, anon, authenticated;
grant execute on function public.sweep_pharmacy_stock() to service_role;

notify pgrst, 'reload schema';
