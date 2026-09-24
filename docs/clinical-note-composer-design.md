# Clinical Note Composer — Design & Plan

Status: Phases 0, 1a, 1b, 2a, 2b, 3a, 4a, 4b and 4c implemented 2026-09-22/23.
Phase 5 remains deferred by design. What is left is listed under "Where this
stands" below; §16 records the two decisions still open, and §13 is the order
the work landed in.

## Where this stands

| Phase | State |
|---|---|
| 0 — lifecycle, signing, RLS | `20260923200000_clinical_note_lifecycle.sql` |
| 1a — versions | `20260923300000_clinical_note_versions.sql` |
| 1b — note types, confidential gate | `20260923400000_clinical_note_types.sql` |
| 2a — composer state machine | `clinical_note_composer_controller.dart` |
| 2b — composer widget | `clinical_note_composer.dart` |
| 2c — wired into the chart | `clinical_note_composer_sheet.dart` |
| 3a — narrative provenance | `clinical_narrative.dart`, `20260923600000_…provenance.sql` |
| 4a — addenda | `20260923500000_clinical_note_addenda.sql` |
| 4b — copy-forward | `clinical_note_copy_forward.dart` |
| 4c — cosign queue | `20260923700000_clinical_note_cosign_queue.sql` |
| — | `20260923650000_fix_retracting_a_signed_note.sql` (Phase 0 bug) |

**The composer is wired in.** `ClinicalNoteComposerSheet` opens from the
timeline card and its detail sheet, for a note of any status, and owns the
lifecycle: sign, add an addendum, mark entered in error. Until this, all seven
migrations of note-lifecycle behaviour were reachable from nothing a clinician
could press.

What it did not take over at first was structured authoring. The eight
per-type forms in `clinical_entry_form_dialog.dart` still did that, and
reimplementing them in order to move a signature button would have been a
large rewrite of working clinical forms for no clinical gain. So the split at
the time was:

- **Lifecycle, for every note type** — the composer.
- **Structured authoring** — the existing form, and only while the note is a
  draft. The Edit button is now hidden on a signed note, where it opened a
  form whose save RLS refuses.

The composer derives its sections from the note's payload rather than knowing
the eight shapes, so a type added to the catalogue later is writable rather
than invisible; string fields become sections, structured objects are left to
their own editors via `structuredBody`.

Authoring migrates per type behind the same sheet. Still to do: the chart
rendering of parent-plus-addenda as a group, the copy-forward picker, and
wiring `DiagnosisManagementWidget` and `ClinicalActionCenterWidget` into
Assessment and Plan (Phase 3b).

**Not verified in a running app.** The web build compiles, serves and renders
with no console errors, but the app authenticates against a live Supabase
instance and mock mode is retired, so the composer could not be driven to on
screen without real credentials against real patient data. Everything below
the UI is covered by tests; the rendering is covered by widget tests, not by
having been looked at.

**Two bugs were found in already-shipped code**, both by exercising a success
path rather than reading it. `guard_clinical_entry_write()` named a column
Phase 1a dropped, which would have broken every MCI merge touching a signed
note; and the Phase 0 signature constraint made every signed note
unretractable. Neither was visible from Dart, and neither failed a migration.
The pattern in both: a refusal firing is not the same as the success path
working.

Phase 0 shipped one thing this document did not originally call for: a
BEFORE UPDATE guard trigger. RLS alone cannot carry the promise that a signed
note does not change, because every `security definer` function in this schema
writes clinical tables as their owner and bypasses policies entirely. §6 has
the reasoning, and it is also what made the MCI-merge interaction in §12 an
implementation concern rather than a future one.

Companion documents: `patient-tabs-design.md` (the encounter shell this
becomes a tab of), `shared-device-auth-design.md` (who the author is, and why
attribution is a server concern), `mci-mode-design.md` (the merge procedure
every new clinical table must be added to), `fluid-therapy-design.md`
(server-function and audit conventions this follows).

## Goal

A clinician opens an encounter, documents an initial assessment, and signs it.
The note must be fast to write, must not ask for anything the chart already
knows, and must end up as a record that can be attributed, dated and defended
months later.

The system already does most of the *writing* part well. It does almost none
of the *record* part. This design closes that gap without building a second
clinical data model beside the one that works.

## 1. Where the code is today

### 1.1 The documentation surface already exists

Before proposing anything, the honest accounting of what is already built:

