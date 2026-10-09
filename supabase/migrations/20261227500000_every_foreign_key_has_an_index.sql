-- Every foreign key has an index.
--
-- 122 foreign keys had no index on the referencing column. On today's small
-- tables nobody notices; over years of use each one costs twice:
--   * a chart read by the key (antenatal_visits.encounter_id,
--     physio_sessions.patient_id, ...) scans the whole child table;
--   * deleting or re-keying a parent row (a patient merge, an opened-in-
--     error encounter, a removed catalogue entry) makes Postgres scan every
--     child table that points at it, under lock.
--
-- One index per key, on the key's columns in order. A nullable key gets a
-- partial index (where <col> is not null): the foreign-key check and every
-- lookup by value imply not-null, so the planner still uses it, and the rows
-- that never set the key (most acknowledged_by, cosigned_by, ...) cost
-- nothing.
--
-- supabase/tests/01_schema_invariants.test.sql keeps it that way:
-- a new foreign key without an index fails the database tests.
--
-- DATABASE IMPACT
--   Tables: 122 indexes on existing columns; no column, constraint, policy
--           or data change.
--   RLS: none. Realtime: none. App: none (reads get faster).
--   Re-runnable: create index if not exists.

create index if not exists action_events_by_idx on public.action_events ("by") where "by" is not null;
create index if not exists action_events_encounter_id_idx on public.action_events (encounter_id);

create index if not exists actions_acknowledged_by_idx on public.actions (acknowledged_by) where acknowledged_by is not null;
create index if not exists actions_diagnosis_id_idx on public.actions (diagnosis_id) where diagnosis_id is not null;

create index if not exists allergen_cross_reactivity_to_code_idx on public.allergen_cross_reactivity (to_code);

create index if not exists anesthesia_records_anesthetist_id_idx on public.anesthesia_records (anesthetist_id) where anesthetist_id is not null;
create index if not exists anesthesia_records_created_by_id_idx on public.anesthesia_records (created_by_id) where created_by_id is not null;
create index if not exists anesthesia_records_updated_by_id_idx on public.anesthesia_records (updated_by_id) where updated_by_id is not null;

create index if not exists antenatal_visits_encounter_id_idx on public.antenatal_visits (encounter_id);

create index if not exists bed_moves_from_ward_id_idx on public.bed_moves (from_ward_id) where from_ward_id is not null;
create index if not exists bed_moves_to_ward_id_idx on public.bed_moves (to_ward_id) where to_ward_id is not null;

create index if not exists blood_units_location_code_idx on public.blood_units (location_code);

create index if not exists clinical_entries_cosigned_by_id_idx on public.clinical_entries (cosigned_by_id) where cosigned_by_id is not null;
create index if not exists clinical_entries_created_from_id_idx on public.clinical_entries (created_from_id) where created_from_id is not null;
create index if not exists clinical_entries_previous_version_id_idx on public.clinical_entries (previous_version_id) where previous_version_id is not null;
create index if not exists clinical_entries_signed_by_id_idx on public.clinical_entries (signed_by_id) where signed_by_id is not null;

create index if not exists clinical_modules_register_coordinator_id_idx on public.clinical_modules (register_coordinator_id) where register_coordinator_id is not null;

create index if not exists clinical_note_types_clinical_module_idx on public.clinical_note_types (clinical_module) where clinical_module is not null;

create index if not exists clinical_note_versions_created_by_id_idx on public.clinical_note_versions (created_by_id) where created_by_id is not null;

create index if not exists clinical_plan_templates_clinical_module_idx on public.clinical_plan_templates (clinical_module) where clinical_module is not null;

create index if not exists consents_cosigned_by_idx on public.consents (cosigned_by) where cosigned_by is not null;
create index if not exists consents_obtained_by_idx on public.consents (obtained_by);
create index if not exists consents_template_id_idx on public.consents (template_id) where template_id is not null;
create index if not exists consents_witness_profile_id_idx on public.consents (witness_profile_id) where witness_profile_id is not null;

create index if not exists deliveries_encounter_id_idx on public.deliveries (encounter_id);
create index if not exists deliveries_labour_id_idx on public.deliveries (labour_id) where labour_id is not null;

create index if not exists department_roles_duty_role_id_idx on public.department_roles (duty_role_id);

create index if not exists diagnoses_related_chronic_condition_id_idx on public.diagnoses (related_chronic_condition_id) where related_chronic_condition_id is not null;

create index if not exists dictionary_words_created_by_idx on public.dictionary_words (created_by) where created_by is not null;

create index if not exists dispense_events_drug_product_id_idx on public.dispense_events (drug_product_id) where drug_product_id is not null;
create index if not exists dispense_events_patient_id_idx on public.dispense_events (patient_id);
create index if not exists dispense_events_stock_item_id_idx on public.dispense_events (stock_item_id) where stock_item_id is not null;

create index if not exists drug_allergens_allergen_code_idx on public.drug_allergens (allergen_code);

