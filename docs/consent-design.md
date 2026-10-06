# Patient Consent — Design & Plan

Status: phases 1 and 2 built (2026-10-05, migrations `20261116100000`,
`20261117100000`); phases 3–4 proposed · first written 2026-10-04

**Built in phase 1, and where it differs from the proposal below:**

- `consents` and `consent_templates`, the private `consents` bucket,
  `record_consent` and `cosign_emergency_consent`, the three permissions,
  and five seeded templates in English and Arabic (wording for the clinical
  leads to review). Validated in a scratch database.
- A consent carries a `reference` (`CN-` and six characters) printed on the
  paper form before the record exists, so a photograph matches its record.
- A series consent is a `covers_series` flag copied from its template (the
  rest of this encounter, until withdrawn), not a `series_until` date.
- The clinician is the signed-in user (`obtained_by`), so there is no
  clinician signature pad. On screen, the person deciding signs (signature
  or drawn mark); for a spoken consent or a refusal to sign, the witness
  does.
- Evidence is uploaded with `upsert: false` and checked by the function to
  be in the bucket under the patient's folder before the row is written.
- The chart shows a Consents card on the Overview surface and on the ER and
  OPD views: take consent, view one (its text as shown, the risks ticked,
  the signatures and photographs), withdraw it, or confirm someone else's
  emergency override.
- Not yet: the template editor (phase 3), a printed copy of a recorded
  consent.

**Built in phase 2 (the block), and where it differs:**

- `consent_coverage(action)`: of the encounter's consents linked to the
  order, or series consents of its kind (surgery/amputation for an
  operation, procedure for a procedure), the latest decides - given,
  refused, emergency, or withdrawn. "Latest" is `consents.seq`, the order
  they were recorded in (two recorded in one transaction share `now()`).
  A consent neither linked nor a series covers nothing.
- `actions_guard_consent` holds an operation at `preOpCheckedIn` and
  `inProgress` (from pre-op holding too; a stage taken back is not held)
  and a procedure at `performed` **and `completed`** (the generic status
  chips can mark a procedure completed). Signed-in users only.
- The app asks first (`ConsentGate`): check-in, wheels-in, the chart's
  "Start Surgery" and a procedure's Perform open "Consent needed" -> the
  sheet (consent, or emergency override) -> the move goes on.
- Badges: theatre board (Kanban, list, pre-op holding), order rows on the
  chart, dossier notice. The WHO sign-in reads consent from the record and
  cannot be completed without it; its tick is identity, site and procedure.
- The order forms lost their consent ticks.
- Emergency override from the sheet; the attending is notified (everyone
  who may confirm, when the attending recorded it or there is none);
  confirming clears the notification. The Action Centre lists overrides
  awaiting a second doctor, overdue after
  `hospital_settings.consent_override_confirm_hours` (24; settable with
  `set_consent_override_confirm_hours`, no settings screen yet).
- Transfusion, photography and leaving against advice are still phase 4.

## Goal

A consent is a record, not a tick. It says **who** agreed (or refused) to
**what**, **how** it was explained (language, interpreter, the text they were
shown), **how** they marked it (paper signature, thumbprint, on-screen
signature), and **who** witnessed it. An operation does not progress without
one: missing consent blocks the order, and the only way past is a recorded
emergency override.

Decisions already taken:

- Existing `consentObtained` / `consentRecorded` booleans are **ignored**, not
  backfilled. The new record is the only source of truth from day one.
- Missing consent is a **blocking** event, enforced in the database.
- **Both** paper and on-screen signature are supported.
- MHPSS consent-to-share **stays on `mhpss_episodes`**. Moving it would leak the
  existence of confidential episodes through a chart-readable table and split
  its one-statement withdrawal across two tables
  (see `20260922300000`, `20260922800000`).

---

## 1. Where the code is today