| Capability | Where |
|---|---|
| Note entity and payloads | `clinical_entries` table; `clinical_entry.dart` (923 lines, 8 payload types) |
| Physical exam, one-tap Normal, structured abnormal findings | `exam_models.dart`, `exam_normal_by_default_widget.dart` |
| HPI chips, complaint templates | `hpi_models.dart` (`HpiDefinitions`, `ComplaintTemplate`) |
| Review of systems | `ros_models.dart`, `ros_normal_by_default_widget.dart` |
| Deterministic narrative generation | `ExamNarrativeGenerator`, `HpiNarrativeGenerator`, `RosNarrativeGenerator` |
| Contextual disclosure from chief complaint | `ExamContextEngine.getSuggestedSystemIds`, `RosContextEngine` |
| Body-map findings | `encounters.anatomical_injuries` (jsonb), `body_region.dart`, `trauma_tab.dart` |
| Coded diagnosis | `diagnosis_model.dart` — stage, clinical status, scope, priority, severity, certainty |
| Structured orders | `clinical_action_models.dart` (2,770 lines), `clinical_action_center_widget.dart` |
| Order sets | `clinical_plan_templates.dart` (`OrderSetTemplate`, suggestion by active diagnosis) |
| Draft autosave, disk-backed, cleared on user switch | `form_draft.dart`, `draft_persistence.dart` |
| Generic audit trail with its own RLS | `audit_events` (`20260904210000_audit_events_table.sql`) |

A one-tap Normal is already correct in the place it matters most: the default
state is `ExamSystemStatus.notExamined`, and `ExamNarrativeGenerator.generate`
skips those systems rather than asserting they were normal. Nothing in the
build silently creates a clinical finding.

The corollary is that this work is **not** "build a note composer". It is
"give the documentation that exists a lifecycle, a provenance and a shell".
Treating it as a greenfield build is the main way this goes wrong: it would
produce the parallel clinical model that must not exist.

### 1.2 What is missing

- **No lifecycle.** There is no status. A note is never draft, never signed,
  never amended. `clinical_entries` has `version` and `previous_version_id`
  but nothing that says a record is closed.
- **No signature.** No `signed_at`, no signer, no cosigner. The only
  attestation anywhere in the codebase is the WHO checklist's phase signatures
  (`20260907174557_surgical_dossier_attestation_and_versioning.sql`), which is
  a different concept and not reusable here.
- **Note types are closed.** `clinical_entries.type` is the Postgres enum
  `clinical_entry_type` with eight values. A department cannot add one.
- **No note-level audit.** `audit_events` exists and is the right table, but
  nothing writes note events into it.
- **Author is loosely typed.** `author_id text not null`, with `author_name`
  and `author_role` denormalised beside it. Everywhere else in the schema the
  convention is `*_by text` plus `*_by_id uuid references public.profiles(id)`.
  There is no foreign key, so there is no ownership predicate to write RLS
  against.
- **Indexes are partial.** `encounter_id`, `patient_id` and `created_at` are
  indexed. `type`, `author_id` and the future `status` are not, which are
  exactly the three columns a worklist of unsigned notes filters on.

### 1.3 What is actively unsafe

Two findings that outrank everything else in this document.

**Any clinician can rewrite any note.**

```sql
create policy clinical_entries_update on public.clinical_entries for update
  using (public.is_admin() or public.is_doctor() or public.is_nurse());
```

There is no ownership check and no immutability. A nurse can overwrite a
consultant's assessment, and the database will not object.

**The audit trail is client-controlled.** `edit_history` is built in Dart:
`updateClinicalEntry` (`database_service.dart:2171`) nests the previous entry
into the new one's history and sends the whole array. A client that sends a
different array wins. A trail the writer can choose is not a trail.

These are not new risks introduced by this design; they are present in
production today and this work must not build a signing dialog on top of them.
Signing enforced in Flutter is decoration.

**`edit_history` is also structurally wrong.** It is
`List<ClinicalEntry> editHistory` — each version embeds every prior version of
itself. Twenty edits carry twenty nested copies of the payload, so storage
grows with the square of the edit count. The migration that created it says as
much in a comment: it was kept "to match existing semantics exactly rather
than redesigning versioning."

## 2. Design principles

1. **Evolve `clinical_entries`; do not create `clinical_notes` beside it.**
   108 files in `lib/ui/features/patient` and a 129-file test suite depend on
   the current model. A parallel table is the failure this design exists to
   avoid.
2. **The note is not the database.** Vitals, diagnoses, orders and results
   stay in their own tables. The note references and renders them. This is
   already true and stays true.
3. **Structured findings remain authoritative.** Generated narrative is a
   rendering of them, never parsed back.
4. **Attestation is a server fact.** Status transitions happen in
   `security definer` functions, stamped with `auth.uid()` and server `now()`.
   A tablet with a wrong clock must not be able to reorder signatures.
5. **Local-first typing.** This is a field hospital. The typing buffer stays
   on the device; the server sees checkpoints, not keystrokes.
6. **Reuse the existing audit table.** `audit_events` is generic
   (`entity_type`, `entity_id`, `action`, `reason`, `changes`) and already has
   RLS gated on `view_audit_logs`. A tenth table would be a second audit model.
7. **Free text is always reachable.** Every structured section keeps its
   escape hatch, as the current widgets already do.

## 3. Architectural decisions

