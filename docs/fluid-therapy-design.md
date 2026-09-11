# Fluid Therapy in the Medication Section — Design & Plan

Status: proposal (merged design) · 2026-09-11

This merges two earlier proposals:
- the original fluid-therapy design;
- the task spec *"Implement Fluid Therapy, Blood Products & Automated Fluid
  Balance Integration"*.

§12 lists where this document departs from the task spec, and why.

## Goal

Make fluids first-class in prescribing, the MAR, and fluid balance. A fluid order
says **what kind of therapy** it is (medication, IV fluid, blood product), **why**
it is given (maintenance, bolus, replacement, …) and **what** is given
(crystalloid, colloid, albumin, blood component). Every millilitre given reaches
the fluid balance **exactly once**, without a nurse typing it twice, and the
balance never under-reports a fluid that is still running.

---

## 1. Where the code is today

| Area | Current behaviour | Evidence |
|---|---|---|
| Fluid orders | A fluid is an ordinary `MedicationOrder` with nothing marking it as a fluid. "Maintenance 0.9% Saline" is a hard-coded catalogue entry with `carrier: 'None / Neat'`. | `unified_medication_form_dialog.dart:179-263` |
| Purpose | Nothing records maintenance, bolus or replacement. | `MedicationSchedule`, `medication_models.dart:82` |
| Boluses | Cannot be expressed. The templates' `frequency: 'Stat Bolus'` and `'125 mL/hr'` don't match any preset, so `fromPreset` turns both into **Q24H scheduled orders**. The dose `30 mL/kg` is stored with unit `mL/kg` and no weight. | `clinical_plan_templates.dart:253-256, 370-373`; `clinical_action_models.dart:638`; `medication_models.dart:283` |
| Volume infused | `totalVolumeInfusedMl` is never increased; each infusion event copies the old value forward. | `medication_controller.dart:1036` |
| Structured infusion data | Bag volume, lot, line and pump are joined into one free-text `notes` string. The rate is text such as `'Infusion @ 10 mL/hr (titrate)'`, so nothing can be added up. | `medication_controller.dart:916-936` |
| Atomicity | One infusion event is three separate client writes: MAR insert, order-state update, action log. | `medication_controller.dart:945, 1039, 1054` |
| Carrier / diluent | `carrierFluid` is only saved for continuous orders, where it describes the infusion bag itself. Single IV doses have no diluent field. | `unified_medication_form_dialog.dart:513-518` |
| Fluid balance | `fluid_records` has no link to orders or MAR. Infusions must be re-entered by hand or are missed. The widget totals records whose timestamp falls in a rolling window, so volume from a running infusion is invisible until someone records it. Urine mL/kg/h from the latest weight already exists. | `fluid_record.dart`; `fluid_balance_widget.dart:55-92, 600-616` |
| Amendments | `amendAdministration` has no way to reach a balance entry. | `medication_controller.dart:837` |
| Blood products | No transfusion workflow: no unit number, bedside check, transfusion vitals or reaction record. | — |
| Theatre fluids | Anaesthesia totals (crystalloids, colloids, blood) never feed the ward balance. | `surgical_dossier_dashboard_tab.dart:707-800` |
| Catalogue | Drugs and carriers are constants inside the form widget. | `unified_medication_form_dialog.dart:111, 179` |

---

## 2. Design principles

1. **Extend the medication order; don't fork it.** A fluid or blood order is a
   `MedicationOrder` with a `therapy_category` column and a `fluid_profile`. It
   keeps versioning, hold/resume, action trail, plan linkage, RLS, and the
   Clinical Action Centre view (`MedicationActionOrder`).
2. **Classify by therapy category and route, never by unit.** `unit == 'mL'`
   also matches oral syrups and lactulose.
3. **Volumes and rates are numbers.** Display strings are derived from them.
4. **Every mL is posted once, at one defined moment** (§7.1). Each balance entry
   is linked to its source by foreign key, and database constraints make double
   posting impossible.
5. **One server transaction per clinical event.** This follows the recent
   single-transaction RPCs (`revert_encounter_discharge`, clinical plan creation).
6. **JSON for varying configuration, columns for filtering.** This follows the
   existing `schedule` / `infusion_state` jsonb split.
   - `therapy_category` is a column, because the MAR, the balance and reports
     filter on it.
   - Purpose-specific detail goes in `fluid_profile`.

---

## 3. Domain model

### 3.1 Therapy category: a real column on `medication_orders`

```dart
enum TherapyCategory { medication, ivFluid, bloodProduct }
```

| Category | Covers | Balance category |
|---|---|---|
| `medication` | Drugs, including drug infusions such as noradrenaline or heparin | Diluent / carrier volume only → `medicationFluid` |
| `ivFluid` | Crystalloids, dextrose, synthetic colloids, **albumin**, PN | `ivFluid` (PN → `parenteralNutrition`) |
| `bloodProduct` | Whole blood, PRBC, FFP, platelets, cryoprecipitate | `bloodProduct` |

Albumin is `ivFluid`, not `bloodProduct`. It is a plasma derivative issued by
pharmacy, with no ABO/Rh compatibility, but it is still batch-tracked (§5.3).
The prescribing toggle still groups it under "Blood & Colloids" for the
clinician (§4.1).

### 3.2 Purpose and fluid type, inside `fluid_profile`

