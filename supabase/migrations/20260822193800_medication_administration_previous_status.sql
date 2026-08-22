-- Phase 2 fix-forward: amendMedicationAdministration
-- (database_service.dart) writes an ad-hoc 'previousStatus' field that isn't
-- part of MedicationAdministrationRecord's own fields and was missed by the
-- Phase 1 field inventory (it only appears at this one write call site, not
-- in the model's toMap()/fromMap()). Firestore tolerated the extra
-- schemaless field silently; Postgres needs a real column or the write
-- fails outright. Added as a new migration rather than editing the
-- already-committed 20260822193300_medication_tables.sql.
alter table public.medication_administration add column previous_status public.administration_status;
