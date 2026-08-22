# Phase 1 schema: ERD

Companion to `docs/supabase_migration/field_inventory.md` and the migrations in
`supabase/migrations/20260822193000` through `20260822193600`. 17 tables total
(down from 27 Firestore collections — see "Design decisions" below).

```mermaid
erDiagram
    profiles ||--o{ patients : "created/updated by (denormalized text, no FK)"
    patients ||--o{ encounters : "patient_id"
    outpatient_clinics ||--o{ encounters : "clinic_id"
    encounters ||--o{ encounters : "parent_encounter_id / follow_up_encounter_id"
    patients ||--o{ clinical_entries : "patient_id"
    encounters ||--o{ clinical_entries : "encounter_id"
    clinical_entries ||--o{ clinical_entries : "previous_version_id"
    patients ||--o{ vitals : "patient_id"
    encounters ||--o{ vitals : "encounter_id"
    patients ||--o{ anthropometrics : "patient_id"
    encounters ||--o{ anthropometrics : "encounter_id (nullable)"
    patients ||--o{ diagnoses : "patient_id"
    encounters ||--o{ diagnoses : "encounter_id (nullable)"
    diagnoses ||--o{ diagnoses : "related_chronic_condition_id"
    patients ||--o{ plans : "patient_id"
    encounters ||--o{ plans : "encounter_id"
    patients ||--o{ medication_orders : "patient_id"
    encounters ||--o{ medication_orders : "encounter_id"
    plans ||--o{ medication_orders : "plan_id"
    diagnoses ||--o{ medication_orders : "diagnosis_id (nullable)"
    medication_orders ||--o{ medication_orders : "parent_order_id"
    medication_orders ||--o{ medication_administration : "medication_order_id"
    medication_orders ||--o{ medication_occurrences : "medication_order_id"
    medication_occurrences ||--o| medication_administration : "administration_event_id"
    medication_administration }o--|| medication_occurrences : "dose_occurrence_id"
    medication_orders ||--o{ medication_order_actions : "medication_order_id"
    patients ||--o{ actions : "patient_id"
    encounters ||--o{ actions : "encounter_id"
    plans ||--o{ actions : "plan_id"
    diagnoses ||--o{ actions : "diagnosis_id (nullable)"
    patients ||--o{ fluid_records : "patient_id"
    encounters ||--o{ fluid_records : "encounter_id"
```

Reference/logistics tables with no inbound FKs from clinical data: `wards`,
`operation_theaters` (both referenced only by free-text `ward_number`/
`bed_number`/`operating_room` strings today, matching Firestore — not real
FKs; a Phase-2-or-later improvement, not done here to avoid inventing a
constraint the app doesn't populate consistently yet).

## Design decisions baked into this ERD (see migration file comments for full rationale)

1. **12 → 1 collapse**: `actions` replaces 11 of the 12 `ActionCategory`
   Firestore collections (`laboratory_requests`, `radiology_requests`,
   `surgery_requests`, `procedures`, `bedside_interventions`,
   `consultations`, `monitoring_orders`, `nursing_instructions`,
   `follow_up_orders`, `referrals`, `disposition_orders`). `medication` stays
   as `medication_orders` — it was always a Dart-side view over that table,
   not a separate Firestore collection.
2. **UUID primary keys everywhere** (except `profiles.id`, which mirrors
   `auth.users.id`). Firestore's string auto-IDs are not valid UUIDs, so
   Phase 2's data-migration script must build an old-ID → new-UUID mapping
   and rewrite every FK during import.
3. **`clinical_entries`** collapses 8 mutually-exclusive nullable JSONB
   payload columns into one `payload jsonb` tagged by `type`.
4. **JSONB retained** (not normalized further) for: `clinical_entries.payload`,
   `diagnoses.history` (audit trail), `medication_orders.schedule`/`.course`,
   `actions.details` (category-specific tail), `medication_order_actions.changes`.
5. **27 → 17 tables**: 16 non-action Firestore collections map 1:1 to 16
   tables (`users` → `profiles`), plus the collapsed `actions` table = 17.
