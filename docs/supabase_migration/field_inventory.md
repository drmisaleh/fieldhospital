# Firestore → Postgres Field Inventory

Source of truth for Phase 1 (schema design). Derived from `lib/data/models/*.dart`
(`toMap()`/`fromMap()`) and `lib/data/services/database_service.dart`
(`FirebaseDatabaseService`, the only implementation that matters — `MockDatabaseService`
in the same file is an in-memory test double and needs no porting).

## Correction to the Phase-0 kickoff estimate

The migration plan so far assumed **19 collections**, based on a grep for literal
`.collection('...')` calls in `database_service.dart`. That grep missed 8 collections
that are only referenced *dynamically* via `ActionCategory.collectionName` (used by
`getActionsForPlanStream`/`getActionsForEncounterStream`/`getActionsForPatientStream`).
**The real count is 27 collections.** See the "ActionCategory resolution" section below —
this doesn't change the recommended approach (collapse into one `actions` table), it just
means that collapse now absorbs 12 collections instead of 4, which makes it more valuable,
not less.

## All 27 collections

| # | Collection | Purpose | Dart model(s) |
|---|---|---|---|
| 1 | `patients` | Patient demographic record | `Patient` |
| 2 | `encounters` | OPD/ER/Admission visit (episode of care) | `ClinicalService` |
| 3 | `clinical_entries` | Versioned clinical notes (assessment, Hx&Ex, progress notes, etc.) | `ClinicalEntry` (+ embedded payload types) |
| 4 | `vitals` | Vital sign observations | `VitalEntry` |
| 5 | `wards` | Inpatient ward reference data | `Ward` |
| 6 | `operation_theaters` | OT reference data | `OperationTheater` |
| 7 | `anthropometrics` | Height/weight/MUAC measurements | `AnthropometricMeasurement` |
| 8 | `outpatient_clinics` | OPD clinic reference data (schedule, doctor) | `OutpatientClinic` |
| 9 | `diagnoses` | Diagnosis / problem list entries, incl. audit trail | `DiagnosisModel` |
| 10 | `plans` | Clinical management plans (groups actions) | `ClinicalPlan` |
| 11 | `medication_orders` | Medication prescriptions (source of truth for Rx) | `MedicationOrder` |
| 12 | `medication_administration` | MAR — immutable administration events | `MedicationAdministrationRecord` |
| 13 | `medication_occurrences` | Scheduled dose slots (one per expected administration) | `DoseOccurrence` |
| 14 | `medication_order_actions` | Audit log of order lifecycle actions (start/hold/stop/adjust) | `MedicationOrderActionLog` |
| 15 | `fluidRecords` | Fluid balance events (I/O) | `FluidRecord` |
| 16 | `users` | Staff accounts / profiles (referenced from `auth_service.dart`, not `database_service.dart`) | `UserProfile` |
| 17 | `laboratory_requests` | Lab test orders (also `ActionCategory.laboratory`) | `LabActionOrder` |
| 18 | `radiology_requests` | Imaging orders (also `ActionCategory.radiology`) | `RadiologyActionOrder` |
| 19 | `surgery_requests` | Surgical case + full perioperative record (also `ActionCategory.surgery`) | `SurgeryActionOrder` |
| 20 | `procedures` | Bedside/other procedure orders (`ActionCategory.procedure`) | `ProcedureActionOrder` |
| 21 | `bedside_interventions` | Bedside interventions (`ActionCategory.bedsideIntervention`) | `BedsideActionOrder` |
| 22 | `consultations` | Specialty consult requests (`ActionCategory.consultation`) | `ConsultationActionOrder` |
| 23 | `monitoring_orders` | Monitoring parameter orders (`ActionCategory.monitoring`) | `MonitoringActionOrder` |
| 24 | `nursing_instructions` | Nursing instruction orders (`ActionCategory.nursingInstruction`) | `NursingInstructionActionOrder` |
| 25 | `follow_up_orders` | Follow-up reminders (`ActionCategory.followUp`) | `FollowUpActionOrder` |
| 26 | `referrals` | Referral orders (`ActionCategory.referral`) | `ReferralActionOrder` |
| 27 | `disposition_orders` | Disposition/discharge-type orders (`ActionCategory.disposition`) | `DispositionActionOrder` |