```dart
enum FluidPurpose {
  maintenance,     // daily requirement, continuous
  bolus,           // resuscitation / fluid challenge — finite volume over minutes
  replacement,     // replace measured ongoing losses (NG, drain, stoma, stool)
  deficit,         // correct dehydration over 24–48 h
  linePatency,     // keep vein open
  volumeExpansion, // albumin / colloid with a specific indication
  transfusion,     // blood components
  nutrition,       // parenteral nutrition
}

enum FluidClass {
  crystalloidIsotonic,    // 0.9% NaCl, Ringer's lactate / Hartmann's, Plasma-Lyte
  crystalloidHypotonic,   // 0.45% NaCl, 0.18% NaCl + 4% dextrose
  crystalloidHypertonic,  // 3% NaCl, 8.4% NaHCO3
  dextrose,               // D5W, D10W, D50
  colloidSynthetic,       // gelatins; HES (flagged — §4.5)
  albumin,                // 4–5% iso-oncotic, 20–25% hyper-oncotic
  bloodComponent,         // detail in BloodProductDetails.component
  parenteralNutrition,
}
```

There is no `titration` purpose. A titrated drug infusion is
`TherapyCategory.medication`, and its titration settings stay in `schedule`.

### 3.3 `FluidProfile`, stored in the `medication_orders.fluid_profile` jsonb column

```dart
class FluidProfile {
  final FluidPurpose purpose;
  final FluidClass fluidClass;
  final String? productId;          // → fluid_products
  final double? totalVolumeMl;      // bag / course volume
  final double? rateMlPerHr;        // numeric; replaces parsing '100 mL/hr'
  final int? bolusDurationMinutes;  // 500 mL over 30 min
  final double? doseMlPerKg;        // weight-based ordering
  final double? weightKgUsed;       // snapshot of the weight used
  final DateTime? weightRecordedAt;
  final bool weightEstimated;
  final int? maxRepeats;            // bolus: "may repeat ×2"
  final String? reassessCriteria;   // "reassess MAP / CRT / lung crackles"
  final String? stopCriteria;       // "stop if SpO2 falls or crackles appear"
  final double? maxTotalVolumeMl;   // ceiling over the course
  // Replacement
  final FluidCategory? replaceOutput;   // nasogastric, drain, stoma, stool…
  final double? replacementRatio;       // 1.0 = mL-for-mL
  final int? replacementWindowHours;    // e.g. every 4 h
  // Additives, e.g. KCl 20 mmol/L
  final List<FluidAdditive> additives;
  // Blood only
  final BloodProductDetails? blood;
}

class BloodProductDetails {
  final BloodComponent component;          // wholeBlood, prbc, ffp, platelets, cryo
  final int? unitsOrdered;
  final double? volumeMlPerUnit;
  final String? aboRhRequirement;          // e.g. "O Rh−", "ABO-identical"
  final CrossmatchStatus crossmatchStatus; // crossmatched, typeSpecific, emergencyUncrossmatchedONeg
  final String? crossmatchId;
  final bool filterRequired;               // standard blood-giving set, 170–200 µm
  final int maxDurationMinutes;            // default 240, enforced (§4.4)
  final String? indication;                // Hb threshold, active bleeding, MTP
  final bool consentRecorded;
  final bool isMassiveTransfusionPack;
}
```

**Diluent volume** for intermittent IV drugs is a numeric field on the order,
`diluent_volume_ml`, set in medication mode, e.g. ceftriaxone in 100 mL NS. It
is never parsed from `carrierFluid`.

**Schedule kinds by purpose**

| Purpose | Schedule kind |
|---|---|
| Bolus | New `ScheduleKind.bolus`: finite volume over `bolusDurationMinutes`, auto-completes, optional PRN-style repeats up to `maxRepeats` |
| Maintenance, deficit, line patency, PN | `continuous` |
| Replacement | `fixedInterval`; the dose is **computed at administration** from output charted in the preceding window |
| Transfusion | `oneTime` per unit, grouped by the order |

### 3.4 Numeric infusion state (`infusion_state` jsonb)

`rateMlPerHr`, `bagVolumeMl`, `bagStartedAt`, `volumeInfusedThisBagMl`,
`totalVolumeInfusedMl`, `accruedUntil`.
- `totalVolumeInfusedMl` is increased by every posting.
- `accruedUntil` marks the end of the last posted interval (§7.1).

`currentRate` stays as a derived display string during migration.

### 3.5 Structured MAR columns (`medication_administration`)

| Column | Purpose |
|---|---|
| `event_type` | start, titrate, pause, resume, bagChange, stop, bolusStart, bolusComplete, volumeCheck, transfusionStart, transfusionComplete, reaction |
| `rate_ml_per_hr` | Numeric rate |
| `volume_ml` | Volume for this event |
| `bag_volume_ml` | Bag size at bag change |
| `lot_number` | Batch; albumin |
| `blood_unit_number` | Blood unit |
| `line_site` | Where the line is |
| `device` | Pump or channel |

The existing `witness_id` carries the second nurse. The therapy category is
**not** copied onto the MAR row; it is read from the order.

### 3.6 `fluid_products` master data (replaces the hard-coded catalogue)

`name, therapy_category, fluid_class, sodium_mmol_l, potassium_mmol_l,
chloride_mmol_l, glucose_g_l, osmolarity, available_volumes_ml[],
is_active`.
- Edits go through the existing master-data audit trail.
- Seed it with the ICRC field formulary and the task-spec presets:
  - 0.9% NaCl, including a +20 mmol KCl version;
  - D5W / 0.45% NaCl;
  - Ringer's lactate / Hartmann's;
  - D10;
  - gelatin;
  - albumin 5%, 20% and 25%;
  - whole blood, PRBC, FFP, platelets, cryoprecipitate.

---

## 4. Prescribing UX

This covers `unified_medication_form_dialog.dart` **and** `clinical_plan_form.dart`,
because plans create medication orders too.

### 4.1 Therapy-category toggle