| Area | Today | Evidence |
|---|---|---|
| Surgery order | `consentObtained: bool` toggle | `clinical_action_models.dart:2224`, `clinical_plan_form.dart:272` |
| Procedure order | `consentObtained: bool` toggle | `clinical_action_models.dart:1518`, `clinical_plan_form.dart:5387` |
| Fluid / blood | `consentRecorded: bool` | `fluid_therapy.dart:181` |
| WHO sign-in | one tick for identity, site, procedure **and** consent | `surgical_dossier_module_editors.dart:1473` |
| Procedure note | free-text "Consent" section | `clinical_note_type.dart:414` |
| Surgery workflow | `checkInToPreOp` / `transferToOT` update `actions.status` with no consent check | `surgery_controller.dart:1166`, `:1194` |
| Attachments | `attachments` bucket is **public**, unguessable paths, URL stored permanently | `20260822193900_storage_public_buckets.sql` |
| MHPSS | separate, correct, stays | `mhpss_episode.dart:230` |

Nothing records who consented, a refusal, a guardian, an interpreter, or the
text that was explained.

---

## 2. Data model

### 2.1 `consent_templates`

Admin-defined, versioned, multilingual.

| Column | Notes |
|---|---|
| `id`, `code` | `code` stable across versions (`surgery_general`, `amputation`, …) |
| `version` | int; a template that has been used is never edited, a save makes `version + 1` |
| `kind` | `surgery`, `anaesthesia`, `procedure`, `transfusion`, `amputation`, `photography`, `against_advice`, `other` |
| `title` | jsonb `{lang: text}` |
| `body` | jsonb `{lang: markdown}`: what is explained to the patient |
| `risks` | jsonb `{lang: [text]}`: listed risks, each ticked as discussed |
| `covers_series` | bool: e.g. "serial debridement and re-look during this admission" |
| `active` | bool |

Languages are whatever the template carries; the sheet offers those only.
Arabic is already bundled for PDF printing (`pubspec.yaml:86`).

### 2.2 `consents`: append-only events

| Column | Notes |
|---|---|
| `id`, `patient_id`, `encounter_id` | |
| `kind` | as template |
| `template_id`, `template_version`, `language` | |
| `text_shown` | jsonb snapshot of title, body, and risks in the language used. The record never depends on a template that may change later |
| `risks_discussed` | text[]: which listed risks were ticked, plus free-text extras |
| `procedure_description` | free text: what exactly is consented ("R below-knee amputation") |
| `action_ids` | uuid[]: the orders it covers (one surgery, or several) |
| `series_until` | timestamptz, null unless the template `covers_series`; covers later orders of the same kind in this encounter until then |
| `outcome` | `given`, `refused`, `withdrawn`, `emergency_no_consent` |
| `withdraws_id` | references `consents(id)`; required when `outcome = withdrawn` |
| `decision_maker` | `patient`, `guardian`, `next_of_kin`, `none` (only with emergency) |
| `decision_maker_name`, `relationship` | required unless `patient` / `none` |
| `capacity_note` | why the patient could not decide, when not `patient` |
| `interpreter_name` | null when none |
| `method` | `paper`, `on_screen` |
| `mark` | `signature`, `thumbprint`, `drawn_mark`, `verbal_witnessed`, `declined_to_sign` |
| `witness_name`, `witness_profile_id` | witness required for thumbprint, drawn mark, verbal, declined-to-sign, refusal |
| `evidence` | jsonb: storage **object paths** + SHA-256 for the paper photo(s) and on-screen signature PNGs (patient, witness, clinician) |
| `obtained_by`, `obtained_at` | set by the RPC (`auth.uid()`, `now()`) |
| `emergency_reason` | required with `emergency_no_consent` |
| `cosigned_by`, `cosigned_at` | second clinician, emergency only (see §5) |

Rules, enforced by checks and the guard trigger:

- Insert only through `record_consent(...)` (security definer). No direct
  insert, update or delete. The single permitted update is the emergency
  cosign, through `cosign_emergency_consent(id)` by a different clinician.