| Decision | Choice | Rationale |
|---|---|---|
| **Table strategy** | Evolve `clinical_entries` in place | Preserves data and keeps 129 tests meaningful; avoids the parallel model |
| **Status transitions** | Server RPCs only, never client `UPDATE` | Immutability must survive a modified or offline client |
| **Signature time** | Server `now()` inside the RPC | Device clocks are unreliable on shared tablets; signature order is evidentiary |
| **Versioning** | Flat `clinical_note_versions` table; drop recursive `edit_history` | Linear storage; a trail the client cannot truncate |
| **Note types** | `clinical_note_types` table, `type` migrated from enum to `text` + FK | Departments add types without a migration; keeps the eight existing values valid |
| **Audit** | Reuse `audit_events` with `entity_type = 'clinical_note'` | One audit model, existing RLS, existing viewer |
| **Author identity** | Add `author_profile_id uuid references profiles(id)`, backfill, keep `author_name`/`author_role` as display snapshots | Gives RLS an ownership predicate; denormalised name stays correct for historical rendering |
| **Amendment model** | Append-only addendum (see §16, decision 2) | Original signed content is never touched; matches "preserve the original" |
| **Cosigning** | Request row + notification, not a bare column | A column cannot express "awaiting cosign by Dr Y" |
| **Composer placement** | A tab widget in the encounter shell | Commit `633405c` made each tab its own widget; a 1,870-line dialog is the pattern being retired |
| **Drafts** | `FormDraft` locally; server checkpoint on section blur and close | 500 ms round trips to Supabase are wrong on a field link |
| **Templates and phrases** | Deferred | `ExamContextEngine` already does contextual disclosure; a rules engine is weeks of work for unproven benefit |

## 4. Domain model

### 4.1 Lifecycle

```
draft ──sign──▶ signed ──addendum──▶ signed (+ child addendum)
  │                │
  └──discard──▶    └──error──▶ entered_in_error
```

`status text not null default 'draft'`, constrained to
`('draft','signed','entered_in_error')`. Note that `amended` is deliberately
**not** a status: under the addendum model (§16) the parent stays `signed` and
carries children. A status that changes when a child is added would make the
parent row mutable again, which is the thing being prevented.

`entered_in_error` never deletes. The row stays, the UI renders it struck
through with its reason, and it is excluded from clinical summaries.

### 4.2 Attribution

Following the convention in
`20260907174557_surgical_dossier_attestation_and_versioning.sql`:

```sql
alter table public.clinical_entries
  add column if not exists status             text        not null default 'draft',
  add column if not exists author_profile_id  uuid        references public.profiles (id),
  add column if not exists signed_by          text,
  add column if not exists signed_by_id       uuid        references public.profiles (id),
  add column if not exists signed_at          timestamptz,
  add column if not exists cosigned_by        text,
  add column if not exists cosigned_by_id     uuid        references public.profiles (id),
  add column if not exists cosigned_at        timestamptz,
  add column if not exists created_from_id    uuid        references public.clinical_entries (id),
  add column if not exists parent_note_id     uuid        references public.clinical_entries (id),
  add column if not exists error_reason       text;
```

`note_type_id` is not in this list: it references `clinical_note_types`, which
lands in Phase 1, and Phase 0 leaves `type` on its existing enum.

`author_id`/`author_name`/`author_role` stay. The name and role are a snapshot
of who documented it at the time and must not follow a later profile edit —
a resident who becomes a consultant did not sign as one.

`author_profile_id` is backfilled where `author_id` parses as a uuid and the
profile exists, and left null otherwise. RLS treats a null as not-owned, which
fails closed.

### 4.3 Versioning

```sql
create table public.clinical_note_versions (
  id              uuid primary key default gen_random_uuid(),
  note_id         uuid not null references public.clinical_entries (id) on delete cascade,
  version_number  int  not null,
  payload         jsonb not null,
  change_type     text not null,           -- created | edited | signed | addendum | error
  created_by      text not null default '',
  created_by_id   uuid references public.profiles (id),
  created_at      timestamptz not null default now(),
  unique (note_id, version_number)
);
```

Written by trigger, not by the client. The existing recursive `edit_history`
is unnested into rows by the migration (depth-first, oldest first) and the
column is then dropped. No history is lost and nothing grows quadratically
afterwards.

### 4.4 Note types

```sql
create table public.clinical_note_types (
  id                  uuid primary key default gen_random_uuid(),
  code                text not null unique,
  name                text not null,
  description         text,
  category            text,
  requires_cosign     boolean not null default false,
  is_sensitive        boolean not null default false,
  allowed_permission  text,                -- e.g. 'enter_progress_note'
  active              boolean not null default true,
  sort_order          int not null default 0
);
```

Seeded with the eight existing enum values, then extended with the spec's
remaining types (procedure, operative, pre/post-operative, discharge summary,
transfer, follow-up, emergency). `clinical_entries.type` is migrated
`enum → text` with a FK to `code`, keeping every existing row valid and every
existing Dart `ClinicalEntryType.name` string matching.

`is_sensitive` is the hook for §12: a sensitive type reads under
`has_permission_strict`, not `has_permission`.

`requires_cosign` drives the cosign queue rather than hard-coding "resident
notes need an attending".

### 4.5 Sections, origin, and edited narrative