A segmented control at the top of the form:
`[ 💊 Medication ] [ 💧 IV Fluid Therapy ] [ 🩸 Blood & Colloids ]`.

- **Medication** keeps today's form and adds `diluent_volume_ml` for
  intermittent IV doses.
- **IV Fluid Therapy** opens purpose buttons: Maintenance, Resuscitation / Bolus,
  Replacement, Deficit, Line Patency.
- **Blood & Colloids** offers the blood components (§4.4) and albumin / synthetic
  colloids (saved as `ivFluid` + `volumeExpansion`).

### 4.2 Purpose panels and calculators

| Purpose | Panel | Calculator |
|---|---|---|
| Maintenance | Product preset, additives, rate (mL/h), shown as mL/24 h | Holliday–Segar 4-2-1 mL/kg/h (paediatric); 25–30 mL/kg/day (adult) |
| Bolus | Product, volume **or** mL/kg, duration (15–30 min presets), repeats, reassessment criteria | Volume = `doseMlPerKg × weight`; **pump rate = volume × 60 ÷ duration** (mL/h) |
| Replacement | Product, output source, ratio, window | Live preview: "last 4 h NG output 320 mL → replace 320 mL" |
| Deficit | % dehydration, over 24/48 h, plus maintenance | `% × kg × 10` mL, split over the chosen period |
| Line patency | Product, fixed low rate | — |
| Albumin / colloid | Product (5% / 20% / 25%), volume or grams, indication | Post-paracentesis: 6–8 g albumin per litre drained |

### 4.3 Weight dependency

Weight-based calculations use the latest weight, the same source the balance
widget's `_getLatestWeight()` uses.
- The weight and its timestamp are saved on the order.
- If the weight is missing or stale (over 7 days), the calculation is blocked
  until the clinician enters an estimate, which sets `weightEstimated`.

### 4.4 Blood product fields

| Field | Values / rule |
|---|---|
| Component | PRBC, FFP, platelets, cryoprecipitate, whole blood (includes fresh whole blood from a walking blood bank) |
| Amount | Units, or volume in mL |
| Crossmatch status | Crossmatched / type-specific / emergency uncrossmatched O-neg. Emergency release requires a reason, and crossmatch is completed afterwards. |
| ABO/Rh requirement, crossmatch ID | Free text / ID |
| Filter | Blood-giving set required (default on) |
| Duration | Per unit; **must not exceed 240 minutes**. The rate calculator shows mL/h for the chosen duration and blocks longer ones. |
| Indication, consent | Required |
| Massive transfusion protocol | An order set that releases 1:1:1 packs |

### 4.5 Inline safety checks

- **Cumulative context:** the last 24 h of input, output and net balance.
- **Ceiling:** warn when projected 24 h input would exceed a threshold, or when
  `maxTotalVolumeMl` would be passed.
- **Hypotonic maintenance in children:** warn, because of the hyponatraemia risk.
- **HES:** hard warning with a written justification (contraindicated in sepsis,
  AKI and critical illness; withdrawn in many markets). Gelatins get a soft note.
- **Potassium additives:** enforce maximum concentration and rate
  (e.g. ≤ 40 mmol/L peripheral, ≤ 10 mmol/h without monitoring).
- **Duplicates:** warn about a second active maintenance fluid.

### 4.6 Templates

Rewrite the fluid entries in `clinical_plan_templates.dart` with a real
`therapyCategory` + `FluidProfile`, so they no longer rely on `fromPreset`
parsing free text:
- sepsis: bolus, 30 mL/kg over 30 min, reassess, repeat ×2;
- rehydration: maintenance at 125 mL/h.

---

## 5. Transfusion and albumin at the bedside

### 5.1 Blood products, per unit (one MAR event chain per unit)

1. **Independent check by two nurses:** patient ID, ABO/Rh compatibility, unit
   number, expiry. The witness signs as `witness_id`. `transfusionStart` is
   rejected without it.
2. **Baseline vitals**, then start.
3. **15-minute reaction check.** This creates a monitoring task linked to
   `vital_entry` and shows as overdue if missed.
4. **Completion vitals**, with volume given. If the unit has run longer than
   240 minutes, it is flagged.
5. **Reaction pathway:** stop the unit, record the reaction type (febrile,
   allergic, TACO, TRALI, haemolytic) and actions taken, and put a flag on the
   patient record.

### 5.2 Massive transfusion

Released packs are counted per order, so the running ratio of components given is
visible on the MAR.

### 5.3 Albumin

This is the pharmacy / plasma-derivative flow, **not** the blood check:
- the batch (`lot_number`) is required;
- vitals are prompted for 20–25% albumin (fluid overload risk);
- a second nurse is optional, set by ward policy.

---

## 6. MAR changes

This covers `medication_chart_widget.dart` and `infusion_action_dialog.dart`.

### 6.1 Badges and a Fluids section

Each order carries a pill: `[💧 Maintenance Fluid]`, `[⚡ Fluid Bolus]`,
`[🔁 Replacement]`, `[🩸 Transfusion]`, `[Albumin]`.

A **Fluids** section replaces the generic "Continuous Infusions" block
(`medication_chart_widget.dart:2374`), grouped by purpose:
- **Running infusions:** bag progress bar and projected empty time, with a
  bag-change prompt 30 minutes before.
- **Boluses:** an in-progress timer, then **one-tap "Record Bolus Completed"**
  (actual volume and duration, prefilled from the order). This creates a
  **reassess** task (MAP, HR, CRT, crackles; repeat yes/no).
- **Replacement due:** a task per window, prefilled with the computed volume.
- **Transfusions:** per-unit status with the vitals checklist.

### 6.2 Volume accrual