**Note on `medication_orders` / `ActionCategory.medication`:** `MedicationActionOrder` is
a *view* over `MedicationOrder` (see `MedicationActionOrder.fromMedicationOrder` /
`toMedicationOrder()` in `clinical_action_models.dart`) — it does not introduce a second
schema for the same collection. Table #11 and category `medication` are the same table.

**Not a collection:** `surgical_record.dart` defines a `SurgicalRecord` class with a
similar but not identical shape to `SurgeryActionOrder`. It is never written to
`.collection(...)` anywhere in `database_service.dart` — `SurgeryActionOrder` is the model
actually used for `surgery_requests`. Treat `SurgicalRecord` as legacy/unused for schema
purposes; verify with the team before dropping it in code.

**Not persisted (client-side structure builders only):** `ros_models.dart`,
`hpi_models.dart`, `exam_models.dart`, and `clinical_value_interpretation.dart` define
UI-side "definition" / "narrative generator" / "context engine" helper classes used to
*construct* the free-form JSON blobs stored in `clinical_entries.fullHxEx.rosStructuredData`
/ `.hpiStructuredData` / `.physicalExamStructuredData` (all typed as plain
`Map<String, dynamic>` in `FullHxExData`, not as these classes). `staged_medication_change.dart`
(`StagedMedicationChange`) is a client-side pending-edit staging construct with no
`.collection()` reference found — treat as non-persisted unless further investigation
in Phase 1 shows otherwise.

---

## ActionCategory resolution (for the Phase 1 collapse decision)

`ActionCategory` (`clinical_action_models.dart:8`) has **12 values**, each with a
`collectionName` (`clinical_action_models.dart:51`):

| Category | Collection | Model |
|---|---|---|
| `laboratory` | `laboratory_requests` | `LabActionOrder` |
| `radiology` | `radiology_requests` | `RadiologyActionOrder` |
| `medication` | `medication_orders` | `MedicationActionOrder` (view over `MedicationOrder`) |
| `procedure` | `procedures` | `ProcedureActionOrder` |
| `bedsideIntervention` | `bedside_interventions` | `BedsideActionOrder` |
| `consultation` | `consultations` | `ConsultationActionOrder` |
| `surgery` | `surgery_requests` | `SurgeryActionOrder` |
| `monitoring` | `monitoring_orders` | `MonitoringActionOrder` |
| `nursingInstruction` | `nursing_instructions` | `NursingInstructionActionOrder` |
| `followUp` | `follow_up_orders` | `FollowUpActionOrder` |
| `referral` | `referrals` | `ReferralActionOrder` |
| `disposition` | `disposition_orders` | `DispositionActionOrder` |

All 12 subclasses extend the abstract `ClinicalAction` base
(`clinical_action_models.dart:222`), which already defines a **common field set**:

`id, patientId, encounterId, planId, diagnosisId?, requestedBy, requestedById?, createdAt,
updatedAt, priority (enum), status (string), actionCategory (enum), title, description?`

Every subclass's `toMap()` writes these same keys plus a small, category-specific tail.
The category-specific tails are genuinely heterogeneous — from 2 extra fields
(`FollowUpActionOrder`) up to a nested-object-heavy shape (`SurgeryActionOrder`, which
carries `AnesthesiaRecord`, `NursingRecord`, and `OperativeReport` sub-objects plus 8
perioperative-milestone timestamps). `parseClinicalActionFromMap` (line 1900) is a single
dispatcher that already switches on `actionCategory` to pick the right `fromMap` — i.e.
the codebase already treats these 12 as one polymorphic family, just spread across 12
Firestore collections because Firestore has no native polymorphic-collection query.

