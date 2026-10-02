# Blood Bank — Design & Plan

Status: proposal · 2026-09-16

This answers open decision 2 of `fluid-therapy-design.md` §11 — *"do crossmatch
and group live in the lab module? Is walking-blood-bank donor tracking in
scope?"* — with **yes** to both, and sets out the unit registry that the
bedside check in that document's §5.1 was written against but never got.

## Goal

Make a **bag of blood** a real object in the system, from the donor's arm to the
patient's, so that the two-nurse bedside check verifies a fact instead of a
typed string.

Phase 4a built the administration half of transfusion properly: the witness, the
baseline / 15-minute / completion vitals, the reaction pathway. What it has
nothing to check *against* is the unit. `unit_number` is free text with no
referent, so the system cannot tell that a bag exists, is unexpired, passed
screening, or was crossmatched for **this** patient rather than the one in the
next bed. Wrong-unit transfusion is the classic fatal error in a field hospital,
and it lands exactly in that gap.

Every unit is traceable in both directions — donor to recipient for a lookback,
recipient to donor for a reaction investigation — and no unit leaves the fridge
without a server-side compatibility decision.

---

## 1. Where the code is today

| Area | Current behaviour | Evidence |
|---|---|---|
| The unit | Does not exist. The bedside records `unit_number text`, free text, no foreign key. Nothing constrains it to a bag that was ever received. | `20260911210000_transfusion_bedside.sql:30` |
| Blood components | Exist only as *formulary types* — a `fluid_products` row with `component in ('prbc','wholeBlood','ffp','platelets','cryoprecipitate')`. That is a catalogue line, not stock. | `20260911180000_fluid_products.sql:46-48` |
| Patient blood group | `blood_group text` — free text, ABO and Rh not separated, no antibody screen, no second-sample confirmation. | `20260822193100_core_tables.sql:44` |
| Grouping as a lab test | `'Blood group'` is a string in the Hematology list, resulting into `testResults` as free text like any other test. | `clinical_service.dart:625`; `clinical_action_models.dart:282` |
| Crossmatch | Not modelled. The prescribing form has a "crossmatch status" field and a free-text crossmatch ID (`fluid-therapy-design.md` §4.4); nothing produces or validates them. | — |
| Donors | Not modelled. Fresh whole blood from a walking panel is named in the formulary and nowhere else. | `fluid-therapy-design.md` §4.4 |
| Compatibility | No ABO/Rh rule anywhere in the codebase. The bedside check is procedural only: two people read a label. | `20260911210000_transfusion_bedside.sql:77-79, 199-203` |
| Stock, cold chain | Blood is outside the `stock_items` / `stock_movements` ledger. No storage location, no temperature excursion, no 30-minute rule, no expiry, no wastage record. | `20260915100000_ward_stock.sql:47` |
| Traceability | A reaction records the type and actions (`TransfusionReaction`), but cannot name the unit or reach the donation. Lookback is impossible. | `transfusion.dart` |
| Lab portal | Never reads `request.priority`; orders sort by `timestamp` descending only, so a STAT crossmatch sits below a routine order placed a minute later. | `lab_portal_view.dart:158-165`; `clinical_action_models.dart:157` |

What is **already right** and is not re-litigated here: the MAR event chain per
unit, the witness constraint, the 240-minute ceiling, the reaction types
(including TACO and TRALI), and `record_transfusion_event` writing vitals, MAR
record and observation in one transaction.

---

## 2. Design principles

1. **The unit is the aggregate.** A bag has one identity (`donation_number`) and
   one lifecycle. Orders, crossmatches, issues and transfusions all point at it;
   it points at none of them. This is what makes lookback a query rather than a
   reconstruction.
2. **Compatibility is decided on the server, never in the app.** The check runs
   inside the same transaction that reserves or issues the unit, next to the
   other invariants. A client-side check is advisory only and is treated as
   presentation.
3. **The compatibility matrix is master data, not code.** `fluid_products`
   exists because changing a bag size meant a new build. The same argument
   applies with more force to a rule that must be auditable and may be varied by
   policy — a table, edited with `configure_facility`.
4. **Status changes are append-only events.** `blood_unit_events` is the ledger;
   `blood_units.status` is a cached head. This follows `stock_movements`, and it
   is the traceability record a regulator asks for.
5. **Crossmatch is a lab bench, not a new portal.** It is a `laboratory` action
   with a specimen, and it appears in the existing lab portal. A field hospital
   runs one bench with one technician; a separate portal would split their
   worklist.
