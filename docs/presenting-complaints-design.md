# Presenting complaints

Status: phases 1-4 built 2026-10-10 (migrations 20261231100000-300000, database tests 24-26); phase 5 later.

## What this is

The new ER visit dialog takes the chief complaint as free text
(`schedule_visit_dialog.dart`, key `er-chief-complaint`), saved to
`encounters.chief_complaint` by `start_er_visit`. This replaces that box with
a coded, searchable list the facility keeps in Settings, and lets a complaint
bring the clinical modules it needs onto the chart.

Source list: `complaints.json` (184 rows: 163 chief complaints, 21 visit
purposes), cleaned up as below before it is seeded.

## Decisions (2026-10-10)

| Question | Decision |
|---|---|
| A complaint maps to a module | **Attach, visibly.** The dialog ticks the module before saving; the registrar can untick it. Stored with module source `complaint`. |
| Mental-health complaints | **Offer only.** MHPSS is suggested to the clinician on the chart, never attached by a complaint. Enforced in the database. |
| Scope this round | **ER first.** OPD booking, MCI intake and the encounter form follow later. |
| Seed list | **Fix and add.** Codes and groups corrected, one duplicate dropped, four complaints added. |

Rules that follow from the existing system:

- Registration never fails because of the list or a module. "Other" (free
  text only) is always possible; a module the patient cannot have (Maternity
  on a male record) is left off, not an error.
- Codes are identities and never change once seeded; a row is retired
  (`is_active = false`), never deleted. Same rule as allergens and body
  region codes.
- The free-text line stays: `encounters.chief_complaint` keeps holding the
  display line, so the ER board, its search and everything that reads it
  today keep working unchanged.

## Data model

### `presenting_complaints` (catalogue)

| Column | Type | Notes |
|---|---|---|
| `code` | text PK | `^[A-Z][A-Z0-9_]*$`; immutable (trigger refuses an update of `code`) |
| `name` | text not null | |
| `name_ar` | text | Arabic label, searched too |
| `search_terms` | text[] default `{}` | synonyms ("GSW", "bullet") |
| `group_name` | text not null | picker heading |
| `kind` | text not null | `complaint` or `purpose` |
| `services` | `service_type[]` not null | where it is offered (`er`, `opd`, ...) |
| `confidential` | boolean default false | board and lists show "Confidential complaint" instead of the name and detail |
| `sort_order` | int | within the group |
| `is_active` | boolean default true | retire, never delete |
| `updated_at`, `updated_by` | | edits audited to `audit_events` |

### `presenting_complaint_modules` (catalogue)

| Column | Type | Notes |
|---|---|---|
| `complaint_code` | text FK → `presenting_complaints` | |
| `module_key` | text FK → `clinical_modules(key)` | |
| `mode` | text | `attach` or `offer` |

PK `(complaint_code, module_key)`. Check: `module_key <> 'mhpss' or mode = 'offer'`.
A mapping to a module that does not serve the visit's service (e.g.
physiotherapy in the ER) is ignored for that visit, not refused.

### `encounter_complaints` (clinical)

| Column | Type | Notes |
|---|---|---|
| `id` | uuid PK | |
| `encounter_id` | uuid FK → `encounters` | |
| `complaint_code` | text FK → `presenting_complaints`, nullable | null for a complaint the list does not have ("Other") |
| `detail` | text | "L thigh, 2 h ago"; the whole complaint when there is no code |
| `position` | smallint | 0 is the main complaint |
| `created_at`, `created_by` | | |

Each row is coded, described, or both (check). Unique `(encounter_id,
position)` and `(encounter_id, complaint_code)`. Read with
`view_patient_chart`, like the rest of the chart; no write policy — rows are
written by the registration and correction functions. Reporting by complaint
reads this table, so a renamed complaint still counts as the same one.

### Display line

`start_er_visit` (and the edit RPC) compose `encounters.chief_complaint` from
the rows in order: `Gunshot wound (L thigh, 2 h ago); Thermal burn`. A
confidential row is written as `Confidential complaint`, without its detail:
`encounters` is read by every bench that names the patient, not only with the
chart permission, so the line never carries what only the chart may.

### Modules