The eight typed payload classes stay. What they gain is per-section provenance,
stored inside the existing `payload` jsonb rather than in a new table:

```json
{
  "physicalExam": {
    "structured": { "abdomen": { "status": "abnormal", "tenderness": ["rlq"] } },
    "narrative":  "Abdomen soft with right lower quadrant tenderness…",
    "origin":     "generated",
    "edited":     false
  }
}
```

`origin` is one of `human | generated | dictated | ai`. Two reasons this is
not cosmetic:

- **AI content must be identifiable after a reload.** A UI-only "draft"
  badge survives exactly one round trip. Recorded per section, it survives
  forever.
- **`edited` protects clinician prose.** This is the failure mode the
  original specification does not address: what happens when structured
  findings change *after* the clinician has hand-edited the generated text.
  Regenerating silently would delete their words. The rule is: if
  `edited` is false, regeneration replaces the narrative; if true, the
  composer offers the new text as a diff and the clinician chooses. The
  structured object stays authoritative either way.

## 5. Server functions

Each is `security definer`, `set search_path = public`, permission-gated, and
stamps the actor from `auth.uid()`.

| Function | Behaviour |
|---|---|
| `sign_clinical_note(p_note_id)` | Requires ownership or `sign_clinical_note`; refuses if already signed; sets `status='signed'`, `signed_at=now()`, signer from `auth.uid()`; writes a `signed` version row and an `audit_events` row |
| `cosign_clinical_note(p_note_id)` | Requires `cosign_clinical_note`; refuses if unsigned or self-cosigned by the author; stamps cosigner |
| `add_note_addendum(p_parent_id, p_reason, p_payload)` | Requires the parent to be signed; inserts a child row with `parent_note_id`, its own author, `status='draft'` |
| `mark_note_entered_in_error(p_note_id, p_reason)` | Requires `amend_clinical_note`; sets status and `error_reason`; never deletes |

New permissions to add to `app_permissions.dart` and the roles matrix:
`sign_clinical_note`, `cosign_clinical_note`, `amend_clinical_note`, and
`read_sensitive_note`, which arrives with the select policy in Phase 1.
`enter_progress_note` already exists and continues to gate authorship.

## 6. Authorization

Replacing the current blanket policies. The `update` and `delete` policies
land in Phase 0; the `select` policy below waits for Phase 1, because its
sensitive-type branch reads `clinical_note_types.is_sensitive` and that table
does not exist yet. Nothing sealed lives in `clinical_entries` today — MHPSS
narratives sit in `mhpss_session_notes` behind their own seal — so the
existing `is_active_user()` select policy stands until then.

```sql
-- read: active users, except sensitive types which need the strict permission
create policy clinical_entries_select on public.clinical_entries for select using (
  public.is_active_user()
  and (
    not exists (
      select 1 from public.clinical_note_types t
       where t.code = clinical_entries.type and t.is_sensitive
    )
    or public.has_permission_strict('read_sensitive_note')
  )
);

-- write: only your own draft, only ever a draft
create policy clinical_entries_update on public.clinical_entries for update using (
  status = 'draft'
  and author_profile_id = auth.uid()
  and public.has_permission('enter_progress_note')
) with check (status = 'draft');
```

The `with check (status = 'draft')` is the load-bearing clause: it means no
client `UPDATE` can ever move a row into `signed`. That transition exists only
inside `sign_clinical_note`, which is the point.

`has_permission_strict` rather than `has_permission` for sensitive types is
deliberate and follows the reasoning already recorded in
`20260922900000_admin_bypass_opt_in.sql`: an administrator who can run the
hospital must not thereby be able to read a counselling note.

## 7. The composer widget

`ClinicalNoteComposer` is a tab widget in the encounter shell, taking
`patient`, `encounter`, `noteType` and an optional `existingNote`. It composes
the widgets that already exist — `HpiChips`, `RosNormalByDefaultWidget`,
`ExamNormalByDefaultWidget`, `DiagnosisManagementWidget`,
`ClinicalActionCenterWidget` — rather than reimplementing any of them.

Responsive behaviour follows `patient-tabs-design.md`: sections inline and
expandable, a sticky action bar on narrow widths, and no full-screen dialog.
`clinical_entry_form_dialog.dart` (1,870 lines) is absorbed and deleted.

Performance follows the existing house rules: `ListView.builder` for the note
timeline, `RepaintBoundary` around exam cards and timeline nodes, and per-
section `ValueNotifier`s so a keystroke in Chief Complaint does not rebuild the
examination.

The note timeline lists header rows only — id, type, author, time, status —
and fetches a payload on open. A `clinical_note_headers` view keeps that
query off the jsonb column.

## 8. Drafts and autosave

`FormDraft` keeps its current role unchanged: it is the typing buffer, mirrored
to disk by `DraftPersistence`, debounced, and cleared by `clearAll` on sign-out
and user switch (`shared-device-auth-design.md`).