create index if not exists encounters_attending_set_by_idx on public.encounters (attending_set_by) where attending_set_by is not null;
create index if not exists encounters_follow_up_encounter_id_idx on public.encounters (follow_up_encounter_id) where follow_up_encounter_id is not null;
create index if not exists encounters_parent_encounter_id_idx on public.encounters (parent_encounter_id) where parent_encounter_id is not null;

create index if not exists er_room_moves_from_room_id_idx on public.er_room_moves (from_room_id) where from_room_id is not null;
create index if not exists er_room_moves_to_room_id_idx on public.er_room_moves (to_room_id) where to_room_id is not null;

create index if not exists fluid_records_patient_id_idx on public.fluid_records (patient_id);

create index if not exists fracture_fixations_encounter_id_idx on public.fracture_fixations (encounter_id) where encounter_id is not null;

create index if not exists fracture_observations_encounter_id_idx on public.fracture_observations (encounter_id) where encounter_id is not null;
create index if not exists fracture_observations_fixation_id_idx on public.fracture_observations (fixation_id) where fixation_id is not null;

create index if not exists fractures_encounter_id_idx on public.fractures (encounter_id) where encounter_id is not null;

create index if not exists hospital_settings_updated_by_idx on public.hospital_settings (updated_by) where updated_by is not null;

create index if not exists immunisations_encounter_id_idx on public.immunisations (encounter_id) where encounter_id is not null;

create index if not exists lab_results_checked_by_idx on public.lab_results (checked_by) where checked_by is not null;
create index if not exists lab_results_component_id_idx on public.lab_results (component_id) where component_id is not null;
create index if not exists lab_results_encounter_id_idx on public.lab_results (encounter_id);
create index if not exists lab_results_reported_by_idx on public.lab_results (reported_by) where reported_by is not null;

create index if not exists labour_records_pregnancy_id_idx on public.labour_records (pregnancy_id);

create index if not exists mci_events_declared_by_id_idx on public.mci_events (declared_by_id) where declared_by_id is not null;

create index if not exists mci_incidents_declared_by_id_idx on public.mci_incidents (declared_by_id) where declared_by_id is not null;
create index if not exists mci_incidents_stood_down_by_id_idx on public.mci_incidents (stood_down_by_id) where stood_down_by_id is not null;

create index if not exists medication_administration_blood_unit_id_idx on public.medication_administration (blood_unit_id) where blood_unit_id is not null;
create index if not exists medication_administration_dose_occurrence_id_idx on public.medication_administration (dose_occurrence_id) where dose_occurrence_id is not null;
create index if not exists medication_administration_reassessed_by_id_idx on public.medication_administration (reassessed_by_id) where reassessed_by_id is not null;

create index if not exists medication_administration_amendments_amended_by_idx on public.medication_administration_amendments (amended_by);
create index if not exists medication_administration_amendments_medication_order_id_idx on public.medication_administration_amendments (medication_order_id);

create index if not exists medication_occurrences_administration_event_id_idx on public.medication_occurrences (administration_event_id) where administration_event_id is not null;
create index if not exists medication_occurrences_patient_id_idx on public.medication_occurrences (patient_id);

create index if not exists medication_orders_diagnosis_id_idx on public.medication_orders (diagnosis_id) where diagnosis_id is not null;

create index if not exists mhpss_episodes_assigned_to_idx on public.mhpss_episodes (assigned_to) where assigned_to is not null;
create index if not exists mhpss_episodes_opened_encounter_id_idx on public.mhpss_episodes (opened_encounter_id) where opened_encounter_id is not null;
create index if not exists mhpss_episodes_safety_contact_id_idx on public.mhpss_episodes (safety_contact_id) where safety_contact_id is not null;

create index if not exists mhpss_note_access_log_patient_id_idx on public.mhpss_note_access_log (patient_id);

create index if not exists mhpss_safety_plans_patient_id_idx on public.mhpss_safety_plans (patient_id);

create index if not exists mhpss_sessions_patient_id_idx on public.mhpss_sessions (patient_id);

create index if not exists module_episodes_coordinator_id_idx on public.module_episodes (coordinator_id) where coordinator_id is not null;
create index if not exists module_episodes_encounter_id_idx on public.module_episodes (encounter_id) where encounter_id is not null;
create index if not exists module_episodes_module_idx on public.module_episodes (module);

create index if not exists notifications_encounter_id_idx on public.notifications (encounter_id) where encounter_id is not null;
create index if not exists notifications_patient_id_idx on public.notifications (patient_id) where patient_id is not null;

create index if not exists pacu_records_created_by_id_idx on public.pacu_records (created_by_id) where created_by_id is not null;
create index if not exists pacu_records_pacu_nurse_id_idx on public.pacu_records (pacu_nurse_id) where pacu_nurse_id is not null;
create index if not exists pacu_records_updated_by_id_idx on public.pacu_records (updated_by_id) where updated_by_id is not null;

create index if not exists patient_allergies_allergen_code_idx on public.patient_allergies (allergen_code) where allergen_code is not null;
create index if not exists patient_allergies_encounter_id_idx on public.patient_allergies (encounter_id) where encounter_id is not null;