- `ModuleSource` gains `complaint` (Dart enum and the trigger's vocabulary).
- `start_er_visit` inserts the encounter as now (modules NULL, so
  `encounters_take_modules` still resolves the service line's modules and
  Maternity from a pregnancy), then **updates** it to add the complaint
  modules the dialog kept ticked, each with source `complaint`. Inserting
  with `modules` set would skip the line's modules.
- The server re-checks each module: it must be an `attach` mapping of a
  picked complaint, offered in the ER, and allowed for the patient (the
  existing gender gate). Anything else is dropped silently.
- `offer` mappings feed `ModuleSuggestionContext` as a set of offered module
  keys; the suggestion chip shows them like any other suggestion, and a module
  the clinician removed is not offered again (existing `removed` rule).

## Seed list changes

Codes renamed (none are stored anywhere yet, so this is free now and a data
migration later):

| From | To | Group |
|---|---|---|
| `MSK_FEVER` | `SYS_FEVER` | General and systemic |
| `MSK_SEPSIS` | `SYS_SEPSIS` | General and systemic |
| `MSK_WEAKNESS` | `SYS_WEAKNESS` | General and systemic |
| `MSK_EDEMA` | `SYS_EDEMA` | General and systemic |
| `MSK_MALNUTRITION` | `SYS_MALNUTRITION` | General and systemic |
| `MSK_ANEMIA` | `SYS_ANEMIA` | General and systemic |
| `MSK_HYPERGLY` | `SYS_HYPERGLY` | General and systemic |
| `MSK_HYPOGLY` | `SYS_HYPOGLY` | General and systemic |
| `MSK_NEWDM` | `SYS_NEWDM` | General and systemic |
| `MSK_POORFEEDING` | `PAED_POORFEEDING` | Newborn and child |
| `OBS_NEWBORN` | `PAED_NEWBORN` | Newborn and child |

Also:

- `SYS_VIRAL`, `SYS_THAL`, `SYS_OTHER_MED`, `SYS_OTHER_SURG` move to
  General and systemic; "Bones joints and general" becomes "Bones and joints".
- `OBS_ANC` dropped: `PURP_ANC_FU` covers it.
- `DERM_RASH` renamed "Rash / urticaria / mild allergic reaction".
- Added:

| Code | Name | Group | Notes |
|---|---|---|---|
| `SYS_ANAPHYLAXIS` | Anaphylaxis / severe allergic reaction | General and systemic | |
| `CARD_ARREST` | Cardiac arrest / collapse | Heart and circulation | |
| `TRAU_MINE` | Landmine / explosive remnant injury | Injuries and wounds | |
| `TRAU_SV` | Sexual violence | Injuries and wounds | confidential |

Services: every `Purpose` row is `{opd}`; every chief complaint is `{er, opd}`.

## Seed module mappings (for clinical review)

| Module | Mode | Complaints |
|---|---|---|
| Trauma | attach | `TRAU_GSW`, `TRAU_SHRAP`, `TRAU_MINE`, `TRAU_STAB`, `TRAU_CRUSH`, `TRAU_AMP`, `TRAU_BLUNT`, `TRAU_FALL`, `TRAU_RTA`, `TRAU_FRACTURE`, `TRAU_DISLOC`, `NEUR_HEADTX` |
| Burns | attach | `ENV_BURN`, `ENV_CHEM`, `ENV_ELEC` |
| Burns | offer | `ENV_INHAL` |
| Maternity | attach | `OBS_LABOR`, `OBS_BLEED_PREG`, `OBS_AB`, `OBS_PRETERM`, `OBS_PREECLAMPSIA`, `OBS_POSTPARTUM` |
| MHPSS | offer | `NEUR_MHPSS`, `NEUR_PANIC`, `NEUR_DEP`, `NEUR_SUICIDE`, `NEUR_SUBSTANCE`, `TRAU_SV` |

Left unmapped on purpose: minor injuries (cut, sprain, bites, foreign body,
old injury), isolated eye/ENT/dental trauma. Stoma, stump and physiotherapy
are not ER modules, so nothing maps to them this round.

## Phases

Each phase is one commit to main with explicit paths (`git commit -- <paths>`;
other sessions share the index). Migrations: back up, validate in a scratch
database, `supabase migration up --local`; never `db reset`.

### 1. Catalogue in the database

- Migration `..._a_complaint_is_chosen_from_a_list.sql`: the three tables,
  checks, immutable-code trigger, audit trigger, RLS (read: authenticated;
  catalogue write: `configure_facility`; `encounter_complaints` write: RPC
  only), indexes on every FK, realtime publication.
- Seed from the cleaned list and the mapping table above.
- pgTAP in `supabase/tests`: code cannot change, a used complaint cannot be
  deleted, MHPSS cannot be `attach`, anon has no access.

### 2. Dart model and Settings

- `lib/data/models/presenting_complaint.dart`: complaint, mapping, catalogue
  helpers (search over name, Arabic name, terms and code; grouping; resolve
  picked codes to attach/offer sets for a patient and service — a pure
  function, unit-tested).
- `DatabaseService` reads both catalogue tables with
  `_groupRows('catalogue', ...)`; tables added to `ScopedChannels` groups.
  No new streams or channels (live-channel guard).
- `PresentingComplaintCatalogPanel` in Settings, built like
  `lab_catalog_panel.dart` (design-system tokens, no literals): filter by
  group, kind and service; edit name, Arabic name, terms, services,
  confidential, modules and mode; retire and restore; `configure_facility`
  only. Linked from `settings_sections.dart` — that file is new and
  uncommitted from another session, so wire the link once it has landed.

### 3. The ER dialog

- `ModuleSource.complaint` in `clinical_module.dart`.
- Migration `..._an_er_visit_names_its_complaints.sql`: `start_er_visit`
  redefined from `20261222200006` to take `p_visit.complaints` (ordered codes),
  `p_visit.complaint_detail` and `p_visit.modules`; writes
  `encounter_complaints`, composes `chief_complaint`, adds the complaint
  modules after insert as described above. Old callers (no `complaints`) work
  as today. pgTAP for the module rules and the composed line.
- `PresentingComplaintPicker` (patient feature widget composed from
  `AppSearchField`, `AppBadge`, chips in a `Wrap`): grouped list, search,
  multiple picks with the first marked Main, removable chips, "Other" as free
  text. Text scale 100-200% at 360 px.
- `schedule_visit_dialog.dart`: picker plus a "Details" field replace the
  free-text box; under it, "Adds to the chart: [x] Trauma [x] Burns" with
  ticks, and "Clinician will be offered: MHPSS" as plain text.

### 4. On the chart and the board

- The board needed no change: it reads `encounters.chief_complaint`, which
  already says "Confidential complaint" for a confidential one.
- `ErComplaintsCard` on the ER chart lists the complaints in order, the
  main one first, a confidential one named and marked (the chart is read
  with the chart permission), and offers "Correct" to whoever may edit the
  visit.
- `set_encounter_complaints` (20261231300000) corrects them: edit_encounter,
  not on a closed visit, audited as the line. It adds the ticked modules the
  new complaints add, never one a clinician took off (`_add_complaint_modules`
  now skips a `removed` source).
- The module bar reads an ER visit's complaint codes (`encounterComplaintsOf`,
  on the encounter's shared channel) and `suggestedModulesFor` offers what
  they add or suggest: MHPSS appears as a chip, and a module the desk
  unticked is offered again to the clinician.

### 5. Later (not this round)

- OPD booking uses the picker with Purpose rows; MCI intake and
  `encounter_form_view.dart` share it; OPD's complaint moves from the
  initial-assessment payload to `encounter_complaints`.
- Done (docs/trauma-assessment-design.md, phase 4): a trauma-attach complaint
  puts Trauma on the chart, and the ER opens the trauma assessment for it.
- Most-used complaints first; complaint counts in reports.

## Database impact

| Affected | Change | Migration | Data | RLS | Index | Breaking |
|---|---|---|---|---|---|---|
| `presenting_complaints` | new table | phase 1 | 187 seeded rows | read all, write `configure_facility` | PK, `group_name` | no |
| `presenting_complaint_modules` | new table | phase 1 | ~30 seeded rows | as above | PK, FK on `module_key` | no |
| `encounter_complaints` | new table | phase 1 | none | chart access; RPC writes | FK `encounter_id`, `complaint_code` | no |
| `encounters.module_sources` | new value `complaint` | phase 3 | none | none | none | an older build drops the unknown reason when it saves modules, and the trigger then records the module as `manual` |
| `start_er_visit` | new optional keys | phase 3 | none | security definer, anon revoked | none | no |
| `set_encounter_complaints` | new RPC | phase 4 | none | definer, anon revoked | none | no |

## Tests

- Unit: catalogue parse, search, attach/offer resolution (gender gate,
  service filter, MHPSS never attached).
- Widget: picker at 100-200% text scale; dialog sends codes, detail and
  ticked modules.
- Guards: design system, live channels, text scale.
- pgTAP: listed per phase.
