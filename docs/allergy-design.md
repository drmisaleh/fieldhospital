# Structured allergy record, linked to prescribing

## Why

An allergy used to be one line of free text on the patient
(`patients.allergies`). The only thing that read it was `AllergyCheck`, which
matched name fragments from a hard-coded list against the drug being
prescribed. The problems with that:

- No reaction, severity, verification or history, and no way to tell "NKDA"
  apart from "nobody asked".
- The formulary had no idea what a drug contains, so a match depended on
  spelling.
- The clinical-plan, ER, burns, OPD and MCI order paths save through
  `create_clinical_plan` and skipped the check entirely. Nothing on the
  server checked anything.

## The model

| Piece | Where | What it is |
| --- | --- | --- |
| Allergen catalog | `allergens` | One row per thing a patient can react to: drug ingredient, drug class, excipient, food, material, environmental. Stable snake_case `code` (persisted, never renamed). |
| Class tree | `allergens.parent_code` | Single parent, e.g. amoxicillin → penicillins → beta_lactams. `class_effect` on a class means an allergy to one member counts for all of them. |
| Cross-reactions | `allergen_cross_reactivity` | Directional rules between parts of the tree, with a risk (low / moderate / high) and a note. |
| Formulary tags | `drug_product_allergens` | What each product contains. A combination product has a row per ingredient. |
| Patient allergies | `patient_allergies` (phase 2) | FHIR AllergyIntolerance-shaped rows. |
| Allergy status | `patients.allergy_status` (phase 2) | unknown / nkda / hasAllergies, plus who reviewed it and when. |

The Dart mirror is `lib/data/models/allergen_catalog.dart`. Its seed constants
are the migration's seed; `test/allergen_catalog_parity_test.dart` holds the
two together.

### FHIR AllergyIntolerance mapping (phase 2)

| FHIR | Column |
| --- | --- |
| clinicalStatus | `clinical_status` (active / inactive / resolved) |
| verificationStatus | `verification_status` (unverified = FHIR *unconfirmed* / confirmed / refuted / enteredInError) |
| type | `type` (allergy / intolerance) |
| category | `category` (drug / food / environment / material / other; FHIR has no *material*: map it to *environment*) |
| criticality | `criticality` (low / high / unableToAssess) |
| code | `allergen_code`, or `substance` when uncoded |
| reaction.manifestation / severity | `reactions[]` / `severity` |
| onset / lastOccurrence | `onset_date`, `onset_note` / `last_occurrence` |
| recorder / asserter | `recorded_by_*` / `source` |

## Matching a drug against the record (phases 4 and 5)

A drug's codes are its formulary product's tags. For an untagged or
off-formulary drug they are whatever its names resolve to through the catalog
synonyms. Each active patient allergy (not refuted, not entered in error) is
compared with each drug code:

| Match | When |
| --- | --- |
| exact | The same code. |
| classMember | One is in the other's lineage, or they share a `class_effect` class. |
| crossReactive | A cross-reactivity rule links the two lineages. |
| nameMatch | An uncoded, unresolved entry's words appear in the drug name. |

The tier is set in exactly one place, with SQL and Dart mirrored:

- **info**: the entry is an intolerance.
- **warning**: a cross-reactive match, or any other match without a severe
  history.
- **hardStop**: an exact, class-member or name match with a severe history.
  A severe history means criticality high, or severity severe, or any of
  anaphylaxis, angioedema, bronchospasm, hypotension, SJS/TEN or DRESS.

Unverified entries keep their tier; they are only labelled. A hard stop needs
a typed reason, and a warning needs a reason. The server re-checks every
insert into `medication_orders`, and so every write path, and keeps the
conflicts it saw and the override on the order.

## Where the check runs

- **As the drug is picked**: the prescribing form shows the conflicts under
  the drug field (`AllergyConflictEngine`, against the chart's copy of the
  record).
- **On submit**: one alert for everything being submitted, including a whole
  plan from the clinical plan form, ER STAT, burns, OPD or MCI orders
  (`submitClinicalPlanWithAllergyGate`). The reason travels on each
  conflicting order as `allergy_override_reason`.
- **In the database**: `medication_orders_allergy_gate` runs
  `allergy_conflicts()` on every insert, so a direct prescription,
  `create_clinical_plan` and `modify_medication_order_atomic` are all
  covered. An unexplained conflict is refused (`P0001`, hint
  `allergy_conflict`, the conflicts as JSON in the detail), and the whole plan
  rolls back. An order that goes through keeps the snapshot; the override is
  logged once, by the database, as an `allergyOverride` action.
- **Regimen changes** inherit what the parent order accepted, at the same tier
  or worse. Titrating does not ask again; an allergy recorded since, or one
  grown worse, does.
- **At the bedside**: giving a dose shows the conflicts again. What the
  prescriber accepted needs a confirmation, and their reason goes on the MAR.
  Anything new needs the nurse's own reason.

## Deliberately left out

These are not seeded. The evidence is against them, and an alert that is
always wrong teaches people to override alerts:

- sulfonamide antibiotics → non-antibiotic sulfonamides (furosemide)
- shellfish → iodinated contrast
- egg or soy → propofol

Adrenaline and noradrenaline are not tagged with sulfites, although ampoules
often contain metabisulfite. Sulfite sensitivity is no reason to withhold
adrenaline in anaphylaxis.

## Phases

0. Adjacent fixes: plan-form drugs saved, `therapeutic_class` column, no DNR
   guessed from allergy text, NKDA not shown as an allergy.
1. Catalog and formulary tags (this document's first half). Prescribing is
   unchanged.
2. Patient allergy rows, legacy text import (flagged unverified), the
   `patients.allergies` summary maintained by trigger, merge.
3. Allergy UI: panel, entry dialog, banner chip, reconcile, capture at
   registration, `@ALLERGIES@`.
4. Conflict engine (SQL function and Dart mirror), and alerts on every client
   path.
5. Server-side enforcement on `medication_orders`, with overrides persisted
   and logged.