create index if not exists patient_identifiers_issued_by_idx on public.patient_identifiers (issued_by) where issued_by is not null;
create index if not exists patient_identifiers_issued_to_patient_id_idx on public.patient_identifiers (issued_to_patient_id);

create index if not exists patient_identity_proposals_decided_by_idx on public.patient_identity_proposals (decided_by) where decided_by is not null;
create index if not exists patient_identity_proposals_proposed_by_idx on public.patient_identity_proposals (proposed_by);

create index if not exists patients_identified_by_id_idx on public.patients (identified_by_id) where identified_by_id is not null;
create index if not exists patients_merged_by_id_idx on public.patients (merged_by_id) where merged_by_id is not null;

create index if not exists perioperative_nurse_records_circulating_nurse_id_idx on public.perioperative_nurse_records (circulating_nurse_id) where circulating_nurse_id is not null;
create index if not exists perioperative_nurse_records_created_by_id_idx on public.perioperative_nurse_records (created_by_id) where created_by_id is not null;
create index if not exists perioperative_nurse_records_scrub_nurse_id_idx on public.perioperative_nurse_records (scrub_nurse_id) where scrub_nurse_id is not null;
create index if not exists perioperative_nurse_records_updated_by_id_idx on public.perioperative_nurse_records (updated_by_id) where updated_by_id is not null;

create index if not exists physio_episodes_assigned_to_idx on public.physio_episodes (assigned_to) where assigned_to is not null;
create index if not exists physio_episodes_opened_encounter_id_idx on public.physio_episodes (opened_encounter_id) where opened_encounter_id is not null;

create index if not exists physio_goals_patient_id_idx on public.physio_goals (patient_id);

create index if not exists physio_sessions_patient_id_idx on public.physio_sessions (patient_id);

create index if not exists profiles_role_idx on public.profiles (role);

create index if not exists shift_assignments_created_by_idx on public.shift_assignments (created_by) where created_by is not null;
create index if not exists shift_assignments_duty_role_id_idx on public.shift_assignments (duty_role_id);

create index if not exists shift_departments_department_id_idx on public.shift_departments (department_id);

create index if not exists shifts_created_by_idx on public.shifts (created_by) where created_by is not null;
create index if not exists shifts_published_by_idx on public.shifts (published_by) where published_by is not null;
create index if not exists shifts_shift_type_id_idx on public.shifts (shift_type_id);

create index if not exists staff_badges_issued_by_idx on public.staff_badges (issued_by) where issued_by is not null;
create index if not exists staff_badges_revoked_by_idx on public.staff_badges (revoked_by) where revoked_by is not null;
create index if not exists staff_badges_user_id_idx on public.staff_badges (user_id);

create index if not exists standing_order_checks_done_by_idx on public.standing_order_checks (done_by) where done_by is not null;
create index if not exists standing_order_checks_patient_id_idx on public.standing_order_checks (patient_id);

create index if not exists stock_count_discrepancies_stock_item_id_idx on public.stock_count_discrepancies (stock_item_id);

create index if not exists stock_items_location_idx on public.stock_items (location);

create index if not exists stock_requisition_lines_drug_product_id_idx on public.stock_requisition_lines (drug_product_id);

create index if not exists stoma_observations_patient_id_idx on public.stoma_observations (patient_id);

create index if not exists stoma_pathways_creation_encounter_id_idx on public.stoma_pathways (creation_encounter_id) where creation_encounter_id is not null;
create index if not exists stoma_pathways_takedown_encounter_id_idx on public.stoma_pathways (takedown_encounter_id) where takedown_encounter_id is not null;

create index if not exists stump_observations_patient_id_idx on public.stump_observations (patient_id);

create index if not exists stump_pathways_amputation_encounter_id_idx on public.stump_pathways (amputation_encounter_id) where amputation_encounter_id is not null;

create index if not exists surgery_procedures_assistant_id_idx on public.surgery_procedures (assistant_id) where assistant_id is not null;
create index if not exists surgery_procedures_created_by_id_idx on public.surgery_procedures (created_by_id) where created_by_id is not null;

create index if not exists transfusion_observations_encounter_id_idx on public.transfusion_observations (encounter_id);
create index if not exists transfusion_observations_medication_order_id_idx on public.transfusion_observations (medication_order_id);
create index if not exists transfusion_observations_vitals_id_idx on public.transfusion_observations (vitals_id) where vitals_id is not null;

create index if not exists triage_events_mci_incident_id_idx on public.triage_events (mci_incident_id) where mci_incident_id is not null;
create index if not exists triage_events_recorded_by_id_idx on public.triage_events (recorded_by_id) where recorded_by_id is not null;

create index if not exists who_surgical_checklists_completed_by_id_idx on public.who_surgical_checklists (completed_by_id) where completed_by_id is not null;
create index if not exists who_surgical_checklists_updated_by_id_idx on public.who_surgical_checklists (updated_by_id) where updated_by_id is not null;

create index if not exists witness_attestations_order_id_idx on public.witness_attestations (order_id) where order_id is not null;
create index if not exists witness_attestations_witness_id_idx on public.witness_attestations (witness_id);