**Recommendation for Phase 1:** one `actions` table with:
- the 14 common fields above as real columns (all are filter/sort targets somewhere in
  `database_service.dart` — `patientId`/`encounterId`/`planId` especially, since those
  drive `getActionsForPlanStream`/`ForEncounterStream`/`ForPatientStream`)
- `category` as a Postgres enum (the 12 `ActionCategory` values)
- `details JSONB` for the category-specific tail (heterogeneous shape, not worth 12
  separate tables or 40+ nullable columns)
- GIN index on `details` if any category-specific field needs to be queried directly later

This removes `_combineActionCategoryStreams` (`database_service.dart:1300`, the
hand-rolled N-stream merge) entirely — one table means one realtime subscription per
plan/encounter/patient instead of a 12-way client-side merge.

---

## Table field details

### patients
Model: `Patient` (`lib/data/models/patient.dart`)

| Field | Dart type | Nullable | PG type | Notes |
|---|---|---|---|---|
| id | String | no | `uuid` / `text` PK | Firestore doc ID today |
| name | String | no | `text` | |
| dateOfBirth | DateTime | no | `date` | |
| nationalId | String | no | `text` | consider unique index |
| gender | enum(male,female,other) | no | `text` + check, or native enum | |
| phoneNumbers | List\<String\> | no (can be empty) | `text[]` | |
| createdAt | DateTime | no | `timestamptz` | |
| updatedAt | DateTime | no | `timestamptz` | filter key for `getPatientsStream` orderBy |
| bloodGroup | String? | yes | `text` | |
| allergies | String? | yes | `text` | |

### encounters
Model: `ClinicalService` (`lib/data/models/clinical_service.dart`)

| Field | Dart type | Nullable | PG type | Notes |
|---|---|---|---|---|
| id | String | no | PK | |
| patientId | String | no | `uuid` FK → patients | **filter key** |
| type | enum(opd,er,admission) | no | text/enum | |
| timestamp | DateTime | no | `timestamptz` | |
| createdBy | String? | yes | `text` | |
| admissionDateTime | DateTime? | yes | `timestamptz` | |
| dischargeDateTime | DateTime? | yes | `timestamptz` | |
| wardNumber | String? | yes | `text` | |
| bedNumber | String? | yes | `text` | |
| parentEncounterId | String? | yes | `uuid` FK → encounters (self) | |
| isAdmissionScheduled | bool? | yes (default false) | `boolean` | |
| visitId | String? | yes | `text` | |
| referredHospitalName | String? | yes | `text` | |
| dischargeType | enum? | yes | text/enum | |
| followUpEncounterId | String? | yes | `uuid` FK → encounters | |
| isDaycare | bool? | yes | `boolean` | |
| isNoShow | bool? | yes | `boolean` | |
| clinicId | String? | yes | `uuid` FK → outpatient_clinics | |
| clinicName | String? | yes | `text` | denormalized copy |
| triageLevel | enum? (5 ER triage levels) | yes | text/enum | |
| referralSource | String? | yes | `text` | |
| arrivalMode | String? | yes | `text` | |
| arrivalMobility | String? | yes | `text` | |
| accompaniedBy | String? | yes | `text` | |

### clinical_entries
Model: `ClinicalEntry` (`lib/data/models/clinical_entry.dart`) — versioned note with one
of 8 mutually-exclusive typed payloads.