6. **Emergency release is a supported path, not a broken one.** Uncrossmatched
   O-negative in a haemorrhage is correct practice. The system records an
   authoriser and a reason and moves on; it never blocks.
7. **Reuse the registries that exist.** `stock_locations` for fridges and
   coolers, `staff_badges` for the witness scan, `audit_events` via
   `divert_history_to_audit` for master-data history.

---

## 3. Domain model

### 3.1 ABO and Rh become typed

```dart
enum AboGroup { o, a, b, ab }

enum RhD { positive, negative }

/// A group result that is only trustworthy once confirmed on a second,
/// independently drawn sample (§4.2).
class BloodGroupResult {
  final AboGroup abo;
  final RhD rh;
  final bool antibodyScreenPositive;
  final String? antibodySpecificity; // e.g. 'anti-K'
  final DateTime determinedAt;
  final String determinedById;
  final String specimenId;
}
```

`patients.blood_group text` stays as the historical free-text field and is
displayed as "reported, unconfirmed" until two `BloodGroupResult` rows from
different specimens agree. Nothing is issued group-specific on a reported group
alone.

### 3.2 The unit

```dart
enum BloodComponent { wholeBlood, prbc, ffp, platelets, cryoprecipitate }

enum BloodUnitStatus {
  quarantine,   // received or collected, screening not complete
  available,    // screened, in stock
  reserved,     // held for a patient, crossmatch not yet done
  crossmatched, // compatible with a named patient, held
  issued,       // out of controlled storage, at the bedside
  transfused,   // given — terminal
  returned,     // back in stock within the cold-chain window
  discarded,    // expired, excursion, breakage, or post-issue timeout — terminal
}
```

| Field | Notes |
|---|---|
| `donation_number` | Unique. ISBT 128 where the supplier uses it; the local sequence for a walking-panel collection. |
| `component`, `abo`, `rh` | Typed, from §3.1. |
| `volume_ml`, `collected_at`, `expires_at` | Expiry is component-dependent (§3.4). |
| `donor_id`, `donation_id` | Null for a unit received from an external supplier under an agreement that withholds donor identity; then `supplier_ref` carries the traceability handle. |
| `screening` | jsonb: HIV, HBsAg, HCV, syphilis, malaria — result, method, date, operator. A unit leaves `quarantine` only when every mandatory assay is non-reactive. |
| `location_code` | References `stock_locations`. Fridges and coolers are registered there with `kind = 'bloodbank'`. |
| `reserved_for_patient_id` | Set with `reserved` / `crossmatched`, cleared on release. |
| `status` | Cached head of `blood_unit_events`. |

### 3.3 Compatibility, as a table

Red cells and plasma run **opposite** directions, which is precisely the rule a
tired technician at 03:00 inverts. It is stated once, as data:

| Component | Recipient | Acceptable donor ABO |
|---|---|---|
| PRBC / whole blood | O | O |
| | A | A, O |
| | B | B, O |
| | AB | AB, A, B, O |
| FFP / cryoprecipitate | O | O, A, B, AB |
| | A | A, AB |
| | B | B, AB |
| | AB | AB |
| Platelets | any | ABO-identical preferred; any ABO permitted with a recorded reason |

RhD, applied on top: an RhD-negative recipient receives RhD-negative cellular
components. Where the recipient is female and of childbearing potential, this is
a **hard** rule — an RhD-positive unit is refused outright rather than warned
about. Otherwise, in a declared shortage, it is an override with an authoriser.
Plasma carries no red cells and is not RhD-constrained.

Seeded into `blood_compatibility` as `(component, recipient_abo, donor_abo,
recipient_rh, donor_rh, allowed, requires_override)`. `check_compatibility()`
reads the table; nothing reads a hard-coded matrix.

### 3.4 Shelf life and the cold chain

| Component | Storage | Shelf life |
|---|---|---|
| Whole blood / PRBC | 2–6 °C | 35 days (CPDA-1); 42 with additive solution |
| Fresh whole blood (walking panel) | 20–24 °C, unagitated | 24 hours — the field case |
| FFP | ≤ −25 °C | 36 months frozen; 24 h at 2–6 °C after thaw |
| Platelets | 20–24 °C, agitated | 5 days |
| Cryoprecipitate | ≤ −25 °C | 36 months; 4 h after thaw |

Two rules fall out and are enforced in the database, not the UI:

- **The 30-minute rule.** A unit `issued` and not started within 30 minutes is
  either returned (`returned`) or discarded. `return_blood_unit` refuses a
  return outside the window and forces `discarded` with reason
  `coldChainExcursion`.
- **The 240-minute rule** already exists on the order; it is now also checked
  against the unit, so a bag hung at the limit cannot be recorded as completed
  four hours later without a flag.

### 3.5 Donors and the walking panel

Fresh whole blood from a pre-screened on-call panel is the real supply in most
deployments, so this is modelled rather than assumed away.

```dart
class BloodDonor {
  final String id;
  final String name;
  final AboGroup abo;
  final RhD rh;
  final DateTime? lastDonationAt;
  final bool isDeferred;
  final String? deferralReason;
  final DateTime? deferredUntil;
  final String? contact;
}
```

`next_eligible_at` is derived — 90 days for whole blood by default, held as
facility configuration. The panel view lists eligible donors by group so that a
call-out for two O-negatives is one query, not a paper list. Deferral is
permanent or time-bounded, and a deferred donor never appears in a call-out.

**Donor identity is personal data.** The panel is readable only with a new
`manage_blood_bank` permission, not by every active user, and a donor row is
never joined into anything a clinician sees at the bedside.

---

## 4. The bench

### 4.1 Grouping and crossmatch as lab actions

Both are `laboratory` actions, so they inherit the plan linkage, priority,
notifications and RBAC that already exist:

- **Group & screen** — a specimen, an ABO/Rh result, an antibody screen. Writes
  a `BloodGroupResult`.
- **Crossmatch** — a specimen, a set of candidate units, and a result per unit.
  On a compatible result the unit moves to `crossmatched` and is held for that
  patient.

Results are discrete rows, not the free-text `testResults` map. Grouping is the
worst possible fit for prose: `"A+"`, `"A pos"` and `"A POS"` are three values
to a string comparison and one to a technician.

### 4.2 The two-sample rule

A patient's ABO is confirmed by two results from **independently drawn**
specimens before group-specific blood is issued electronically. With one result,
the options are O-negative red cells / AB plasma, or an override. This is the
single control that catches a mislabelled tube, which is the most common route
to a fatal wrong-unit transfusion — the check at the bedside is the last barrier,
not the first.

### 4.3 Specimen states in the portal

Crossmatch needs a tracked specimen, so the lab status vocabulary gains
`collected` and `received` between `requested` and `completed`. The column is
free text by design (`20260822193400_actions_and_fluids.sql:31`), so this is a
vocabulary change rather than a migration of shape.

This also fixes an unrelated complaint: a clinician chasing a result can see
whether the hold-up is phlebotomy or the bench.

### 4.4 Portal changes this requires

- Sort by priority, then oldest-first. A STAT crossmatch outranks a routine CBC.
- A blood filter; a pending-crossmatch count. (Now the Blood bank bench in the
  Requests toolbar: the separate chip tested the same thing and was removed.)
- Waiting time per row, escalating past a per-priority threshold.
- Specimen expiry on screen: a crossmatch specimen is valid 72 hours (3 days) if
  the patient has been transfused or pregnant within 3 months. An expired
  specimen invalidates the crossmatch and the units fall back to `available`.

---

## 5. Issue, and the bedside interlock

### 5.1 Issue

`issue_blood_unit(unit_id, patient_id, destination)` in one transaction:

1. The unit is `crossmatched` for this patient — or the release is an emergency
   (§6).
2. Not expired; screening complete and non-reactive.
3. `check_compatibility()` passes against the patient's confirmed group.
4. The crossmatch specimen is still in date.
5. Writes the event, sets `issued`, stamps `issued_at` for the 30-minute clock.

Any failure names the reason. The technician sees "unit expired 2 days ago", not
a constraint violation.

### 5.2 The interlock

This is the point of the whole document. `transfusion_observations.unit_number
text` becomes `blood_unit_id uuid references public.blood_units (id)`, and
`record_transfusion_event` refuses a `transfusionStart` unless:

- the unit's status is `issued`;
- `reserved_for_patient_id` equals the patient on the order;
- `expires_at` is in the future;
- `check_compatibility()` passes;
- the witness is present and distinct from the administering nurse — the rule
  already enforced at `20260911210000_transfusion_bedside.sql:77-79`.