Volume for a continuous infusion is the sum, over running segments, of
`rate_ml_per_hr × elapsed time`. Pauses add nothing, and titrations start a new
segment.
- It is calculated server-side at each posting (§7.1).
- A `volumeCheck` event lets the nurse enter the pump reading. The reading
  **overrides** the estimate for that interval, and the difference is kept for
  audit.

### 6.3 Server functions (one transaction each)

- `record_infusion_event(order_id, event_type, …)`:
  1. insert the MAR row;
  2. calculate volume from `accruedUntil` to the event time;
  3. update `infusion_state`;
  4. post the linked `fluid_records` row;
  5. log the order action.
- `record_administration(...)`: discrete doses and bolus / transfusion events,
  posting under the rules in §7.1.
- `amend_administration(...)`: amends or cancels the linked `fluid_records` row
  in the same transaction.

These replace the separate client writes in `recordContinuousInfusionAction`,
`recordAdministration` and `amendAdministration`. The controller calls the
function and nothing else.

---

## 7. Fluid balance

### 7.1 Posting rules (the single source of "when is volume counted")

| Order / event | Posts | Balance category | When |
|---|---|---|---|
| Discrete IV fluid dose (`ivFluid`, not bolus) | Volume given | `ivFluid` | Dose marked given / delayed |
| **Bolus** | Actual volume | `ivFluid` | **`bolusComplete` only.** `bolusStart` posts nothing. |
| Continuous fluid (maintenance, deficit, line patency, PN) | Volume since `accruedUntil` | `ivFluid` / `parenteralNutrition` | Every titrate, pause, bag change, stop or volume check, **plus hourly accrual** |
| Continuous drug infusion (`medication`) | Volume since `accruedUntil` | `medicationFluid` | Same as above |
| Replacement dose | Computed volume | `ivFluid` | Dose marked given |
| Blood unit | Volume given | `bloodProduct` | `transfusionComplete`, or `reaction` with the partial volume |
| Albumin / colloid | Volume given | `ivFluid` (class recorded) | Given, or bolus complete |
| Intermittent IV drug with `diluent_volume_ml` | Diluent volume | `medicationFluid` | Dose given (can be switched off per ward) |
| Theatre (surgical case closed) | Anaesthesia totals by class, plus losses as output | `ivFluid` / `bloodProduct` / outputs | Case closure |
| MAR amendment / cancellation | Updates or cancels the linked row | — | Same transaction |

**Hourly accrual.** A `pg_cron` job, `accrue_running_infusions()`, posts every
running infusion's volume up to the top of each hour. This matches hourly
input/output charting, and it means a 24-hour bag with no events still shows up
in the balance. The widget also shows a **provisional** "running since last
posting" row that is calculated on screen and never stored.

### 7.2 Integrity constraints

- `fluid_records.medication_administration_id`: unique where not null.
- Automatic postings carry `covers_from` / `covers_to`. An exclusion constraint
  (`btree_gist`) forbids overlapping intervals for the same `medication_order_id`,
  so an event posting and the hourly job can never both count the same minutes.
- If a manual `ivFluid` entry is made while an active fluid order exists, warn
  that it is probably a duplicate.

### 7.3 Widget (`fluid_balance_widget.dart`)

- **Source badges** next to automatic entries (`[MAR]`, `[Infusion]`,
  `[Transfusion]`, `[Theatre]`). Tapping one opens the source MAR event.
- Input is split into crystalloid / colloid / albumin / blood / oral / enteral /
  PN / drug diluent.
- It shows 24 h and **cumulative since admission** alongside the existing urine
  mL/kg/h figure, plus a cumulative positive-balance alert.
- Streams stay memoised in the controller (`selectedEncounterFluidRecords`). No
  new stream or state change inside `Obx` builders.

---

## 8. Database migrations

Each migration is re-runnable: enum creation is guarded in `do $$ … $$`
blocks, and columns and indexes use `if not exists`. Postgres enums and
jsonb check constraints are tested against the Dart enums in both directions (§10).

1. **Enums:**
   - `therapy_category` (medication, ivFluid, bloodProduct);
   - `infusion_event_type`;
   - `fluid_record_source` (manual, mar, infusion, transfusion, theatre).
2. **`medication_orders`:**
   - `therapy_category not null default 'medication'`;
   - `fluid_profile jsonb`;
   - `diluent_volume_ml numeric`;
   - check constraints:
     - `fluid_profile->>'purpose'` and `->>'fluidClass'` must be from the allowed lists;
     - `ivFluid` / `bloodProduct` require a profile;
     - `bloodProduct` requires `blood` with `maxDurationMinutes <= 240`;
     - bolus schedules require `bolusDurationMinutes`.
3. **`medication_administration`:** the columns in §3.5.
4. **`fluid_records`:**
   - `medication_order_id` and `medication_administration_id` (FKs);
   - `source not null default 'manual'`;
   - `fluid_class`;
   - `covers_from`, `covers_to`;
   - the unique index and exclusion constraint from §7.2.
5. **`fluid_products`** table with seed data.
6. **`transfusion_observations`**: administration_id, timepoint (baseline / 15 min /
   completion), vitals_id, reaction jsonb.
7. **Server functions:** `record_infusion_event`, `record_administration`,
   `amend_administration`, `accrue_running_infusions`, and the `pg_cron` schedule.
8. **Backfill:**
   - Continuous orders with unit `mL`, dosing unit `mL/hr` and a crystalloid name
     become `ivFluid` + `maintenance`, with a best-guess fluid class.
   - Everything else stays `medication` with a null profile.
   - Existing manual `fluid_records` get `source = 'manual'`.

---

## 9. Phasing