| Field | Dart type | Nullable | PG type | Notes |
|---|---|---|---|---|
| id | String | no | PK | |
| encounterId | String | no | `uuid` FK → encounters | **filter key** |
| patientId | String | no | `uuid` FK → patients | **filter key** |
| type | enum (8 values) | no | text/enum | initialAssessment, fullHxEx, diagnosis, consultation, planOrders, clinicalProgress, nurseProgress, genericNote |
| authorId | String | no | `text` | |
| authorName | String | no | `text` | |
| authorRole | String | no | `text` | |
| authorDepartment | String? | yes | `text` | |
| createdAt | DateTime | no | `timestamptz` | sort key |
| updatedAt | DateTime? | yes | `timestamptz` | |
| version | int | no (default 1) | `int` | |
| previousVersionId | String? | yes | `uuid` FK → clinical_entries | |
| editHistory | `List<ClinicalEntry>` (recursive, full snapshots) | no (default []) | `jsonb` | **recursive/self-nesting — must be JSONB**, not a real edit-history table unless redesigned |
| initialAssessment | `InitialAssessmentData?` | yes | `jsonb` | nested object (chiefComplaint, hpi, pastMedicalHistory, allergies?, currentMedications?, physicalExam{generalAppearance, vitalsReference?, systemExam map}, initialImpression?, differentialDiagnosis?) |
| fullHxEx | `FullHxExData?` | yes | `jsonb` | large nested object incl. free-form `rosStructuredData`, `hpiStructuredData`, `physicalExamStructuredData` maps + `linkedDiagnosisIds: List<String>` |
| diagnosis | `DiagnosisData?` | yes | `jsonb` | {diagnosisName, icd10Code?, status enum, priority enum, notes?} |
| consultation | `ConsultationData?` | yes | `jsonb` | {specialty, consultantName, consultantId?, reasonForConsultation, assessment?, recommendations?, followUpRequired, followUpDetails?, status enum} |
| planOrders | `PlanOrdersData?` | yes | `jsonb` | {medications: List\<MedicationOrderItem\>, investigations{labOrders[],imagingOrders[],otherInvestigations[]}, procedures{bedsideProcedures[],surgicalProcedures[]}, nursingInstructions?, followUpPlan?, admissionDispositionPlan?} |
| clinicalProgress | `ClinicalProgressNoteData?` | yes | `jsonb` | SOAP note {subjective,objective,assessment,plan,patientCondition?} |
| nurseProgress | `NurseProgressNoteData?` | yes | `jsonb` | {shift, nursingAssessment, interventions, vitalSignsSummary?, nursingPlanHandover, patientCondition?} |
| genericNote | `GenericNoteData?` | yes | `jsonb` | {title, content, attachments: List\<String\>, category?} |

All 8 payload fields are mutually exclusive (only the one matching `type` is populated) —
a single `payload JSONB` column tagged by `type` is a reasonable simplification to
consider in Phase 1, rather than 8 separate nullable JSONB columns.

### vitals
Model: `VitalEntry` (`lib/data/models/vital_entry.dart`)

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String | no | PK |
| patientId | String | no | `uuid` FK — **filter key** |
| encounterId | String | no | `uuid` FK — **filter key** |
| timestamp | DateTime | no | `timestamptz` |
| updatedAt | DateTime? | yes | `timestamptz` |
| bloodPressure | String? | yes | `text` |
| heartRate | int? | yes | `int` |
| temperature | double? | yes | `numeric` |
| weight | double? | yes | `numeric` |
| respiratoryRate | int? | yes | `int` |
| spo2 | int? | yes | `int` |
| painLevel | int? | yes | `int` |
| takenBy | String? | yes | `text` |
| createdBy | String? | yes | `text` |
| respiratoryDistress | String? | yes | `text` |
| oxygenSource | String? | yes | `text` |
| oxygenFlowRate | double? | yes | `numeric` |
| capillaryRefill | String? | yes | `text` |
| consciousLevel | String? | yes | `text` |
| bloodGlucoseLevel | double? | yes | `numeric` |
| bloodGlucoseContext | enum? (6 values) | yes | text/enum |
| urineOutput | double? | yes | `numeric` |

### wards / operation_theaters (near-identical shape)
Models: `Ward`, `OperationTheater` — both trivially flat.

| Field | Ward | OperationTheater |
|---|---|---|
| id | String, PK | String, PK |
| name | String | String |
| code | String | String |
| capacity | int | — |
| createdAt | DateTime → `timestamptz` | DateTime → `timestamptz` |