- `given` needs evidence: at least one paper photo **or** an on-screen
  signature/mark.
- `refused` is recorded the same way. A patient who refuses to sign is
  `mark = declined_to_sign` with a witness.
- `withdrawn` points at a `given` consent for the same patient. After that, the
  consent no longer covers anything not yet started.

### 2.3 Is an order covered?

`consent_covers(action_id) returns text` gives `given`, `emergency`,
`refused`, `withdrawn` or `none`, from the latest relevant event:

1. consents whose `action_ids` contain the order, or a `series_until` consent
   of the same kind in the same encounter still in date;
2. a later `withdrawn` cancels the `given` it points at;
3. a later `refused` beats an earlier `given`.

The client uses the same function (via a view) for badges, so the badge and the
block cannot disagree.

---

## 3. Paper and on-screen signature

One consent sheet, two ways to capture the mark. The clinician picks per
consent. Everything else (template, language, decision maker, interpreter,
risks, witness) is the same form.

### 3.1 Paper

1. Choose template + language → **Print**. The `pdf`/`printing` packages render
   the template text, the patient's identifiers, a list of the risks with tick
   boxes, and the signature, thumbprint, witness and interpreter boxes. A short
   **consent reference** (e.g. `CN-4F7K2`) appears on the sheet and is
   reserved in the draft.
2. Patient signs or thumbprints on paper, witness and interpreter sign.
3. **Photograph** each page in the sheet (`image_picker`, camera). Multiple
   pages allowed.
4. Save → `method = paper`, photos uploaded to the private bucket, record
   created.

Thumbprints live on the paper path only; a screen cannot take one reliably.

### 3.2 On-screen

1. Choose template + language; the sheet shows the full text and risks, in
   large type and scrollable, to read aloud or hand to the patient.
2. **Signature pad**, one per signer: patient/decision maker (signature or
   drawn mark), witness, clinician. A new design-system component
   `AppSignaturePad`: a `CustomPainter` over a bordered surface, clear/undo,
   exports a PNG. Sized with `AppDimensions`; the pad keeps a fixed drawing
   height but its labels and buttons wrap at 200% text. No new package.
3. Save → each PNG uploaded and hashed, `method = on_screen`.

Either way, the chart can render the consent as a printable PDF afterwards
(text shown + signatures/photos), for the patient's copy or a referral.

### 3.3 Storage: a private bucket

Signed consent forms are identity documents with signatures and thumbprints.
They do **not** go in the public `attachments` bucket.

- New bucket `consents`, **private**.
- `evidence` stores **object paths**, never URLs. The client asks for a short
  signed URL when it displays one, which fixes the expiry problem that made
  `attachments` public (`20260822193900`).
- Storage RLS: read needs `view_patient_chart`; insert needs `record_consent`
  and a path under the patient's folder. No update/delete.
- Uploads go first; the RPC checks every path exists in the bucket before it
  accepts the record. An upload with no record is an orphan, cleaned up later.
  A record with no upload is impossible.

---

## 4. Blocking

### 4.1 In the database

A `before update` trigger on `public.actions`, in the style of
`guard_critical_finding` (`20261107100000`):

| Category | Blocked transition | Needs |
|---|---|---|
| `surgery` | status → `preOpCheckedIn` or `inProgress` | `consent_covers` ∈ {`given`, `emergency`} |
| `procedure` | status → the "performed" state (`inProgress`/`completed`; confirm during phase 2) | same |
| `blood` (phase 4) | issue / start transfusion | same, kind `transfusion` |

The trigger raises a clear `P0001` with the reason, e.g. *"No consent on file
for this operation. Record consent or an emergency override."* Service role
and migrations (`auth.uid() is null`) pass, as in the existing guards.

Cancelling, postponing and scheduling are **not** blocked: a list can be
built before consent is taken.

### 4.2 In the app

- `checkInToPreOp` / `transferToOT` check coverage first and open the consent
  sheet instead of failing. The database guard catches any other path.