What is added is a coarser server checkpoint — on section blur, on tab change,
and on close — writing the draft row through `updateClinicalEntry`. Not every
500 ms. On a satellite link, a keystroke-rate write loop is a queue of failed
requests, and the local mirror already protects against the realistic loss
(battery, browser refresh, crash).

Status display per the specification's §38: `Saving…`, `Saved just now`, shown
inline, never as a dialog.

## 9. Copy-forward

`[Copy Previous]` creates a new draft and records `created_from_id`. It never
writes to the source note.

Selective by section, and with a hard exclusion list. These are never carried
forward, because a stale value presented as current is the specific way
copy-forward harms patients:

- vitals
- current medication status
- oxygen requirement
- current lab values
- fluid balance

Those sections are instead re-populated from their source tables at open time.
Everything copied is banner-marked with its source date until the clinician
has touched the section.

## 10. Amendments

Under the addendum model: the parent row is untouched forever. An addendum is
a child `clinical_entries` row with `parent_note_id` set, its own author, its
own signature, and its own `reason`. The chart renders parent then children in
time order:

```
Initial Assessment — signed by Dr A, 2026-09-21 14:20
  Addendum — Dr B, 2026-09-22 18:20
  Reason: CT result available after signing
```

## 11. Audit

Into `audit_events`, with `entity_type = 'clinical_note'` and `entity_id` the
note id. Actions: `created`, `opened`, `edited`, `signed`, `cosigned`,
`addendum_added`, `entered_in_error`, `copied_from`. Written by trigger and by
the RPCs, never by the client.

`changes` carries a field-level delta, not a full payload snapshot — the
snapshot belongs in `clinical_note_versions`, and duplicating it into every
audit row is what the specification's §32 warns against.

`opened` is logged for sensitive types only. Logging every read of every note
in a mass-casualty influx would write more audit rows than clinical ones, and
the MHPSS access log (`mhpss_note_access_log`) is the precedent for scoping it
to material that warrants it.

## 12. Interactions with existing subsystems

These four are the reason a generic note design cannot be dropped into this
codebase unmodified.

**MCI patient merge.** `merge_mci_patient` repoints roughly twenty-five tables
from a disaster record onto an identified patient, and
`20260922500000_merge_includes_therapies.sql` exists precisely because a new
clinical table was once added without updating it. `clinical_entries` is
already handled; `clinical_note_versions` must be added, and the addendum
children follow their parent automatically because they live in the same
table. **A note table absent from the merge orphans notes onto a tombstone.**

**MHPSS sealed notes.** `mhpss_session_notes` reads under
`has_permission_strict('read_mhpss_note')` with its own access log. A generic
`select using (auth.uid() is not null)` on a table that could hold counselling
content would break that seal. Hence `is_sensitive` on the note type and the
strict-permission branch in §6.

**Consent withdrawal.** `20260922800000_consent_withdrawal.sql` already
governs what may be read after a patient withdraws. Note reads must honour it
on the same terms as the therapy records do.

**Connectivity.** Signing requires the server, because the signature time and
the actor both come from it. A composer that cannot reach Supabase keeps the
draft locally and disables `Sign` with a clear reason — it does not sign
optimistically and reconcile later. An attestation recorded before the server
agreed it happened is not an attestation.

## 13. Migration roadmap

### Phase 0 — Close the authorization hole (`2026xxxx_clinical_note_lifecycle.sql`)

Ships alone, before any UI work.

- Lifecycle and attribution columns (§4.2); backfill `author_profile_id`.
- `sign_clinical_note`, `cosign_clinical_note`,
  `mark_note_entered_in_error` (§5).
- Replace `clinical_entries_update` and `clinical_entries_delete` (§6). The
  select policy waits for Phase 1 with the types table it depends on.
- A BEFORE INSERT trigger stamping authorship, and a BEFORE UPDATE guard, so
  the lifecycle holds against `security definer` writers that bypass RLS.
- Add the new permissions to `app_permissions.dart` and the roles matrix.

### Phase 1 — Provenance

Split in two, because the versions work forces Dart changes and the note-type
work does not.

**Phase 1a — versions** (`20260923300000_clinical_note_versions.sql`), done:

- `clinical_note_versions`; unnest `edit_history` into it; drop the column.
- `snapshot_clinical_entry_version()`, an AFTER trigger. The table carries no
  insert, update or delete policy, so nothing reachable from the client can
  write a version.
- Audit rows for `created` and `edited` (§11); the Phase 0 transitions already
  write their own, with the retraction reason attached.
- `ClinicalNoteVersion`, `ClinicalEntry.fromTypedPayload`, and
  `getClinicalNoteVersions` on the service; the history dialog reads the table
  rather than the note.
- The last of the §35 indexes (`type`); the rest landed in Phase 0.

`clinical_note_versions` is **not** added to `merge_mci_patient`, and that
bullet was a mistake in this document rather than an omission in the build. The
table is keyed by `note_id` alone and carries no `patient_id`, so it follows
its note through a merge with nothing to repoint. Denormalising `patient_id`
would have created exactly the obligation §12 warns about.