| Phase | Scope | Value |
|---|---|---|
| **0 — Fixes (small, now)** | Stop the template bolus / rate orders becoming Q24H. Make `totalVolumeInfusedMl` accrue. Wrap infusion events in one server function. | Removes live clinical-safety defects |
| **1 — Data model and balance posting** | `therapy_category`, `fluid_profile`, MAR columns, `fluid_records` links and constraints, posting rules (§7.1), hourly accrual, source badges | The balance becomes truthful; ends double entry |
| **2 — Prescribing** | Category toggle, purpose panels, calculators, `fluid_products`, blood fields, safety checks, template rewrite, `clinical_plan_form.dart` | Correct, weight-based orders |
| **3 — MAR** | Badges, Fluids section, bag projection, bolus completion and reassessment, replacement tasks, pump volume checks | Bedside workflow |
| **4 — Transfusion and albumin** | Two-nurse check, vitals checklist, 240-minute limit, reactions, MTP, albumin batch tracking | Blood safety and traceability |
| **5 — Integration** | Theatre import, cumulative alerts, reports | Continuity across wards and theatre |

### Phase 0 status: implemented 2026-09-11 (not yet committed or deployed)

- **Templates.** `MedicationSchedule.fromPreset` reads "…bolus" as one dose
  and "N mL/hr" as a continuous infusion. `toMedicationOrder` gives any one-off
  schedule a single-dose course, and places new continuous orders on hold
  until a nurse starts them.
- **Volume.** `infusion_state` now carries `rateMlPerHr` and `runningSince`.
  Every infusion event adds rate × time to `totalVolumeInfusedMl`
  (`MedicationInfusionState.mlPerHour` / `totalVolumeAt`), and the infusion
  card shows the total.
- **One transaction.** The server function `record_infusion_event` (migration
  `20260911150000`) replaces the three client writes. It runs with elevated
  rights and checks `administer_medication` itself. This also fixes a
  separate defect: nurses lack `modify_medication_order`, so RLS had been
  silently dropping their order updates.
- **Known gaps, for Phase 1:**
  - Rates with no mL/hr equivalent (e.g. mcg/kg/min) count nothing.
  - Infusions already running at deploy start counting from their next event.
  - A quick-titrate or plan adjust that creates a new order version doesn't
    carry the running segment over.
  - The migration has not yet been run against a database.

### Phase 1 status: implemented 2026-09-11 (not yet committed or deployed)

