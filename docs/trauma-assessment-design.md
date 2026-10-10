# Trauma assessment

Status: plan, 2026-10-10. Decisions confirmed; phase 1 built (migration
`20261231500000`), phase 2 built (`20261231600000`), phase 3 built
(`20261231700000`), all on local; phase 4 built (no migration); phase 5 built
(`20261231800000`, on local); from phase 6, the ER board's survey flag.

## What this is

In the ER, an injured patient's assessment is split in two. The
initial-assessment note is signed, versioned and printed. Beside it, the
Trauma module adds a card (`er_trauma_section.dart`) with its own `<C>ABCDE`
dropdowns, an injury map and a "Save Injuries" button. This plan replaces
the card with three things:

- a **primary survey** that is recorded as a timed record and can be repeated;
- **injuries** that are rows with an author and a time, not one jsonb list
  that is overwritten on every save;
- a **Trauma assessment note** that the ER opens for an injured patient. The
  note follows the ATLS order and holds a snapshot of the survey and the
  injuries, with links back to the records.

## What is wrong today

| Problem | Evidence |
|---|---|
| The `<C>ABCDE` survey is never saved. The values live only in widget state, in all three screens. | `er_trauma_section.dart:32-37`, `trauma_tab.dart:36-48` (and its six checklist ticks), `mci_encounter_resuscitation_tab.dart:48-52` |
| The three screens use different option lists ("Alert (A)" in one, "Alert (GCS 15)" in another). | same files |
| Injuries are one list on the encounter, rewritten whole on each save, with no record of who, when or which survey. | `encounters.anatomical_injuries` (`20260920400000`); `setEncounterAnatomicalInjuries` is a plain `update` (`supabase_database_service.dart:1084`) |
| The trauma findings sit outside the signed note. | `er_encounter_view.dart:791-803` embeds `initialAssessment`; the module cards come from `_buildSpecialtySections` (:811) |
| Injury inputs appear only once the Trauma module is attached, but the module is only suggested once injuries are recorded. | `_suggestsTrauma` (`clinical_module.dart:706`) reads `hasRecordedInjuries` |

## Decisions (confirmed 2026-10-10)

| Question | Decision |
|---|---|
| Built-in note shape or catalogue type? | **Catalogue type** `traumaAssessment`, tagged `clinical_module = trauma`, plus a structured body looked up by code. The survey and injuries live in their own tables, so the note needs no typed payload class. A 9th built-in would touch 13 exhaustive switches and every test that counts eight built-ins, and gain nothing. |
| When does a survey or injury become a record: as it is entered, or when the note is signed? | **As it is entered.** The team needs to see a tourniquet time or a tension pneumothorax at once, not when the note is signed hours later. The note inserts a snapshot captured at that moment (the fishbone pattern) and keeps the ids of what it shows. |
| One assessment per ER visit, or both note types? | **One.** Whichever is started first is the visit's assessment. The other type can still be written from the Notes tab. |
| Removing an injury | **A status change, never a delete.** Who and when are always recorded. A reason is asked only when the injury was recorded by someone else or before the assessment was signed. |
| Primary survey vocabulary | **Built with the draft below.** It is one Dart list plus database checks, so a clinical review can add or retire values in a later migration. |

## Data model

### `primary_surveys` (clinical, append-only)