One thing Phase 1a had to repair in Phase 0: `guard_clinical_entry_write()`
named `new.edit_history` among the content columns it refuses to see changed on
a signed note. plpgsql resolves record fields at run time, so dropping the
column compiled cleanly and then raised on every later update of a non-draft
note — including `merge_mci_patient` moving a signed note, the case Phase 0
went out of its way to preserve. The guard is restated without the term, the
migration refuses to deploy if any function still names the column, and a test
sweeps every function body for it. It surfaced only by applying the migration
to a scratch database and exercising a merge afterwards; nothing in Dart would
have shown it.

**Phase 1b — configurable note types**
(`20260923400000_clinical_note_types.sql`), done:

- `clinical_note_types`; the eight in-use codes seeded active, six further
  types from §5 seeded inactive; `clinical_entries.type` migrated from enum to
  text with a foreign key, and the enum dropped.
- The `read_sensitive_note` gate from §6, on the note **and** on its version
  trail — the trail holds the same payload, so gating one without the other
  would be a locked door beside an open one. Nothing is marked sensitive yet.
- `clinical_note_headers` view for the timeline (§27).

Two things this phase had to get right that the design did not anticipate.

**An unknown type must not be relabelled as a known one.**
`ClinicalEntryType.fromString` fell back to `initialAssessment`. That was
unreachable while `type` was an enum, but the moment a facility can add a code,
every note of a new type would have been presented as an initial assessment —
a clinical claim, made silently, on a record somebody signs. The fallback is
now `genericNote`, which is what such a note actually is: a title and a
narrative. The eight Dart payload classes remain the shapes the app can render;
the catalogue is display and policy metadata, not a schema for arbitrary
content.

**A Postgres view runs as its owner.** `clinical_note_headers` was written
without `security_invoker`, so it read `clinical_entries` as the table owner
and returned the sensitive-typed rows the policy two sections above exists to
withhold. In the scratch database a doctor without `read_sensitive_note` saw
one note through the table and two through the view. Worse, the test covering
it passed — it asserted the *comment* claiming the gate was inherited. The view
is now `security_invoker`, the migration refuses to deploy without it, and the
test asserts the reloption. **Assert the mechanism, never the prose describing
it.** Seven pre-existing blood-bank views share the owner-rights pattern and
are queued for a separate audit.

### Phase 2 — The composer shell

**Phase 2a — the state machine**
(`lib/ui/features/patient/controllers/clinical_note_composer_controller.dart`),
done:

- `ComposerStatus` and the subtle status line §38 asks for. None of the states
  is a dialog: a clinician mid-sentence is never interrupted to be told their
  work was saved.
- Editability is enforced here as well as on the server, so the UI can disable
  a field rather than let somebody type into it and be refused on save.
- Checkpoints, not keystrokes. §29 suggests a 500 ms debounce straight to
  Supabase; on a field link that is a queue of failed requests, and the local
  draft mirror already survives the realistic ways typing is lost. The default
  is 20 seconds, with an immediate checkpoint on focus loss, tab change and
  close.
- A failed save never discards typing. The text stays in the buffer, the
  status says the server has not got it, and signing is refused until it has —
  signing what the server has not received would attest to the wrong text.
- Signing is blocked by an unreviewed AI draft (§21) and by an undecided
  regeneration, since signing while two versions of a sentence are on offer
  would attest to whichever happened to be showing.
- `setSection`, `applyAiDraft` and `applyDictation` are the way sections
  change. Assigning into the map directly updates it without marking the note
  dirty, and the text would sit un-checkpointed.

**Phase 2b — the widget**
(`lib/ui/features/patient/widgets/clinical_note_composer.dart`), done:

- Takes a controller rather than building one, so the state machine stays
  independently testable and any host — an encounter tab, a dialog, a full
  screen — can supply it.
- Responsive by laying out differently, not by shrinking (§48): narrow is one
  column with the actions pinned to the bottom, wide adds a section list
  beside them. Same section widgets in both.
- The signing dialog (§30), the attribution line (§4: documented-by and
  signed-by are different questions), the addendum and retraction banners
  (§31), and the status line (§38) which is never a dialog.
- The regeneration diff from Phase 3a, showing both the clinician's wording
  and the proposed text with both answers available — a clinician cannot
  choose what they cannot see.
- Provenance is named in words next to an icon, never carried by colour or
  shape alone (§50).

**Since wired in, and the form deleted.** The composer is the only editor:
the notes tab, the timeline card, the ER canvas, the OPD visit and the
resuscitation tab all open it, the narrative types in its sections and the
initial assessment and Full Hx & Ex with a structured body beneath them
(`structured_note_body.dart`). `clinical_entry_form_dialog.dart` and the
Full Hx & Ex wizard are gone; the old form route redirects to the notes tab.

Two Flutter-specific traps this hit, both found by the widget tests:
assigning to a `TextEditingController` inside `build` notifies its listeners
and schedules another build, so the widget never settles — external text
changes are adopted in an `ever` worker instead. And `testWidgets` runs in a
fake-async zone, so awaiting a service call that uses `Future.delayed` waits
on a clock that is not running; the tester has to pump instead.
`checkpointDelay` of `Duration.zero` now disables the automatic checkpoint, so
no timer outlives a test.