- **Data model.**
  - `medication_orders` gains `therapy_category` (text with a check, nullable
    so older clients' inserts still succeed), `fluid_profile` and
    `diluent_volume_ml`.
  - The MAR gains `event_type`, `rate_ml_per_hr`, `volume_ml`,
    `bag_volume_ml`, `lot_number`, `blood_unit_number`, `line_site` and
    `device`.
  - `fluid_records` gains `medication_order_id`,
    `medication_administration_id` (unique), `source`, `fluid_class` and
    `covers_from`/`covers_to`. An exclusion constraint stops two active
    entries counting the same minutes of one infusion.
  - All in migration `20260911160000`. Dart: `fluid_therapy.dart`,
    `fluid_posting.dart`.
- **Posting (§7.1).**
  - One-off and scheduled doses post through triggers on the MAR insert: a
    fluid or blood dose in plain mL, or a drug's diluent. Status amendments
    cancel or restore the entry.
  - Continuous infusions post in `record_infusion_event` and in
    `accrue_running_infusions()`, which is scheduled hourly only where
    `pg_cron` is available. An event charted late takes back what the
    hourly count booked past it.
  - Posted entries can't be edited or deleted by hand.
- **Balance screen.** Source badges and a lock on posted entries; a "Running
  Now" card with provisional volumes; a duplicate warning on manual IV
  fluid or blood entries.
- **Tagging.** The order-set fluids and the form's "Maintenance 0.9% Saline"
  preset are tagged. Existing orders are backfilled by name, route and unit.
- **Known gaps, for Phase 2 and after:**
  - The form sets `therapy_category` only through that one preset;
    everything else is a medication until the Phase 2 toggle.
  - Weight-based doses (30 mL/kg) post nothing until the weight is on the
    order.
  - A bolus posts when it's recorded as given; the start/complete split is
    Phase 3.
  - Amending an infusion event's MAR status doesn't adjust
    `totalVolumeInfusedMl`.
  - The migration has not been run against a database.

### Phase 2a status: implemented 2026-09-11 (not yet committed or deployed)

Phase 2 is split: **2a** is prescribing, done here. **2b** is the
`fluid_products` master-data table and its admin screen, which will replace
the built-in list.

- **Toggle.** The medication form opens with Medication / IV Fluid Therapy /
  Blood & Colloids. It is fixed once an order exists. Each fluid mode replaces
  the form's body with `FluidOrderPanel` (`fluid_order_panel.dart`), whose
  draft becomes the order. The plan form gets this through the same dialog.
- **Purposes and calculators** (`fluid_calculators.dart`):
  - maintenance, with Holliday–Segar and adult 25 mL/kg/day suggestions;
  - bolus, by volume or mL/kg over 15/30/60 min, showing the pump rate;
  - replacement, with a preview from charted output;
  - deficit (% × kg × 10 over hours);
  - line patency;
  - albumin/colloid, with a helper for albumin after paracentesis;
  - transfusion: component, units, time per unit, crossmatch status including
    emergency O-neg, filter, indication and consent.
- **Weight.** The latest weight comes from anthropometrics or vitals, or an
  estimate is entered. It is saved on the order with its time and an
  "estimated" flag.
- **Safety checks** (`FluidSafety`):
  - Blocking: incomplete orders; mL/kg with no weight; HES without a
    justification; blood over 240 minutes a unit, without consent or an
    indication, or emergency blood without a reason.
  - Warnings: hypotonic maintenance in a child; potassium over 40 mmol/L or
    10 mmol/hr; projected 24-hour intake over 50 mL/kg (or 4 L); a second
    maintenance fluid; a stale weight.
- **Database.** Migration `20260911170000` enforces 1–240 minutes per unit on
  blood orders that carry blood details.
- **Known gaps:**
  - A bolus is saved as a one-off dose that carries its duration in the
    profile. `ScheduleKind.bolus` waits for Phase 3's MAR work.
  - Replacement doses are prescribed with an estimated first dose; the MAR
    task that fills each dose from charted output is Phase 3.
  - The fluid list is built in until Phase 2b.

### Phase 2b status: implemented 2026-09-11 (not yet committed or deployed)

- **`fluid_products` table** (migration `20260911180000`):
  - one row per fluid, colloid or blood component, with its class, blood
    component, bag sizes (or the volume of one unit), albumin concentration,
    HES flag, and electrolytes (Na, K, Cl in mmol/L; glucose in g/L;
    osmolarity);
  - archived with `is_active` rather than deleted, so orders that named a
    withdrawn fluid still find it;
  - `sort_order` sets the order fluids are offered in, and names are unique
    ignoring case;
  - `history` is diverted to `audit_events`, like the other master data;
  - any active user can read it; writing needs `configure_facility`;
  - it streams live, and is seeded with the Phase 2a list.
- **Settings.** An "IV Fluid & Blood Formulary" panel lists the fluids by
  class. With `configure_facility` you can add, edit, archive and reactivate
  them; edits and archiving need a reason, and edits record what changed.
- **Prescribing.** The fluid panel offers the formulary's active fluids
  (`PatientController.offeredFluidProducts`). `FluidFormulary.builtIn` is the
  fallback until the table loads.
- **Known gaps:**
  - The blood-duration check and the posting rules key on the fluid class on
    the order, not on the formulary row, so editing a formulary fluid doesn't
    change orders already placed. This is deliberate.
  - The migration has not been run against a database.

### Phase 3a status: implemented 2026-09-11 (not yet committed or deployed)

Phase 3 is split: **3a** covers bags, boluses and badges, done here. **3b**
covers pump volume checks and replacement-dose tasks (below).

- **Bags.** `infusion_state` keeps `bagVolumeMl`, and `bagStartedTotalMl`, the
  running total when the bag went up. `record_infusion_event` sets them at the
  first start and at each bag change, and every other event and the hourly
  count carry them forward (migration `20260911190000`). The infusion dialog's
  bag size now defaults to the order's own volume, or its carrier bag's.
- **Fluids section on the MAR** (`fluid_mar_section.dart`). For each running
  or paused fluid it shows:
  - a bag progress bar;
  - "about HH:mm" for when the bag will run out;
  - a "Change bag" prompt 30 minutes before, and a warning if the bag should
    already be empty.
- **Boluses:**
  - A bolus is started ("Start bolus"), then completed ("Record completed"),
    with the volume actually given and a reassessment: response, MAP, heart
    rate, CRT, lung crackles.
  - Only the completion puts volume into the balance and counts as a dose.
  - A bolus order ends once the first bolus and any repeats allowed are
    given, so "may repeat ×2" stays open for the repeats, like an as-needed
    order.
  - Boluses leave the one-off (STAT) task list.
- **Badges.** Fluid orders carry a purpose badge (Maintenance Fluid, Fluid
  Bolus, Replacement, Transfusion, Albumin, and so on).
- **Decision:** there is no `ScheduleKind.bolus`. A one-off order whose
  profile purpose is bolus or volume expansion is enough (`BolusProgress`).
- **Known gaps:**
  - Infusions already running before this build have no bag until their next
    bag change.
  - The Fluids section sits above the Continuous Infusions section rather
    than replacing it; a fluid's start, titrate, pause and stop controls stay
    there.
  - Pump volume checks and replacement tasks are Phase 3b; transfusion
    bedside steps are Phase 4.
  - The migration has not been run against a database.

### Phase 3b status: implemented 2026-09-11 (not yet committed or deployed)

- **Pump volume checks** (migration `20260911200000`):
  - Each bag row in the Fluids section has a "Pump reading" button. The
    nurse enters the pump's volume infused for the current bag; the dialog
    shows the estimate and the correction it will make, and warns when the
    reading is more than the bag holds.
  - `record_infusion_event` takes it as `p_next_state.pumpReadingMl` (a
    `volumeCheck` MAR event). The bag's total becomes the reading, and this
    bag's postings take up the difference: added onto the latest, or taken
    off the latest first. The MAR record carries the volume the event added
    and notes the reading, the estimate and the difference.
  - `infusion_state` keeps `bagStartedAt`, so a reading touches only the
    current bag's postings. A bag hung before this build has none; a
    reading on it is refused until its next bag change.
  - The infusion is left as it was: same status, rate and bag.
- **Replacement doses** (`ReplacementDose` in `fluid_mar.dart`):
  - Each dose replaces the losses of the order's output (NG, drain, stoma,
    stool, …) charted in the window before it: after the previous dose, up
    to and including this one, so a loss is replaced once. Volume = losses
    × ratio.
  - The Fluids section shows the next dose: the losses so far, or, once
    due, what to give, with "Give replacement". Tapping the dose in the
    scheduled grid opens the same dialog, prefilled with the computed
    volume, which the nurse can change.
  - The volume given posts to the balance as a MAR dose. With nothing to
    replace (0 mL), the dose is recorded as held, "no losses to replace".
  - `MedicationController` now follows the encounter's fluid records for
    this.