The project already ships `mobile_scanner: ^7.4.1` and `qr_flutter: ^4.1.0`, and
`staff_badges` already carries a scannable badge number
(`20260912500000_staff_badges_and_pins.sql:43`). So the bedside flow is: scan
the patient wristband, scan the unit, scan the witness badge. Three scans, and
the five checks above run server-side before the bag is spiked.

That converts phase 4a's check from two people reading a label aloud into an
interlock that a tired nurse cannot talk their way past. The manual path stays,
for a torn label or a dead scanner, and is recorded as a manual verification with
both names.

---

## 6. Emergency release and massive transfusion

### 6.1 Emergency release

`emergency_release(patient_id, component, count, reason, authoriser_id)` issues
group O RhD-negative red cells (or AB plasma) without a crossmatch. It always
succeeds if stock exists. It records the authoriser and reason, raises a
`critical` notification to the lab, and creates a **retrospective crossmatch**
action so the compatibility work is completed behind the patient rather than in
front of them.

Where O-negative is exhausted, O-positive to a male or a woman past childbearing
age is the documented fallback, as one more override with a reason.

### 6.2 Massive transfusion

An MTP activation releases packs in a fixed ratio — 1:1:1 red cells, plasma,
platelets by default, as facility configuration. The pack is a set of units
reserved together. The running ratio given is already visible on the MAR
(`fluid-therapy-design.md` §5.2); it now resolves to real units, so the
technician preparing the next pack can see what has actually gone in.

---

## 7. Traceability, lookback and wastage

Because every state change is an event row, four questions that are currently
unanswerable become single queries:

1. **Lookback.** A donor later tests positive → every recipient of every unit
   from that donation.
2. **Reaction investigation.** A recipient reacts → the unit, the donation, the
   donor, the crossmatch, who issued it, who hung it, and every other unit from
   the same donation.
3. **Wastage.** Units discarded by reason and location, which is the number that
   actually changes ordering behaviour in a field hospital.
4. **Fate of every unit received.** Required for a blood-supply agreement with a
   national service, and the thing nobody can produce from paper.

A reaction (`TransfusionReactionType`, already defined) additionally sets a flag
on the patient record so their next crossmatch carries the history, and — for a
haemolytic or anaphylactic reaction — quarantines the remaining units from the
same donation pending investigation.

---

## 8. Database migrations

Each migration is re-runnable: tables and indexes use `if not exists`,
constraints are guarded in `do $$ … $$` blocks. Dart enums are tested against
their check constraints in both directions (§10).

1. **`blood_donors`, `blood_donations`** — the walking panel and its
   collections. RLS: read and write with `manage_blood_bank` only.
2. **`blood_units`** — §3.2. `donation_number` unique;
   `location_code references stock_locations (code)`; check constraints binding
   `status` to the fields it requires (`reserved`/`crossmatched` require
   `reserved_for_patient_id`; `issued` requires `issued_at`; `discarded`
   requires a reason).
3. **`blood_unit_events`** — append-only: unit, from-status, to-status, actor,
   reason, timestamp, and the patient where one is involved. No update or delete
   policy.
4. **`blood_compatibility`** — §3.3, seeded, `configure_facility` to write,
   history diverted by `divert_history_to_audit`.
5. **`patient_blood_groups`** — the typed results of §3.1, with the two-sample
   rule as a view (`patient_confirmed_group`).
6. **`stock_locations`** — add `'bloodbank'` to the `kind` check.
7. **`transfusion_observations`** — add `blood_unit_id uuid references
   public.blood_units (id)`. Backfill by matching `unit_number` where it
   resolves; leave null where it does not, and keep `unit_number` as the
   historical record. New rows require the FK.
8. **Server functions** — `check_compatibility`, `reserve_blood_unit`,
   `record_crossmatch`, `issue_blood_unit`, `return_blood_unit`,
   `emergency_release`, `activate_mtp`, `discard_blood_unit`; and the additional
   guards inside `record_transfusion_event` (§5.2).
9. **Permissions** — `manage_blood_bank`, `issue_blood`, `access_blood_bank`
   added to the permission array; granted to admin and labTech, with `issue_blood`
   also available to a nurse role where a facility runs issue from the ward
   fridge.
10. **`pg_cron`** — an hourly sweep expiring units and flagging issued units past
    the 30-minute window. Where `pg_cron` is unavailable (the same open question
    as `fluid-therapy-design.md` §11.1), the sweep runs when the blood bank view
    opens.

---

## 9. Phasing