#### Original plan

- `ClinicalNoteComposer` as an encounter tab, hosting the existing widgets.
- Server draft checkpoints; status chip.
- Signing dialog wired to the RPC.
- Delete `clinical_entry_form_dialog.dart`.

### Phase 3 — Narrative integrity

**Phase 3a — provenance and the regeneration rule**
(`lib/data/models/clinical_narrative.dart`,
`20260923600000_clinical_note_narrative_provenance.sql`), done.

§4.5 of this document said provenance would live inside the note's existing
`payload` jsonb and needed no migration. That was wrong, and the composer's
round-trip test is what found it: `payload` is not free-form, it is serialised
by whichever of the eight typed Dart classes matches the note's type, and each
emits its own known keys and drops the rest. An AI-drafted section came back
from a save as plain text with no sign it had ever been AI-drafted — which is
exactly the claim §21 depends on. It has a column of its own now, which is
also the more honest place for it: the payload is what the clinician
documented, provenance is a statement about how that text was produced.

That column is written by the client, unlike everything else these phases
added. Only the client can know whether a sentence was typed, dictated,
generated or drafted by a model; the server sees a string either way. What the
server does guarantee is that the claim cannot be changed afterwards — the
guard trigger counts provenance as content, so a signed note's AI-drafted
section can never be relabelled as clinician-written.

- `SectionNarrative` carries the structured findings, the narrative, its
  `origin` (human, generated, dictated, ai, unknown) and whether a clinician
  has edited it.
- `ClinicalNarrativeReconciler.regenerate` returns what regeneration *would*
  do rather than doing it. Untouched generated text is replaced; text a
  clinician wrote is kept and the new sentence is offered alongside. The
  structured findings move either way — §13 makes them authoritative, so
  holding them back to match stale prose would preserve the wrong half.
- Text from before provenance existed reads as `unknown` and is treated as
  protected. A note written last month must not have its wording rewritten by
  a generator the first time somebody opens it, and nobody can say whether a
  person or a generator produced it.
- `ClinicalNarrativeGuard` blocks signing while any section holds an
  unreviewed AI draft, and names the sections. §21 said AI content must be
  identified; a flag nothing checks is decoration, so this is the check.
  Editing an AI draft counts as reviewing it — a clinician who rewrote the
  sentence has evidently read it. Dictation does not block: it is a transcript
  of something the clinician said.

Still to do in Phase 3: the composer surfacing the diff, and wiring
`DiagnosisManagementWidget` and `ClinicalActionCenterWidget` into Assessment
and Plan. Both wait on Phase 2.
- Wire `DiagnosisManagementWidget` and `ClinicalActionCenterWidget` into
  Assessment and Plan. Wiring, not building.

### Phase 4 — Addenda, copy-forward, cosign

Brought forward ahead of Phases 2 and 3. Phase 0 shipped a signed note with
exactly one correction path — retract the whole thing — which is right for a
note written on the wrong patient and far too blunt for a result that arrived
after signing. That gap is in released code, so it outranked the composer.

**Phase 4a — addenda** (`20260923500000_clinical_note_addenda.sql`), done:

- `add_note_addendum`, creating a child note with `parent_note_id` and a
  mandatory reason. It contains no `update` of `clinical_entries` at all, and
  the migration refuses to deploy if one ever appears: "the parent is not
  touched" is the property §16 chose append-only addenda to preserve.
- Three refusals — a draft parent (that is editing), a retracted parent (an
  addendum would imply it still stands), and an addendum to an addendum (a
  chain would have to be walked to know what a note says).
- `clinical_entries_addendum_reason_check`, symmetric: a reason without a
  parent is as wrong as a parent without a reason.
- The lifecycle finally reaches Dart. Phase 0 added the columns and no model
  fields, so `ClinicalEntry` did not know a note could be signed.
  `ClinicalNoteStatus` and eleven fields are read from the row and written
  back in none of them — `_clinicalEntryServerOwnedKeys` keeps them out of the
  written row while keeping them out of the payload, which is what an
  unlisted key falls into.
- `signClinicalNote`, `cosignClinicalNote`, `markNoteEnteredInError` and
  `addNoteAddendum` across all three service implementations. The mock
  reproduces every server refusal, because a mock that accepts what the
  database rejects teaches the UI the wrong lesson.

**Phase 4b — copy-forward**
(`lib/data/models/clinical_note_copy_forward.dart`), done:

- `ClinicalNoteCopyForward.from` produces a new draft, never touches the
  source, and records `createdFromId`.
- The §19 exclusion list is enforced in the model, not by the picker. A section
  named there is refused even when the clinician explicitly ticks it, and the
  result reports it as withheld rather than letting it quietly not appear. A
  safety rule that depends on a UI remembering to leave a box unticked is not a
  safety rule. The same sections are left out of `offerableSections`: a
  checkbox that does nothing is worse than no checkbox.