- **Known gaps:**
  - The MAR's own dose dialog still shows the estimated first dose for a
    replacement order reached another way (e.g. from the occurrence
    details); the grid and the Fluids section use the computed volume.
  - The migration has not been run against a database.

### Phase 4a status: implemented 2026-09-11 (not yet committed or deployed)

Phase 4 is split: **4a** is the blood unit at the bedside, done here. **4b**
is albumin (batch required, vitals prompted for 20-25%) and the massive
transfusion order set.

- **Per unit** (`TransfusionProgress` in `transfusion.dart`), in the Fluids
  section of the MAR, one unit at a time:
  1. **Check & start unit.** Unit number; four checks both nurses confirm
     (identity, ABO/Rh against the order's requirement, unit number against
     the compatibility label, expiry and bag); the second nurse, chosen from
     staff other than the signed-in user; baseline BP, HR and temperature
     (RR and SpO2 optional). The start is a `transfusionStart` MAR record
     with `witness_id` and `blood_unit_number`; it posts no volume.
  2. **15-minute check.** Vitals. Shown as due from 15 minutes and red once
     overdue (after 20).
  3. **Complete unit.** Volume given (prefilled with the volume of a unit)
     and completion vitals. The `transfusionComplete` record posts the
     volume to the balance as a blood product. A unit that ran past the
     order's time limit is flagged on the MAR and in the row.
  4. **Reaction**, at any point, or from the 15-minute or completion
     dialog's "signs of a reaction": the kind (febrile, allergic,
     anaphylaxis, TACO, TRALI, haemolytic, other), signs, actions taken,
     the volume that ran in, and vitals. The `reaction` record posts only
     that volume, and the order goes on hold for a doctor to review; no
     further unit can start on it.
  - The order ends when every unit ordered is completed or stopped.
  - Blood orders leave the one-off (STAT) task list.
- **Observations** (migration `20260911210000`): `transfusion_observations`
  keeps each step's vitals (a `vitals` row), linked to the unit's start,
  and a reaction's details. `record_transfusion_event` writes the vitals,
  the MAR record, the observation and the hold in one transaction, and
  checks the second nurse. A check constraint on the MAR rejects a unit
  start without a witness other than the nurse giving it, or without a unit
  number.
- **Past reactions.** The patient's observations are followed across
  encounters; a past reaction shows as a banner on their blood orders.
- **Ratio.** "Blood given: PRBC 4 · FFP 3 · Platelets 1" counts the units
  of each component given this encounter.
- **Known gaps:**
  - The reaction is flagged on the MAR's blood orders, not yet on the
    patient banner or allergy list.
  - The 15-minute check is worked out on screen, not a stored task; it is
    not in the nursing task lists or notifications.
  - Albumin and the massive transfusion order set are Phase 4b.
  - The migration has not been run against a database.

### Phase 4b status: implemented 2026-09-11 (not yet committed or deployed)

- **Albumin** (`AlbuminDose` in `fluid_mar.dart`):
  - An albumin order keeps its strength (`fluid_profile.concentrationPercent`,
    from the formulary; read from its name for older orders), and its badge
    shows it ("Albumin 20%").
  - Starting it asks for the batch number (required) and, if ward policy
    asks, a second nurse (optional). The batch goes on the MAR record's
    `lot_number` and its notes.
  - Completing 20% or 25% albumin requires MAP and heart rate, asks for
    respiratory rate and SpO2, and warns about fluid overload.
  - Migration `20260911220000` refuses a MAR record that gives albumin
    without its batch (other than a bolus's completion, which follows its
    start); the mock does the same.
- **Massive transfusion pack:**
  - A new blood order can be a "Massive transfusion pack (1:1:1)": the
    form releases it as three STAT orders - packed red cells, FFP and
    platelets - with the same units of each, the pack's crossmatch,
    indication, consent and time per unit, at each component's usual
    volume per unit.
  - Each order carries its pack number (`fluid_profile.blood.mtpPack`),
    numbered on from the encounter's earlier packs, and shows it as its
    badge ("MTP pack 2"). Each unit is then given like any other (Phase 4a).
  - The Fluids section counts the packs released alongside the units of
    each component given.
- **Known gaps:**
  - Albumin vitals are recorded in the MAR's reassessment note, not as a
    vitals entry.
  - A pack's number comes from the orders the MAR has loaded; two
    prescribers releasing a pack at the same moment could both number it
    the same. The plan form doesn't see orders staged in other plans.
  - The migration has not been run against a database.

### Phase 5a status: implemented 2026-09-11 (not yet committed or deployed)

Phase 5 is split: **5a** is theatre import and cumulative alerts, done here.
**5b** is the fluid balance report.

- **Theatre import** (migration `20260911230000`, `TheatreFluids` in
  `fluid_integration.dart`):
  - When a surgical case is closed (its status becomes `completed`), the
    anaesthesia record's totals are posted to the ward's fluid balance as
    `[Theatre]` entries, timed at the end of anaesthesia: crystalloids and
    colloids as IV fluid (crystalloids as isotonic crystalloid), blood
    products as blood, and estimated blood loss (category "other") and
    urine as output. Totals of 0 post nothing.
  - `fluid_records.surgery_id` links each entry to its case. Posting first
    cancels the case's earlier theatre entries, so it never counts twice;
    a case taken out of `completed` has its entries cancelled.
  - A database trigger on `actions.status` does this, in the same
    transaction as the status change; the mock does the same.