### anthropometrics
Model: `AnthropometricMeasurement`

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String | no | PK |
| patientId | String | no | **filter key** |
| encounterId | String? | yes | filter key (nullable — some measurements aren't encounter-scoped) |
| timestamp | DateTime | no | `timestamptz` |
| height, weight, muac, headCircumference, waistCircumference, hipCircumference, skinfoldThickness | double? | yes each | `numeric` each |
| notes | String? | yes | `text` |
| recordedBy | String? | yes | `text` |

`bmi`, `bmiCategory`, `muacCategory`, `waistToHipRatio` are computed getters, not
persisted — do not add columns for these; recompute in the app or as generated columns
if needed for reporting.

### outpatient_clinics
Model: `OutpatientClinic`

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String | no | PK |
| name | String | no | `text` |
| code | String | no | `text` |
| availableDays | List\<int\> (1–7) | no | `int[]` |
| startTime, endTime | String ("HH:mm") | no | `text` or `time` |
| attendingDoctor | String? | yes | `text` |
| location | String? | yes | `text` |
| isActive | bool | no (default true) | `boolean` |
| createdAt | DateTime | no | `timestamptz` |

### diagnoses
Model: `DiagnosisModel` (`lib/data/models/diagnosis_model.dart`)

| Field | Dart type | Nullable | PG type | Notes |
|---|---|---|---|---|
| id | String | no | PK | |
| patientId | String | no | FK — **filter key** | |
| encounterId | String? | yes | FK — **filter key** | |
| scope | enum(encounter, chronicProblem) | no | text/enum | drives `getChronicProblemsForPatientStream`'s client-side filter — **should become a real WHERE clause in Postgres**, not client-side |
| diagnosisName | String | no | `text` | |
| icd10Code, icd10Title, snomedCode, snomedTitle, bodySystem, bodySite, laterality | String? | yes each | `text` each | |
| severity | enum(4) | no | text/enum | |
| certainty | enum(3) | no | text/enum | |
| stage | enum(8) | no | text/enum | |
| status | enum(5) — `DiagnosisClinicalStatus` | no | text/enum | |
| priority | enum(primary,secondary) | no | text/enum | |
| onsetDate, resolutionDate | DateTime? | yes each | `date`/`timestamptz` | |
| isPrimary | bool | no | `boolean` | |
| associatedSymptoms, associatedFindings, differentialDiagnoses, complications | List\<String\> | no (default []) | `text[]` each | |
| suspectedCause | String? | yes | `text` | |
| relatedChronicConditionId | String? | yes | FK → diagnoses (self) | |
| notes | String? | yes | `text` | |
| diagnosedById, diagnosedByName, diagnosedByRole? | String/String/String? | mixed | `text` | |
| createdAt, updatedAt | DateTime | no | `timestamptz` | |
| resolvedById, resolvedByName | String? | yes | `text` | |
| resolvedAt | DateTime? | yes | `timestamptz` | |
| history | `List<DiagnosisAuditEvent>` | no (default []) | `jsonb` | audit trail: {eventId,timestamp,userId,userName,userRole?,action,fromStage?,toStage?,fromStatus?,toStatus?,note?} — append-only, JSONB is fine |
| linkedLabRequestIds, linkedRadiologyRequestIds, linkedMedicationOrderIds, linkedProcedureIds, linkedConsultationIds, linkedSurgicalRecordIds, linkedClinicalEntryIds | List\<String\> | no (default []) | `text[]` or `uuid[]` each | cross-references into the `actions` table (post-collapse) — consider a join table instead of arrays if these need referential integrity |

### plans
Model: `ClinicalPlan`

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String | no | PK |
| patientId | String | no | FK — **filter key** |
| encounterId | String | no | FK — **filter key** |
| title | String | no | `text` |
| planType | enum(8) | no | text/enum |
| summary | String? | yes | `text` |
| createdBy | String | no | `text` |
| createdById | String? | yes | `text` |
| authorRole | String? | yes | `text` |
| createdAt, updatedAt | DateTime | no | `timestamptz` |
| status | enum(5) | no (default active) | text/enum |

### medication_orders
Model: `MedicationOrder` (`lib/data/models/medication_models.dart`) — largest single
model, ~40 fields. Source of truth for prescriptions; also backs `ActionCategory.medication`.

| Field | Dart type | Nullable | PG type | Notes |
|---|---|---|---|---|
| id | String | no | PK | |
| patientId, encounterId, planId | String | no each | FK — **filter keys** | |
| diagnosisId | String? | yes | FK | |
| medicationId, medicationName | String | no each | `text` | |
| genericName | String? | yes | `text` | |
| dose, unit, route, frequency | String | no each | `text` | |
| scheduleType | enum(scheduled,prn,stat,continuous) | no | text/enum | |
| schedule | `MedicationSchedule` | no | `jsonb` | 17-field nested object (interval/clock-times/PRN caps/infusion params) — heterogeneous by `kind`, JSONB is the right call |
| duration | String? | yes | `text` | legacy display string |
| course | `MedicationCourse` | no | `jsonb` | {kind, durationDays?, durationHours?, endDateTime?, maxDoseCount?} |
| startAt | DateTime | no | `timestamptz` | |
| stopAt | DateTime? | yes | `timestamptz` | |
| indication | String? | yes | `text` | |
| priority | `ActionPriority` enum(4) | no | text/enum | shared enum with the actions family |
| instructions | String? | yes | `text` | |
| prescribingClinician, prescribingClinicianId? | String/String? | no/yes | `text` | |
| createdAt, updatedAt | DateTime | no | `timestamptz` | |
| status | `MedicationOrderStatus` enum(6) | no | text/enum | |
| minimumIntervalMinutes | int? | yes | `int` | PRN |
| maxDailyDose | String? | yes | `text` | legacy display, not enforced |
| maxDoseAmountPer24h | num? | yes | `numeric` | |
| maxDoseUnit | String? | yes | `text` | |
| isStat | bool | no (default false) | `boolean` | |
| infusionRate, concentration, carrierFluid, dosingUnit, titrationTarget, minInfusionRate, maxInfusionRate, adjustments, monitoringRequirements | String? | yes each | `text` each | continuous-infusion fields |
| currentInfusionRate, currentInfusionStatus, pausedAtRate | String? | yes each | `text` each | **live/mutable — high write frequency, consider whether these belong on the order row or a separate `infusion_state` row to avoid hot-row contention** |
| totalVolumeInfusedMl | double? | yes | `numeric` | |
| parentOrderId | String? | yes | FK → medication_orders (self) | regimen versioning |
| version | int | no (default 1) | `int` | |
| effectiveDate, discontinuedAt | DateTime? | yes each | `timestamptz` each | |
| discontinuedBy, discontinueReason | String? | yes each | `text` each | |

### medication_administration
Model: `MedicationAdministrationRecord` — immutable MAR events (amendments append
metadata, don't mutate history).

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String | no | PK |
| medicationOrderId | String | no | FK — **filter key** |
| doseOccurrenceId | String? | yes | FK |
| medicationName | String? | yes | `text` |
| patientId, encounterId | String | no each | FK — **filter keys** |
| scheduledTime, administeredTime | DateTime? | yes each | `timestamptz` each |
| administeredBy, witness | String? | yes each | `text` each |
| doseGiven, administeredDoseUnit, routeUsed | String? | yes each | `text` each |
| status | `AdministrationStatus` enum(7) | no | text/enum |
| reasonNotGiven, notes | String? | yes each | `text` each |
| createdAt | DateTime | no | `timestamptz` |
| isAmended | bool | no (default false) | `boolean` |
| amendedBy, amendmentReason | String? | yes each | `text` each |
| amendedAt | DateTime? | yes | `timestamptz` |

### medication_occurrences
Model: `DoseOccurrence` — one row per scheduled administration opportunity.

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String (deterministic: `${orderId}_${epochMs}`) | no | PK — consider a real UUID PK + this as a unique constraint instead |
| medicationOrderId | String | no | FK |
| patientId, encounterId | String | no each | FK — **filter key** (encounterId) |
| scheduledDateTime | DateTime | no | `timestamptz` |
| status | `DoseOccurrenceStatus` enum(9) | no (default scheduled) | text/enum |
| dose, doseUnit, route | String | no each | `text` each |
| administrationEventId | String? | yes | FK → medication_administration |
| createdAt | DateTime | no | `timestamptz` |
| metadata | `Map<String,dynamic>?` | yes | `jsonb` |

### medication_order_actions
Model: `MedicationOrderActionLog` — audit log.

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String | no | PK |
| medicationOrderId | String | no | FK — **filter key** |
| medicationName | String | no | `text` |
| actionType | enum(7) | no | text/enum |
| performedBy | String | no | `text` |
| performedAt | DateTime | no | `timestamptz` |
| reason | String? | yes | `text` |
| changes | `Map<String, Map<String,String>>?` | yes | `jsonb` | field-level diff, e.g. `{"Dose": {"from": "5 mg", "to": "10 mg"}}` |
| notes | String? | yes | `text` |

### fluidRecords
Model: `FluidRecord`

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String | no | PK |
| patientId, encounterId | String | no each | FK — **filter key** (encounterId; also has a server-side `orderBy('timestamp')` today) |
| timestamp | DateTime | no | `timestamptz` |
| direction | enum(input,output) | no | text/enum |
| category | enum(13 values) | no | text/enum |
| volume | double | no | `numeric` |
| notes | String? | yes | `text` |
| recordedBy | String? | yes | `text` |
| status | enum(active,cancelled,amended) | no (default active) | text/enum |
| createdAt | DateTime? | yes | `timestamptz` |

### users
Model: `UserProfile` (`lib/data/models/user_profile.dart`) — referenced from
`auth_service.dart`, not `database_service.dart`. Will back Supabase Auth's profile table.

| Field | Dart type | Nullable | PG type | Notes |
|---|---|---|---|---|
| uid | String | no | PK — should equal `auth.users.id` | |
| name | String | no | `text` | |
| email | String | no | `text` | mirrors `auth.users.email` |
| role | enum(admin,doctor,nurse,xrayTech,labTech) | no (default nurse) | text/enum | drives RLS |
| themeMode | String? | yes | `text` | UI preference, not really backend data |
| photoUrl | String? | yes | `text` | Supabase Storage URL post-migration |
| isActive | bool | no (default true) | `boolean` | admin can toggle |
| createdAt | DateTime? | yes | `timestamptz` | |

### The 12 `actions` category collections (laboratory_requests, radiology_requests,
surgery_requests, procedures, bedside_interventions, consultations, monitoring_orders,
nursing_instructions, follow_up_orders, referrals, disposition_orders + medication_orders
shared with #11 above)

Common base (all 12, from `ClinicalAction`):

| Field | Dart type | Nullable | PG type |
|---|---|---|---|
| id | String | no | PK |
| patientId, encounterId, planId | String | no each | FK — **filter keys**, drive the 3 fan-out streams |
| diagnosisId | String? | yes | FK |
| requestedBy | String | no | `text` |
| requestedById | String? | yes | `text` |
| createdAt, updatedAt | DateTime | no | `timestamptz` |
| priority | `ActionPriority` enum(routine,urgent,stat,emergency) | no (default routine) | text/enum |
| status | String (free-text, category-specific vocab — e.g. lab uses "requested/completed/reported", surgery uses `SurgeryStatus`'s 9 values) | no | `text` — **not a single shared enum**, vocab differs per category |
| actionCategory | enum(12) | no | text/enum → becomes the `category` discriminator column |
| title, description | String / String? | no/yes | `text` each | computed at construction time from category-specific fields — can stay computed, doesn't need to be its own column |

Category-specific tails (→ `details JSONB` under the collapse recommendation):

| Category | Extra fields |
|---|---|
| laboratory (`LabActionOrder`) | tests: List\<String\>, specimenSource?, clinicalNotes?, testResults: Map\<String,String\>, technicianNotes?, completedAt?, result?, attachments: List\<String\> |
| radiology (`RadiologyActionOrder`) | modality, bodySite, clinicalIndication?, contrast: bool, reportSummary?, technicianNotes?, completedAt?, tests: List\<String\>, attachments: List\<String\> |
| medication (`MedicationActionOrder`) | delegates to `MedicationOrder` fields (see table #11) plus orderType, medication, dose, route, frequency, duration?, indication? |
| procedure (`ProcedureActionOrder`) | procedureName, indication?, consentObtained: bool, performer?, assistants: List\<String\>, findings?, complications?, outcome? |
| bedsideIntervention (`BedsideActionOrder`) | interventionName, instructions?, completedAt? |
| consultation (`ConsultationActionOrder`) | specialty, reason, urgency (default 'routine'), consultantNotes? |
| surgery (`SurgeryActionOrder`) | **largest tail** — procedureName, urgency, preferredDate?, operatingRoom?, operatingRoomBooking?, consentObtained, isTimeTBD, cancelReason?, postponementReason?, attachments: List\<String\>, `anesthesiaRecord?` (9-field nested object), `nursingRecord?` (10-field nested object), `operativeReport?` (12-field nested object), calledAt?/preOpCheckedInAt?/wheelsInAt?/pacuArrivedAt?/dischargedAt? (workflow milestone timestamps), preOpNotes?/pacuNotes?/dischargeNotes? — plus a set of top-level "legacy mirror" fields (`operatingSurgeon`, `anesthesiaDoctor`, `scrubNurse`, etc.) written alongside the nested objects for backward-compat query indexing in Firestore; **drop the mirrors in the Postgres schema**, they exist only because Firestore can't query into nested maps efficiently — Postgres JSONB + GIN index doesn't have that limitation |
| monitoring (`MonitoringActionOrder`) | parameter, frequency, instructions? |
| nursingInstruction (`NursingInstructionActionOrder`) | instruction, notes? |
| followUp (`FollowUpActionOrder`) | followUpTitle, targetDate?, reminderNotes? |
| referral (`ReferralActionOrder`) | targetFacility, targetDepartment, clinicalSummary, reason |
| disposition (`DispositionActionOrder`) | dispositionType, destination?, dischargeInstructions?, conditionAtDisposition? |

If `preferredDate`/`scheduledDateTime` (surgery), `completedAt` (lab/radiology/bedside),
or other category-specific fields need to be sortable/filterable at the Postgres query
level (not just after fetch), promote those specific ones out of `details` into real
generated/expression columns — don't promote the whole tail.

---

## Enums needing a Postgres type decision

All of the below are Dart enums serialized via `.name` (lowerCamelCase string). Recommend
native Postgres `enum` types where the value set is genuinely closed and unlikely to grow
(status/category taxonomies); use `text` + `CHECK` where the app has historically been
lenient about unknown values (most `fromString` methods here have `orElse:` fallbacks,
which suggests some values arrived from old/migrated data and were being coerced —
worth confirming with the team before locking a closed enum).

`Gender, ServiceType, ErTriageLevel, DischargeType, ClinicalEntryType, DiagnosisStatus,
ConsultationStatus, DiagnosisStage, DiagnosisClinicalStatus, DiagnosisScope,
DiagnosisPriority, DiagnosisSeverity, DiagnosisCertainty, PlanType, PlanStatus,
ActionCategory, ActionPriority, SurgeryStatus, MedicationScheduleType, ScheduleKind,
CourseKind, DoseOccurrenceStatus, MedicationOrderStatus, AdministrationStatus,
MedicationOrderActionType, FluidDirection, FluidCategory, FluidRecordStatus, UserRole,
BloodGlucoseContext`