| Column | Type | Notes |
|---|---|---|
| `id` | uuid PK | |
| `patient_id`, `encounter_id` | uuid FK | |
| `surveyed_at` | timestamptz | defaults to now; may be back-timed up to the visit start |
| `surveyed_by` | uuid | the signed-in user |
| `catastrophic_haemorrhage` | text | `none`, `controlled_pressure`, `tourniquet`, `packing`, `uncontrolled` |
| `tourniquet_at` | timestamptz | required when `tourniquet` |
| `airway` | text | `patent`, `at_risk`, `obstructed`, `adjunct`, `sga`, `ett`, `surgical` |
| `c_spine` | text | `immobilised`, `cleared`, `not_indicated` |
| `breathing` | text[] | `normal`, `tension_ptx`, `open_ptx`, `flail`, `haemothorax`, `reduced_air_entry` |
| `breathing_interventions` | text[] | `needle_decompression`, `finger_thoracostomy`, `chest_drain`, `occlusive_dressing`, `bvm` |
| `circulation` | text | `normal`, `compensated_shock`, `decompensated_shock`, `no_central_pulse` |
| `access` | text[] | `iv`, `io`, `central` |
| `pelvic_binder` | boolean | |
| `gcs_eye`, `gcs_verbal`, `gcs_motor` | smallint | 1-4, 1-5, 1-6, each nullable; an intubated patient's verbal is null with `gcs_verbal_untestable` true |
| `avpu` | text | when GCS is not done |
| `pupils` | jsonb | `{left:{mm, reactive}, right:{mm, reactive}}` |
| `exposure` | text[] | `fully_exposed`, `log_rolled`, `hypothermic`, `active_warming` |
| `efast` | text | `not_done`, `negative`, `positive`, `equivocal`; `efast_sites` text[] |
| `notes` | text | free text, short |
| `is_critical` | boolean | set by the server from the coded values |
| `entered_in_error_at`, `_by`, `_reason` | | correction; the row is never edited |

The vital signs stay in `vitals`, recorded on the bedside card as now; the
survey does not take them a second time (built that way in phase 1, instead
of the `p_vitals` argument first planned). TXA, tetanus and blood are
orders, not survey fields; showing them on the trauma card is phase 4.

### `injuries` (clinical)

| Column | Type | Notes |
|---|---|---|
| `id` | uuid PK | the app creates it, so a list edited offline keeps its rows |
| `patient_id`, `encounter_id` | uuid FK | |
| `region_code` | text | `BodyRegions` code; changing a code is a data migration |
| `body_region` | text | label as first written |
| `is_posterior` | boolean | |
| `finding` | text | |
| `point`, `area` | jsonb | as `InjuryPoint` / `InjuryArea` today |
| `source` | text | `mci_intake`, `er`, `ward`, `theatre`, `backfill` |
| `recorded_at`, `recorded_by` | | |
| `removed_at`, `removed_by`, `removed_reason` | | a removal, never a delete |
| `fracture_id` | uuid FK, null | later (phase 6) |

RLS on both tables: the chart-access predicate the other per-encounter
clinical tables use (20261025-29). Writes go only through RPCs that check
`record_vitals or enter_progress_note`, as fractures do, and that refuse a
closed visit in their own words (the shared `guard_closed_encounter_write`
would call a survey an order). Both tables get an index on every FK, the
realtime publication, and `ScopedChannels.tables`
(`_scopedRows(..., 'encounter_id', id)`).

### `encounters.anatomical_injuries` becomes a cache

Readers stay unchanged in phase 2: burn TBSA, the medication form prefill,
the painters, the module suggestion and `ClinicalService.anatomicalInjuries`.
A trigger on `injuries` rebuilds the column from the active rows. Writers
all move to `set_encounter_injuries`. The trigger must not set off the
encounters audit trigger for every injury, so the column is excluded there.
Readers move to the table in phase 6, and the column is deprecated after
that, not dropped.

### Trauma assessment note type

A catalogue row `traumaAssessment` (active, `clinical_module = trauma`) with
these sections:

| Key | Title |
|---|---|
| `handover` | Handover (MIST) |
| `primarySurvey` | Primary survey |
| `adjuncts` | Adjuncts |
| `ample` | AMPLE history |
| `secondarySurvey` | Secondary survey |
| `impression` | Impression |
| `plan` | Plan |

The payload holds the section text plus `primarySurveyIds` and `injuryIds`
(the records the snapshots show). Snapshots travel as fenced code blocks,
````` ```primary-survey ````` and ````` ```injuries `````. The body is
human-readable, captured at insert time and never queried again, and each
block needs its own `fromCodeBlock` and both `pre` cases (view and PDF),
exactly as the fishbone does.