- A copy never inherits the signature. §18 requires the clinician to review
  copied content before signing it as their own, and arriving pre-signed would
  skip precisely that.
- Copying a retracted note is refused: it would reinstate content somebody
  withdrew.
- `outstandingReview` flags a copied examination. §18 permits copying one, and
  an examination carried forward is the classic way a note becomes fiction —
  nobody re-examined the abdomen, but the note says somebody did.

**Phase 4c — the cosign queue**
(`20260923700000_clinical_note_cosign_queue.sql`), done:

- `clinical_notes_awaiting_cosign`: signed, of a type whose `requires_cosign`
  is set, not yet cosigned. Driven by the catalogue rather than listing every
  signed note — a queue that lists everything is a queue nobody reads.
  `security_invoker`, so a reader sees only the notes their own policies
  allow.
- `sign_clinical_note` restated to notify everyone holding
  `cosign_clinical_note`, minus the signer. A failed notification is caught
  and warned rather than failing the signature: the signature is the clinical
  record, the notification is a convenience, and the queue view finds the note
  either way.

**And a Phase 0 bug it found** (`20260923650000_fix_retracting_a_signed_note.sql`).
The signature constraint was written as an equality:

```sql
check ((status = 'signed') = (signed_at is not null and signed_by_id is not null))
```

Retracting a signed note moves status to `entered_in_error` and leaves the
signature in place — correctly, because the record should go on showing who
attested to what was later withdrawn. The constraint then read
`(false) = (true)` and refused the update, so **every signed note has been
unretractable since Phase 0**, and `mark_note_entered_in_error` only ever
worked on drafts. A note written on the wrong patient could not be taken back.
It is an implication now: a draft carries no signature, a signed note carries a
whole one, a retracted note keeps whatever it had.

It survived Phase 0's own verification because that exercised
`mark_note_entered_in_error` only far enough to watch it refuse a blank reason.
A refusal firing is not the same as the success path working — worth
remembering for the remaining phases.

Still to do in Phase 4: the chart rendering of parent-plus-addenda and the
copy-forward picker UI. Both wait on Phase 2 being wired in.

### Phase 5 — Deferred until asked for

Templates and their three tables, conditional-section logic, smart phrases,
the dictation abstraction, AI drafting hooks. None of these are on the path to
a signed, attributable note, and `ExamContextEngine` already supplies the
contextual disclosure that the template engine was meant to provide.

## 14. Testing

Following the existing suite's conventions:

- `clinical_note_lifecycle_test.dart` — status transitions; signing twice is
  refused; a signed note rejects `updateClinicalEntry`.
- `clinical_note_rls_test.dart` — in the style of `mci_rpc_guards_test.dart`:
  another clinician cannot update my draft; nobody can `UPDATE` a signed row;
  a sensitive type is invisible without the strict permission.
- `clinical_note_version_test.dart` — the `edit_history` unnesting preserves
  order and content; versions are append-only.
- `clinical_note_merge_test.dart` — an MCI merge repoints notes, versions and
  addenda, and leaves nothing on the tombstone.
- `clinical_note_copy_forward_test.dart` — the exclusion list holds; the
  source note is byte-identical afterwards.
- `clinical_note_composer_test.dart` — widget test: draft, close, reopen,
  sign, attempt edit, add addendum.
- `clinical_narrative_edit_test.dart` — a hand-edited narrative survives a
  structured-data change.

Migrations are validated against a scratch database with the usual stubs, not
by resetting the development database.

## 15. What this design deliberately does not do

- It does not create `clinical_notes`, `clinical_note_sections`,
  `clinical_note_amendments` or `clinical_note_audit`. Four of the ten tables
  originally proposed are either the existing table under a new name or the
  existing `audit_events`.
- It does not build a template engine or a conditional-logic evaluator.
- It does not parse narrative back into structured data, anywhere, ever.
- It does not let the client decide what the audit trail says.

## 16. Open decisions

Both must be settled before Phase 0 opens. The working assumption in this
document is marked.

**1. Evolve `clinical_entries`, or create `clinical_notes` and migrate?**
*Working assumption: evolve in place.* The argument for a new table is a
cleaner model unburdened by eight nullable payload columns. The argument
against is 108 files in the patient feature, a 129-file test suite, the mock
`DatabaseService` (8,194 lines) that those tests run against, and the merge
procedure — all of which would need to move at once. Evolving in place gets
the safety fixes shipped in days rather than after a migration of everything.

**2. Addendum or amendment?**
*Working assumption: addendum, append-only.* The original specification uses
both terms for the same thing, and they are not the same thing. An addendum
appends and leaves the signed text untouched; an amendment creates a revised
version that supersedes it while the original is retained. Addendum is simpler,
is what most field documentation actually needs, and keeps the signed row
genuinely immutable — a property §6 depends on. If revised versions are
required, `clinical_note_versions` already supports them and the status enum
gains `amended`, but the immutability argument in §4.1 has to be revisited.