- **Cumulative alerts** (`FluidBalanceAlerts`), shown as a banner on the
  fluid balance:
  - fluid overload - the stay's balance in litres over the weight in kg,
    x 100 - at 5% (warning) and 10% (severe);
  - with no weight, a balance over +3 L, asking for a weight;
  - urine under 0.5 mL/kg/h over the last 6 hours, once the balance has
    been charted for that long.
- **Prescribing** warns when the patient is already 5% or more fluid
  overloaded this stay.
- **Known gaps:**
  - Theatre colloids aren't told apart (gelatin, albumin); they post with
    no fluid class.
  - Theatre fluids reach the balance at case closure, not while the case
    is running.
  - The alerts are on the fluid balance and in prescribing, not yet in
    notifications.
  - The migration has not been run against a database.

### Phase 5b status: implemented 2026-09-11 (not yet committed or deployed)

- **Fluid balance report** (`FluidBalanceReport` in `fluid_integration.dart`,
  `fluid_balance_report_dialog.dart`), from a "Report" button on the fluid
  balance:
  - One charting day, 07:00 to 07:00 by default (00:00, 06:00 or 08:00 can
    be chosen), stepping back and forward a day at a time.
  - An hourly chart: input (IV, blood, oral/NG, other) and output (urine,
    GI, drain, other) each hour, the hour's balance and the day's running
    balance. Hours not yet reached are left blank.
  - The day's totals: input split into crystalloid, colloid, albumin, IV
    fluid of unrecorded type (hand entries and theatre colloids), blood,
    oral, enteral, parenteral nutrition, drug infusions and diluent, and
    other; output by category.
  - The day's balance, the balance brought forward from earlier in the
    stay, the stay's balance at the day's end, urine output in mL/kg/h over
    the hours passed, fluid overload %, and the alerts of §7.3.
  - A printable page, and "Copy text" for the same report as plain text.
- **Known gaps:**
  - There is no PDF or print button, as for the other printable documents;
    the page is printed from the browser or copied.
  - The report covers the encounter's records only, as the balance does.

## 10. Verification

**Unit tests**
- Volume integration: start → titrate → pause → resume → bag change → stop,
  including a pump reading that overrides the estimate.
- Bolus rate: 500 mL over 30 min = 1000 mL/h. Also covers mL/kg, Holliday–Segar,
  and missing or estimated weight.
- Template conversion: a bolus never produces a scheduled Q24H order.
- Replacement dose from charted outputs, including the window edges.
- Classification: an oral 10 mL syrup never posts as `ivFluid`.

**Widget tests**
- Prescribe and save a bolus, a maintenance fluid, albumin and a PRBC order.
  The 240-minute limit blocks saving a longer transfusion.
- Giving an IV fluid on the MAR creates the `FluidRecord`, with the right volume,
  category and badge, and `FluidBalanceWidget` shows it without manual entry.

**Database tests**
- Posting rules: a bolus posts once, at completion. Hourly accrual plus a
  following event never overlap. Replaying an event does not create a second row.
- Amending or cancelling a MAR event updates or cancels the linked record.
- Rollback: a failure part-way through a server function leaves no partial state.
- Transfusion: start is rejected without a witness, and a reaction stops the
  unit and posts only the partial volume.
- Dart ↔ Postgres enum parity, in both directions.

**Checks**
- `flutter analyze` is clean on all modified files.
- Migrations are applied twice to a fresh database without error.

## 11. Open decisions

**Settled in this merge**
- Fluids are `MedicationOrder` + `therapy_category` + `fluid_profile`.
- The volume source of truth is the rate-segment estimate, posted at events and
  hourly, with pump readings overriding it.

**Still open**
1. **`pg_cron`:** is it enabled on the production Supabase project? If not, the
   fallback is accrual when the MAR or balance opens, plus a nurse-confirmed
   hourly check.
2. **Blood bank scope:** do crossmatch and group live in the lab module? Is
   walking-blood-bank donor tracking in scope?
3. **Drug diluent volumes:** should they count towards balance on every ward, or
   only on paediatric and ICU wards?
4. **Albumin second-nurse check:** optional (as proposed) or mandatory by policy?

## 12. Departures from the task spec

| Task spec | This design | Why |
|---|---|---|
| Controller inserts `FluidRecord` after the MAR write | Server functions post in the same transaction as the MAR write | Stops orphaned or missing balance entries and double posting. Amendments cascade. |
| `order.unit == 'mL'` means IV fluid | Therapy category + route | `mL` also matches oral liquids |
| Diluent parsed from `carrierFluid` | Numeric `diluent_volume_ml` | `carrierFluid` exists only on continuous orders and *is* the bag, so it never fires for single doses and would double-count infusions |
| Continuous volume posted only at bag change, pause or stop | Posted at every event **and hourly**, with numeric rates and non-overlapping intervals | Rates are text today, and a bag with no events would show 0 mL |
| Bolus posts when marked "given" | Posts at `bolusComplete` only | "Given" plus "Completed" would count it twice |
| Two-nurse ABO/Rh check for albumin | Batch tracking; second nurse optional | Albumin has no ABO/Rh compatibility |
| Purpose `titration`; `bloodProduct` as both category and fluid type; no albumin category | Drug infusions are `medication`; blood lives only in `therapy_category`; albumin is `ivFluid` with class `albumin`; `deficit`, `dextrose` and `nutrition` added | Removes overlaps that would misfile balance entries |
| Flat columns on orders **and** MAR | `therapy_category` column; detail in `fluid_profile` jsonb; category not copied onto the MAR | Matches the existing `schedule` / `infusion_state` jsonb convention |
| Not covered | Current defects (Phase 0), weight-based calculators, safety checks, computed replacement, reaction pathway, consent, MTP, formulary table, theatre import | Needed for correct, safe orders |