## Phases

Each phase is one commit to main with explicit paths (`git commit -- <paths>`).
Migrations use the next free timestamp after `20261231100000`. Back up,
validate in a scratch database, then `supabase migration up --local`; never
`db reset`. Format only the files touched.

### 1. The primary survey is a record (built)

This fixes the data loss on its own. As built: `primary_surveys`,
`record_primary_survey(p_survey)` (the app's id makes a resend one survey),
`primary_survey_entered_in_error`, `primary_survey_is_critical` mirrored by
`PrimarySurvey.criticalFindings`; `PrimarySurveyCard` and
`PrimarySurveyDialog` in `lib/ui/features/patient/widgets/trauma/`, on the
ER trauma card, the Trauma tab and the MCI resuscitation tab;
`OrthoChoiceGroup` became the design system's `AppChoiceGroup`, with
`AppMultiChoiceGroup` beside it; `newUuidV4` shared. pgTAP
`27_primary_survey`, Flutter `test/primary_survey_test.dart`.

- Migration `..._a_primary_survey_is_recorded.sql`: the table, checks for
  the vocabulary and `tourniquet_at`, an `is_critical` trigger,
  `record_primary_survey`, `primary_survey_entered_in_error` (reason
  required), RLS, closed guard, publication. Revoke anon on the definer
  functions.
- pgTAP: tourniquet needs a time; a closed visit refuses; a survey cannot be
  updated, only marked in error with a reason; anon has no access.
- `lib/data/models/primary_survey.dart`: model and the one vocabulary
  (labels, critical values, a one-line summary).
- `PrimarySurveyCard` (latest survey, a running tourniquet clock, history,
  "Record survey") and `PrimarySurveyDialog`, built from `AppCard`,
  `AppSectionHeader`, `AppBadge`, chips in a `Wrap`. Large controls,
  checked at 200% on 360 px.
- Replace the dropdowns in `er_trauma_section.dart`, `trauma_tab.dart` and
  `mci_encounter_resuscitation_tab.dart` with the card. The trauma tab's
  checklist ticks go too: their contents become survey fields (binder,
  eFAST) or orders (TXA, tetanus, blood; shown on the card in phase 4).
  `er_encounter_view_test.dart`'s "ER Trauma Section" group moves with it.

### 2. Injuries are records (built)

As built, and where it differs from below: `mci_rapid_intake` is not
redefined. An `AFTER INSERT` trigger on `encounters`
(`encounters_injuries_from_insert`) turns any encounter inserted with
injuries into rows, which covers MCI intake and the visit form alike. A
write to `encounters.anatomical_injuries` from anywhere but the cache is
ignored (`encounters_keep_injury_cache`), and the app no longer sends it in
a whole-row update. The reason rule is the server's: `set_encounter_injuries`
raises `TR001`, and the shared `saveEncounterInjuries` helper
(`widgets/trauma/injury_save.dart`) asks for the reason and saves again; all
six screens save through it. A stale list naming an already-removed id does
not bring it back. `injuries` is not in `ScopedChannels` yet: nothing reads
it until phase 5. pgTAP `28_injuries`, Flutter `test/injury_records_test.dart`.

- Migration `..._an_injury_is_a_record.sql`:
  - the table;
  - a backfill from `encounters.anatomical_injuries` (`source = 'backfill'`,
    `recorded_at` = the encounter's time, `recorded_by` null);
  - the cache trigger;
  - `set_encounter_injuries(p_encounter_id, p_injuries jsonb)`: rows are
    upserted by id, rows left out are marked removed, and the reason rule
    from the decisions applies;
  - `mci_rapid_intake` redefined from `20261228300000` to insert rows.
- pgTAP: the backfill count matches the jsonb; the cache matches the active
  rows; a removed injury stays in the table; a closed visit refuses.
- `AnatomicalInjury` gains `id` (created by the app). The selector and the
  detailed map keep ids through edits.
  `DatabaseService.setEncounterAnatomicalInjuries` calls the RPC (the
  in-memory service mirrors it). The six callers are unchanged.

### 3. The trauma assessment note (built)

As built: `traumaAssessment` is seeded active on the trauma module
(also in `ClinicalNoteTypeDefinition.seeded()`, so the app has its sections
before the catalogue loads, via `noteSectionTemplateFor`). The body
(`widgets/trauma/trauma_assessment_body.dart`) has two panels, the primary
survey and the injuries; each records where its record lives and inserts a
snapshot. The Adjuncts panel was not built: the section takes the composer's
existing smart links (labs, vitals) and the survey's eFAST. Snapshots are
`NoteSnapshot` (`primary-survey`, `injuries` fences), drawn by
`NoteSnapshotWidget` and the PDF. `encounter_assessment_signed` counts a
signed trauma assessment. `isVisitAssessment` is used by the timeline and
the Notes tab's assessment filter; the OPD reason, the history note, the
follow-up reason and document generation read the initial assessment's own
fields and stay as they were. pgTAP `29_trauma_assessment`, Flutter
`test/trauma_assessment_note_test.dart`.

- Migration seeding the `traumaAssessment` catalogue row and its sections.
- `structuredNoteBodyFor` falls back to a lookup by `note.typeCode`.
  `TraumaAssessmentBody` has three panels:
  - Primary survey: the latest survey and "Insert into note";
  - Secondary survey: the injury editor and "Insert into note";
  - Adjuncts: imaging and lab orders and results for the visit.

  Inserted text lands under the section's heading by the composer's
  existing rule.
- The `primary-survey` and `injuries` code blocks: parser, read view, PDF.
- `EmbeddedClinicalNoteComposer` and `openDraftOf` take a type code, not
  only a `ClinicalEntryType`.
- `ClinicalEntry.isVisitAssessment` (initial or trauma assessment). Go
  through each `== ClinicalEntryType.initialAssessment` check
  (`database_service.dart` ×5, `generate_document_dialog.dart` ×3,
  `encounter_timeline_events.dart`, `encounter_notes_tab.dart` ×2) and
  decide whether it means "the visit's assessment". The SQL that reads
  `initialAssessment` is OPD-only and stays.
- Tests: catalogue counts (`note_type_catalog_test.dart`), the body at
  100-200%, snapshot parse and render, the composer opening a type by code.

### 4. The ER opens the right note (built)

As built: `erAssessmentFor` (`widgets/er/er_assessment_choice.dart`)
picks the note. The two-option switch is offered only until the
assessment has been written (saved once); after that the note written
decides, and the other can still be written from Notes. That is simpler
than switching a saved draft's type in place, and no less safe: nothing is
lost, because an untouched composer saves nothing. The trauma card keeps
the survey card, shows the injuries with an Edit button (the shared
`editEncounterInjuries`), and shows where TXA, tetanus and blood stand
(`traumaOrderStandings`, read from the visit's orders by title); they are
ordered from the STAT orders beside it, not from the card. The Burns card
is unchanged: it already shows TBSA computed from the injury areas, and
saves through the shared helper since phase 2. Flutter
`test/er_trauma_assessment_test.dart`.

- In order: an existing assessment draft or signed note of either type
  opens; else, with Trauma on the chart, the trauma assessment; else the
  initial assessment. While it is a draft, a two-option switch (the
  `DraftNoteTypePicker`, limited to the two types) changes it.
  `EncounterRecentNotes` leaves out whichever is in place.
- The ER Trauma card becomes a summary of the latest survey, the running
  tourniquet clock, the injuries (with "Edit") and the trauma orders (TXA,
  tetanus, blood: ordered or given, with the quick order). It
  has no save button of its own. The Burns card follows the same pattern:
  burns are injuries with an area, and TBSA stays computed.
- With presenting complaints phase 3, a `TRAU_*` complaint attaches Trauma
  at registration, so the trauma note opens from the first minute. Change
  that plan's "Later" item to point here.

### 5. The rest of the stay reads the same records (built)

As built: the Trauma tab shows this visit's survey card and injury list
(the shared `InjuryListCard`, also on the ER card), then, read-only, the
surveys and injuries of the visit it was opened from (its
`parentEncounterId`), then the trauma care prompts. The MCI resuscitation
tab has a Casualty assessment card above its log: the trauma assessment,
unless an initial assessment was written first. The tertiary survey is a
care prompt on the trauma module, started by hand: the care prompt rules
have no module filter nor a delay, and "due 24 h after admission" is in
later.md. The module suggestion still reads `encounters.anatomical_injuries`,
which since phase 2 is the injury rows themselves, so nothing changed there.
Flutter `test/trauma_tab_test.dart`; pgTAP `29_trauma_assessment`.

- Trauma tab (admission): survey history and the injury list from this
  visit and its parent ER visit, with the same editors and no state of its
  own.
- MCI resuscitation tab: the survey card and the injury editor. A casualty's
  assessment is the trauma note, and the tab's progress-note composer stays
  for updates.
- Tertiary survey as a seeded care prompt on admissions with Trauma, due
  24 h after admission (checkpoint system, no new mechanism).
- The module suggestion reads `injuries` rows.

### 6. Later (not this round)

Built from this list: the ER board shows each trauma patient's latest
survey and how long ago it was ("Survey 25 min ago"), in red with
"critical" when it was (`PrimarySurveyAgeChip`, fed by
`watchLatestPrimarySurveys` on the board's shared channel).

Still open, and why:

- The fracture link wants a decision on where it is made (the fracture
  dialog picking an injury, or the injury map offering a fracture).
- Moving readers off `encounters.anatomical_injuries` buys nothing yet:
  the column is the rows, kept by the database, and nothing writes it.
- Rule-of-Nines weights and the Red Cross wound classification are
  clinical numbers and a clinical scheme; both wait on clinical review.
- Reports by mechanism need the mechanism recorded as data; today it is
  the handover's prose.

- Link an injury to a fracture (`fracture_id`), offered when the finding is
  a fracture.
- Readers move off `encounters.anatomical_injuries`; then the column is
  deprecated.
- Rule-of-Nines weights for TBSA (still open from the injury mapper).
- Red Cross wound classification (E X C F V M) on penetrating injuries.
- The ER board shows how old the latest survey is and flags a critical one.
- Reports by mechanism and region.

## Database impact

| Affected | Change | Phase | Data | RLS | Index | Breaking |
|---|---|---|---|---|---|---|
| `primary_surveys` | new table, 3 functions | 1 | none | chart access; RPC writes | FKs, `(encounter_id, surveyed_at)` | no |
| `injuries` | new table | 2 | backfilled from the jsonb | chart access; RPC writes | FKs, `(encounter_id) where removed_at is null` | no |
| `encounters.anatomical_injuries` | becomes a trigger-kept cache | 2 | rebuilt from rows | unchanged | none | a build older than phase 2 writes the column directly, and the trigger then overwrites that write |
| `set_encounter_injuries` | new RPC | 2 | none | definer, anon revoked | none | no |
| `mci_rapid_intake` | also writes `injuries` | 2 | none | unchanged | none | no |
| `clinical_note_types` | 1 seeded row | 3 | none | unchanged | none | no |

## Tests

- Unit: the survey vocabulary and summary, `is_critical` parity with SQL,
  injury ids kept through selector edits, snapshot blocks round-trip, the
  ER note choice.
- Widget: survey card and dialog, trauma body, ER summary card at 100-200%
  on 360 px; the three screens no longer hold survey state.
- Affected suites to update: `er_encounter_view_test`, `mci_encounter_tabs_test`,
  `anatomical_injury_persistence_test`, `burns_tab_test`,
  `clinical_modules_test`, `note_type_catalog_test`,
  `embedded_clinical_note_composer_test`, `draft_note_type_picker_test`.
- Guards: design system, live channels, text scale.
- pgTAP: listed per phase, one file per guard.