- **Theatre list, surgery calendar, dossier, order cards:** a badge:
  `Consent: none` (danger), `refused` / `withdrawn` (danger), `given`
  (success), `emergency, awaiting cosign` (warning).
- **WHO sign-in:** the consent half of the tick becomes a read-only line from
  the record ("Given by guardian (father) · Arabic · interpreter A. Hassan ·
  paper"). Identity/site stay a tick. Sign-in cannot be completed while
  coverage is not `given`/`emergency`.
- The order forms lose their `consentObtained` toggles; in their place a
  status line and **Record consent**.
- The procedure note's "Consent" section is prefilled from the record.

---

## 5. Emergency override

`outcome = emergency_no_consent`, `decision_maker = none`, an
`emergency_reason`, by a clinician with `record_consent`.

**Decided: the second doctor confirms after**, as with verbal orders
(`20261016100000`). The gate opens on the first clinician's record, so a
damage-control laparotomy is never held up looking for a second doctor. The
unconfirmed override shows in the Action Centre until a **different** doctor
with `cosign_emergency_consent` confirms it, and is flagged overdue after N
hours (a setting, default to be agreed). `cosign_emergency_consent` refuses the
clinician who recorded the override.

Either way, when the patient regains capacity or family arrives, the clinician
records a normal consent or refusal for anything still to come (re-looks), and
the chart shows that the patient was informed.

---

## 6. Permissions

| Permission | Who | Allows |
|---|---|---|
| `record_consent` | doctors, surgeons, anaesthetists, senior nurses | take consent, refusal, withdrawal, emergency override |
| `cosign_emergency_consent` | doctors | cosign someone else's emergency override |
| `manage_consent_templates` | admin / medical lead | template editor |

Reading needs `view_patient_chart` (as every chart table since `20261025`).

---

## 7. DATABASE IMPACT

| Affected | Schema change | Migration | Data migration | RLS | Index | Breaking |
|---|---|---|---|---|---|---|
| `consent_templates` | new table | yes | seed 4–6 templates (EN/AR/FR) | read: active users; write: `manage_consent_templates` | `(code, version)` unique | no |
| `consents` | new table, checks, guard trigger | yes | none (booleans ignored) | read: `view_patient_chart`; write: RPC only | `(patient_id)`, `(encounter_id)`, GIN `(action_ids)` | no |
| `record_consent`, `cosign_emergency_consent`, `consent_covers` | new functions (definer; `anon` revoked) | yes | — | — | — | no |
| `actions` | new `before update` guard | yes | — | — | — | **yes, by design**: surgery/procedure progression now fails without consent |
| storage `consents` bucket | new, private | yes | — | as §3.3 | — | no |
| `roles.permissions` | 3 new permissions | yes | grant to clinical roles | — | — | no |
| `consentObtained` / `consentRecorded` in `actions.details` | none; left in place, no longer written or read | — | — | — | — | no |

Validate in a scratch database first; apply to the local stack only when the
app side ships in the same change, because the `actions` guard breaks any client still
toggling a boolean.

---

## 8. Phases

1. **Record**: migration (templates, consents, bucket, RPCs, guard on
   `consents`, permissions, seed templates); `Consent` / `ConsentTemplate`
   models, repository, streams; consent sheet with **both** capture paths
   (`AppSignaturePad`, print, photograph); a Consents list on the chart.
2. **Block**: `actions` guard, `consent_covers` view, badges on theatre list /
   calendar / dossier / orders, WHO sign-in reads the record, order forms drop
   the toggle, check-in/wheels-in open the sheet. Emergency override + cosign
   (Action Centre item).
3. **Templates**: admin editor (versioning, languages, risk lists,
   preview/print).
4. **More kinds**: transfusion (blood issue gate), clinical photography,
   leaving against advice at discharge, procedure note prefill.

Phase 1 is safe to ship on its own because nothing blocks yet. Phase 2's
`actions` guard goes to the database together with the app change that uses it.