| Phase | Scope | Value |
|---|---|---|
| **0 — Portal triage (small, now)** | Priority sort and badge, waiting time, blood filter chip. No schema change. | STAT crossmatches stop being buried |
| **1 — The unit registry** | `blood_units`, `blood_unit_events`, `stock_locations` kind, receive / discard / expiry sweep, a stock view by component and group | Stock becomes visible and countable |
| **2 — Typed group and the bench** | `patient_blood_groups`, `blood_compatibility`, discrete group & screen results, two-sample rule, specimen states | Compatibility becomes decidable |
| **3 — Crossmatch and issue** | `record_crossmatch`, `reserve_blood_unit`, `issue_blood_unit`, `return_blood_unit`, specimen validity | Units are held for a named patient |
| **4 — The interlock** | `blood_unit_id` FK, the five checks in `record_transfusion_event`, the three-scan bedside flow | **The safety objective of this document** |
| **5 — Emergency and MTP** | `emergency_release`, retrospective crossmatch, MTP packs and running ratio | Haemorrhage is supported, not blocked |
| **6 — Donors and traceability** | `blood_donors`, `blood_donations`, walking-panel call-out by group, lookback, reaction quarantine, wastage report | Supply and regulatory reporting |

Phase 0 is independent and can ship immediately. Phases 1–4 are the spine and
should ship in order; **shipping 1–3 without 4 leaves the bedside exactly as
unsafe as it is today**, with a fuller database behind it. Phases 5 and 6 are
separable and can follow on their own schedule.

---

## 10. Verification

**Unit tests**
- Compatibility, exhaustively: all 4 × 4 ABO pairs × 5 components × RhD, against
  the seeded table. The plasma direction is asserted separately from the red-cell
  direction, because inverting one is the error the table exists to prevent.
- RhD-negative female of childbearing potential: refusal, not a warning.
- Shelf life per component, including fresh whole blood at 24 hours.
- The 30-minute rule at the boundary: 29 minutes returns, 31 discards.
- Two-sample rule: one result permits O-negative only; two agreeing results
  permit group-specific; two disagreeing results lock the patient and raise a
  critical alert.

**Widget tests**
- The three-scan bedside flow completes; a unit reserved for another patient is
  refused with a named reason, not a generic error.
- Manual fallback records both names and is marked as a manual verification.
- The portal sorts a STAT crossmatch above an older routine order.

**Database tests**
- `issue_blood_unit` refuses an expired, unscreened, or otherwise-reserved unit.
- `record_transfusion_event` refuses a start where any of the five checks fails,
  and leaves no partial state.
- `emergency_release` always succeeds where O-negative stock exists, and creates
  the retrospective crossmatch action.
- `blood_unit_events` has no update or delete path, including for an admin.
- Lookback from a donation reaches every recipient; reaction lookup from a
  recipient reaches the donor.
- Dart ↔ Postgres enum parity, in both directions.

**Checks**
- `flutter analyze` clean on modified files.
- Migrations applied twice to a fresh database without error.
- The `unit_number` backfill is rehearsed against a copy of production, and the
  count of unresolved rows is recorded before the FK is added.

---

## 11. Open decisions

**Settled in this design**
- Crossmatch and grouping are lab actions in the existing portal, not a separate
  portal (§2.5).
- Walking-donor tracking is in scope, in phase 6 (§3.5).
- The compatibility matrix is seeded master data, not code (§3.3).

**Still open**
1. **Issue authority.** Does a ward nurse issue from a satellite fridge, or is
   issue always the technician's? Decides whether `issue_blood` is granted to
   nursing roles by default.
2. **Supplier vs. local collection.** Is blood received from a national service
   under an agreement that withholds donor identity? If so, `supplier_ref`
   carries traceability and phase 6 shrinks to the walking panel only.
3. **ISBT 128.** Do incoming units carry ISBT 128 labels the scanner should
   parse, or is the donation number keyed? Parsing ISBT 128 data structures is
   real work and should not be assumed.
4. **Screening on site.** Are the five mandatory assays run in this lab, or does
   blood arrive pre-screened? Decides whether `quarantine` is a working state or
   a formality on receipt.
5. **Deferral period.** 90 days between whole-blood donations is the default;
   confirm against ICRC policy, and whether it is facility-configurable.
6. **Retention.** How long are donor records and unit ledgers kept? Traceability
   commonly requires 30 years, which is a different retention class from the rest
   of this database and may not belong in the same lifecycle.
