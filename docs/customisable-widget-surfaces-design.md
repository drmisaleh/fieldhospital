# Customisable Widget Surfaces — Design Document

**Status:** Landed — Stages 0–7
**Date:** 2026-09-23
**Scope:** Let each clinician arrange the widgets on a screen — reorder, resize, remove, re-add from a
gallery — and build that arrangement machinery once, so any screen can opt in. The encounter chart's
Overview tab is the first surface; the dashboard home is the second, and exists to prove the first one
did not bake itself in.

---

## 1. Motivation

The encounter Overview tab is a fixed `Column` of six blocks in a hardcoded order
(`lib/ui/features/patient/widgets/encounter/overview/encounter_overview_tab.dart:59`). A nurse doing
obs wants vitals at the top. A surgeon on a ward round wants the specialty lenses and the pending
operative work first. A physio wants neither. All three get the order a developer picked, and the only
responsiveness in the tab is one hand-rolled `LayoutBuilder` at `maxWidth >= 850` fusing two blocks
into a row.

This is not a cosmetic complaint. In a field hospital the landing view of a chart is read in seconds,
often standing up, often mid-interruption. What sits in the first screenful decides what gets noticed.
A view the clinician arranged themselves is read faster than one they have learned to scroll past.

The same argument applies to the dashboard home, the ER and OT portals, and the surgical dossier — all
of which are hardcoded card stacks today. So the arrangement machinery is built as a **surface**
concept from the start, not as a feature of one tab.

---

## 2. Current architecture

### 2.1 The Overview tab

`EncounterOverviewTab` (`encounter_overview_tab.dart:30`) is a `StatelessWidget` taking nine
constructor parameters and returning a plain `Column` of six blocks:

| # | Block | Symbol | Where |
|---|---|---|---|
| 1 | Current clinical status (3 columns) | `buildEncounterClinicalStatusSection` | `overview/encounter_clinical_status_section.dart:26` (575 lines) |
| 2 | Active specialty care modules | `buildEncounterSpecialtyLensesSection` | `overview/encounter_specialty_lenses_section.dart:16` |
| 3 | Compact visit metadata strip | `_buildCompactVisitMetadataStrip` | private, `encounter_overview_tab.dart:156` |
| 4 | Vitals + anthropometrics | `EncounterVitalsAnthropometricsSection` | `encounter/encounter_vitals_section.dart:19` (714 lines) |
| 5 | Recent activity + pending actions | `_buildRecentActivitySection` / `_buildPendingActionsSection` | private, `:252` and `:365` |
| 6 | Discharge summary (conditional) | `buildEncounterDischargeCard` | `encounter/disposition/encounter_discharge_card.dart:83` |

Note the inconsistency the refactor has to absorb: blocks 1, 2 and 6 are top-level `Widget`-returning
**functions**, blocks 3 and 5 are **private** functions inside the tab file, and block 4 is the only
real `StatelessWidget`.

### 2.2 The blocks are not pure

This is the single most important constraint on any redesign. The block bodies do not merely render
what they are handed — they reach into GetX and up the widget tree during `build`:

- `Get.find<SurgeryController>()` — `encounter_overview_tab.dart:374`, `encounter_clinical_status_section.dart:38`
- `Get.isRegistered/find<DiagnosisController>()` — `encounter_clinical_status_section.dart:44`
- `Get.isRegistered/find<MedicationController>()` — `encounter_clinical_status_section.dart:89`
- `Get.find<AuthController>()` — `encounter_discharge_card.dart:87`
- `PatientScope.sessionOrFocused(context)` — `encounter_overview_tab.dart:521`,
  `encounter_clinical_status_section.dart:67,130,271`, `encounter_vitals_section.dart:161`

So a block must be built **inside the chart's widget tree**, with a real `BuildContext` that has the
`PatientScope` ancestor. Nothing may build a block off-tree — not for measurement, not for a drag
preview, not for a gallery thumbnail. See §5.4, which is where this becomes a wrong-patient hazard.

### 2.3 What already exists to build on

| Existing | Reused for |
|---|---|
| `ChartSection` — `lib/ui/features/patient/widgets/charts/chart_sections.dart:32` | The descriptor-registry shape. Its own comment states the intent: "A descriptor rather than an enum, which is the whole point: a module can add a section without anyone editing the switch that used to list them all." |
| `_DraggableTab` — `lib/ui/features/workspace/widgets/tab_strip.dart:225` | Drag-to-reorder mechanics. |
| `DraftPersistence` — `lib/ui/features/patient/controllers/draft_persistence.dart:35` | The store shape: swappable `static instance`, synchronous cached `read`, debounced flush. |
| `AuthController.can` / `canAny` / `permissionsReady` — `auth_controller.dart:324` | Per-widget gating. |
| `DegradedAccessBanner` — `lib/ui/features/auth/widgets/degraded_access_banner.dart` | How this app admits that something is not working. |

### 2.4 `Reorderable*` is prohibited in this codebase

`tab_strip.dart:216-224` records the reason, found the hard way:

> Deliberately plain `Draggable`/`DragTarget` rather than `ReorderableListView`. The reorderable
> builds its items during layout and mutates the list from inside that pass, which — with Get
> rebuilding synchronously and the routed page sharing the same layout pass — produced "A
> _RenderLayoutBuilder was mutated in _RenderLayoutBuilder.performLayout" on every drag.

Everything in this design follows that: no `Reorderable*`, and no layout algorithm that runs inside
`performLayout`.

---

## 3. Target architecture

```
lib/ui/features/workspace/widget_surface/
  models/surface_widget.dart          SurfaceWidgetMeta, SurfaceWidget<A>, SurfaceRegistry<A>, SurfaceRegistries
  models/surface_grid_packing.dart    packRows() — pure
  controllers/surface_layout_controller.dart
  controllers/surface_layout_store.dart
  widgets/surface_grid.dart           SurfaceGrid<A>
  widgets/surface_widget_frame.dart   edit chrome, Draggable/DragTarget
  widgets/surface_resize_handle.dart
  widgets/surface_edit_bar.dart
  widgets/surface_gallery_dialog.dart
  widgets/surface_layout_notice.dart
lib/data/models/surface_layout.dart
lib/data/repositories/surface_layout_repository.dart
lib/app/theme/app_breakpoints.dart
```

`workspace/` is where this app already keeps chrome that no single feature owns — `workspace_shell.dart`,
`tab_strip.dart`, `patient_scope.dart`, `routing/`. Putting the framework under `patient/` would make
the dashboard depend on the patient feature to get a grid. The serialised layout model lives in
`lib/data/models/` with every other serialised model, so the service layer never imports from `lib/ui/`.

A surface's own descriptors stay in that surface's feature —
`lib/ui/features/patient/widgets/encounter/overview/encounter_overview_widgets.dart`, deliberately the
same kind of file as `chart_sections.dart`.

### 3.1 Typed args: generics with a non-generic metadata supertype

`SurfaceWidgetMeta` carries everything that is not the body: id, labels, spans, permissions, flags.
`SurfaceWidget<A> implements SurfaceWidgetMeta` adds the two function fields, `build` and `visibleWhen`.

The payoff: `SurfaceLayoutController`, `SurfaceLayoutStore`, `packRows` and the whole persistence path
take `SurfaceWidgetMeta` and are therefore **free of the type parameter**. Only `SurfaceGrid<A>` and
the gallery's add-list need `A`, and Dart infers it from the registry at the single call site.

An untyped `Map<String, Object?>` args bag was rejected: `ChartSectionArgs` is the established
precedent, and Overview's payload is nine fields including two callbacks, so a bag means nine
runtime-failing casts per body and no compiler help on a rename.

**`BuildContext` is a `build` parameter, never a field on args** — `build(BuildContext, A)`. The
context comes from inside the grid, which is inside the chart tree, which is what keeps §2.2 working
with zero edits to the four big section files.

### 3.2 `SurfaceWidget<A>`

| Field | Type | Purpose |
|---|---|---|
| `id` | `String` | Stable persisted key, snake_case. **Never renamed** — a rename orphans every saved layout that names it. Retiring an id is safe: reconciliation drops unknown ids. |
| `title` | `String` | Gallery label, edit-mode frame label, drag chip. Read mode does not render it — the bodies draw their own headers via `buildEncounterSectionHeader`. |
| `subtitle` | `String` | One line in the gallery saying what is inside. |
| `icon` | `IconData` | Gallery and drag chip. `LucideIcons.*`. |
| `defaultColSpan` | `int` 1..12 | Span when added from the gallery, or when a role default omits one. |
| `minColSpan` / `maxColSpan` | `int` | Resize clamps, set from **measured** content minimums (§5.8), not guessed. |
| `defaultRowSpan` | `int` | In units of `kSurfaceRowUnit = 48.0`. |
| `minRowSpan` / `maxRowSpan` | `int` | Resize clamps. |
| `permission` | `String?` | Checked with `can`. `null` = ungated. |
| `anyPermission` | `List<String>` | Checked with `canAny`. |
| `suitsRoles` | `Set<String>?` | **Advisory only** — drives the gallery's "Recommended for you" chip and helps author defaults. Permissions are the gate; this is not one. |
| `removable` | `bool` = `true` | `false` = safety-critical. No remove control, and reconciliation re-inserts it if a layout lacks it. See §3.10. |
| `pinnedFirst` | `bool` = `false` | Always `placements[0]`, always full width, no drag handle. At most one per surface. |
| `repeatable` | `bool` = `false` | May appear more than once; each placement then carries an `instanceId`. |
| `clampToRowSpan` | `bool` = `false` | Hard height at `rowSpan × 48` with internal scroll, instead of `rowSpan` as a minimum. |
| `visibleWhen` | `bool Function(A)?` | Conditional presence, replacing the `SizedBox.shrink()` early returns the sections do today. |
| `build` | `Widget Function(BuildContext, A)` | The body. |

### 3.3 `SurfaceRegistry<A>`

```dart
abstract class SurfaceRegistryMeta {
  String get surfaceKey;                                  // 'encounter_overview'
  String get displayName;                                 // 'Overview'
  List<SurfaceWidgetMeta> get metas;
  Map<String, List<SurfacePlacement>> get roleDefaults;    // role id -> placements
  List<SurfacePlacement> get universalDefault;
  SurfaceWidgetMeta? metaById(String id);
}

abstract class SurfaceRegistry<A> implements SurfaceRegistryMeta {
  List<SurfaceWidget<A>> get widgets;
  SurfaceWidget<A>? byId(String id);
}
```

`SurfaceRegistries.all` is a static index of the metadata views, so a layout can be primed at sign-in
and a controller constructed without knowing any surface's arg type. **Adding a surface is one entry
there plus one registry file**, and it then gets edit mode, the gallery, persistence, reconciliation
and role defaults with no change under `widget_surface/`. Stage 7 is the test of that claim.

### 3.4 `SurfaceLayout` / `SurfacePlacement`

Hand-written `fromMap`/`toMap`/`copyWith` — this repo has no freezed or json_serializable.

`SurfacePlacement`: `widgetId` (`widget_id`), `instanceId` (`instance_id`), `colSpan` (`col_span`),
`rowSpan` (`row_span`).

| `SurfaceLayout` field | JSON | Purpose |
|---|---|---|
| `surfaceKey` | column | `'encounter_overview'`. |
| `placements` | `placements` | **Order is reading order.** Rows are derived from it by greedy packing. |
| `removedIds` | `removed` | Widgets the clinician deliberately took out. Makes a removal stick across releases. |
| `seenIds` | `seen` | Every id this layout has been reconciled against — the forward-compat ledger (§3.9). |
| `schemaVersion` | `schema_version` | `SurfaceLayout.currentSchemaVersion`, now `1`. |
| `updatedAt` | column | Diagnostics. |

```json
{"schema_version": 1,
 "placements": [{"widget_id": "clinical_status", "col_span": 12, "row_span": 5},
                {"widget_id": "vitals", "col_span": 8, "row_span": 6},
                {"widget_id": "specialty_lenses", "col_span": 4, "row_span": 6}],
 "removed": ["visit_metadata"],
 "seen": ["clinical_status", "vitals", "specialty_lenses", "visit_metadata"]}
```

`schema_version` is both a column and a JSON key on purpose: the column lets a future SQL migration
find and rewrite old rows without parsing jsonb, and the key keeps the blob self-describing if it is
ever exported.

### 3.5 `SurfaceGrid` — `LayoutBuilder` → `packRows()` → `Column` of `Row`s

```dart
List<List<SurfacePlacement>> packRows(List<SurfacePlacement> ps, int columns);
```

Order-preserving greedy: clamp each `colSpan` to `1..columns`, accumulate while `used + span <=
columns`, else start a new row. **No bin-packing and no gap-filling** — the order the clinician
arranged is the order they read.

Rendered as a `Column` of rows, each row a `Row` of `Expanded(flex: colSpan)` with 16 px `SizedBox`
gutters and `Spacer(flex: remainder)` for row-final slack.

- Cards on a row keep their own heights; the row is as tall as its tallest card. See the correction
  below — squaring them up is not available here.
- Each card is `ConstrainedBox(minHeight: rowSpan * 48)`, or `SizedBox(height: ...)` plus an internal
  scroll view when `clampToRowSpan`.

> **Correction, found while implementing Stage 1.** The original design squared each multi-card row up
> with `IntrinsicHeight`, so that cards sharing a width also shared a height. **That cannot be done
> here, and §5.9 below was wrong to say the bodies allow it.**
>
> `IntrinsicHeight` measures its children, and a `LayoutBuilder` refuses to be measured —
> *"LayoutBuilder does not support returning intrinsic dimensions. Calculating the intrinsic
> dimensions would require running the layout callback speculatively, which might mutate the live
> render object tree."* `encounter_clinical_status_section.dart:358` contains one.
>
> What makes this worse than an ordinary layout bug is **when** it would have fired. In every default
> arrangement `clinical_status` is pinned full width, so it is alone on its row and no row is ever
> squared up around it — the chart renders. The crash arrives the first time a clinician narrows that
> card so something sits beside it. The failing condition is a user's own arrangement, chosen at
> runtime, on a chart. Nothing in CI would have found it, because nothing in CI rearranges a surface.
>
> So `IntrinsicHeight` is gone. Cards on a row keep their own heights — which is also exactly what the
> tab did before this grid existed, since the old activity/actions row was a plain
> `Row(crossAxisAlignment: start)` with `Expanded(flex: 5)` on each side. The visual cost is that two
> cards on a row may end at different heights. The alternative was a crash whose trigger was a
> clinician resizing a card.
>
> Guarded by `test/surface_grid_read_mode_test.dart` ("a widget that lays itself out renders on a row
> it shares") and by `test/encounter_overview_surface_test.dart`, which now pumps **every** registered
> body on a shared row rather than checking each one could be measured.
- `ValueKey(placementKey)` on every card, so a reorder moves the element subtree rather than
  rebuilding it.
- `packRows` is memoised in the grid's `State`, keyed on `(layout revision, columns)`.

Two alternatives were rejected, both for reasons specific to this codebase:

- **`CustomMultiChildLayout`** would move packing into `performLayout` — exactly the hazard
  `tab_strip.dart:216` documents — and it is worse here than it was there, because §2.2's bodies call
  `Get.find` and read `PatientScope` during build, so any layout pass that builds a child for
  measurement is live.
- **`Wrap`** packs by width and handles variable heights, but its rows are ragged: one tall card
  leaves the next row misaligned beneath it, which reads as a broken grid rather than a grid.

### 3.6 Breakpoints

`lib/app/theme/app_breakpoints.dart` is a **new app-wide token**, introduced here openly:

```dart
phone = 700; tablet = 1000;
columnsFor(w) => w < 700 ? 4 : w < 1000 ? 8 : 12;
```

700 and 1000 are both already among the ~16 hardcoded breakpoint numbers in `lib/`, so this adds no
seventeenth value. 1000 rather than 1100 because the grid measures its **own content width** — inside
the chart's 1400 cap, inside the shell with its sidebar — not the screen.

Migrating the existing magic numbers onto this token is a follow-up. This feature introduces it and is
its only consumer.

### 3.7 Read mode and edit mode

**Read mode is visually identical to the old tab.** No handles, borders, titles or hover states. The
only addition is one right-aligned "Customise this view" icon button, and it appears only once the
layout controller has loaded. A clinician who never edits should not be able to tell this framework
exists.

**Edit mode** adds a `SurfaceEditBar` inside the scrolling content (Add widget · Reset to *role*
default · Undo · Done) and an always-reachable `Done` pill in a `Stack` overlay. Each card gains a
dashed border, a drag-handle strip with a span badge, a remove control, and right/bottom resize
handles. **The body is wrapped in `IgnorePointer` while editing** — without it, tapping a chip inside
a card navigates away mid-rearrange.

Drag: `DragTarget<String>` wrapping `Draggable<String>`, insert-at-target (not swap),
`dragAnchorStrategy: pointerDragAnchorStrategy`, 0.3-opacity `childWhenDragging`, and the same
`AnimatedContainer` drop indicator as the tab strip.

Resize: the handle's own `State` holds a preview span and paints a snap band during the drag; the
controller is called **exactly once, on drag end**. No layout state is mutated while the pointer moves.

Clamping at narrow widths is a **render-time transform, never written back**. A layout arranged at 12
columns on the ward desktop stacks on a phone and returns intact. **Edit mode is disabled below 8
columns**, because editing at 4 would write spans in quarters and silently flatten the desktop
arrangement.

### 3.8 Persistence

`public.user_surface_layouts`, one row per `(created_by, surface_key)`, owner-scoped RLS, no realtime,
no audit trigger (the blob holds widget ids and integers — no patient identifier, no clinical value).
Full DDL and the DATABASE IMPACT matrix are in migration
`supabase/migrations/20260923900000_user_surface_layouts.sql`.

Three service methods through the usual four layers (abstract → mock → Supabase → delegating proxy):
`getSurfaceLayout`, `upsertSurfaceLayout`, `deleteSurfaceLayout`. **Reset to default is a DELETE, not
a write of the default** — a deleted row keeps the user following future changes to the role default,
whereas a written copy would freeze today's default forever.

`SurfaceLayoutStore` mirrors `DraftPersistence`: swappable `static instance`, synchronous `read` over
an in-memory cache, 400 ms debounced `write`. There is no `warmUp()` before `runApp`, because the
fetch needs an authenticated user; instead `prime(surfaceKey)` is called eagerly at sign-in for every
registered surface.

**First load never shows a spinner where the chart used to be.** The controller renders the resolved
role default immediately — a complete, correct Overview — and swaps to the saved layout when `prime`
resolves, in a post-frame callback, skipping the swap entirely when the two are identical.

**On fetch failure** the role default renders under a non-dismissible inline notice in the
`DegradedAccessBanner` idiom, and — the part that matters — **`enterEdit()` becomes a no-op**. An edit
made on top of a failed fetch would upsert over the user's real saved layout and destroy it.

**On user switch** (shared tablets are the norm here) the store flushes *then* clears: flush before
the credentials go, so the outgoing clinician's pending write lands under their own JWT. Note that
`switch_user_controller._onUserChanged` only fires its clear when `user.value == null`, so a direct
A→B badge switch does not pass through it — which is why each controller also watches
`authCtrl.user` itself.

### 3.9 Role defaults and reconciliation

Defaults live in the surface's own registry file next to the descriptors, so a widget's `minColSpan`
and the span each role gets are one reviewable diff. Resolution: saved row (if
`schema_version <= current`) → `roleDefaults[role]` → `universalDefault` → every widget in declaration
order. That last fallback is what makes "a new surface gets this for free" literal.

`roleDefaults` is keyed by `String`, not an enum, because **roles are rows**: `admin, doctor, surgeon,
anesthetist, nurse, pharmacist, labTech, xrayTech` are seeded
(`20260904000000_dynamic_roles_and_permissions.sql:18`) but an admin can create `physio_lead` at
runtime, which has no Dart default and must fall through. Hence `universalDefault` is required, not
optional.

`reconcile()` runs on every load:

1. Drop placements naming an id the registry no longer has.
2. Any registry id not in `placements`, not in `removedIds` and not in `seenIds` → **append** at its
   default spans, add to `seenIds`, report it as new.
3. A `removable: false` widget missing from `placements` → re-insert at index 0, drop from `removedIds`.
4. Force the `pinnedFirst` widget to index 0 at full width.
5. Report new ids so the surface can announce them once.
6. Write back if anything changed.
7. **If `schema_version > current`, ignore the row entirely, use the role default, and write nothing** —
   so an older build on a shared tablet mid-rollout cannot clobber a newer build's layout.

**A new widget auto-appends and is announced once.** Hidden-until-discovered was rejected: a clinician
will never browse a gallery to find a widget the team shipped *for* them, so a safety-relevant
addition would reach nobody. Silent auto-append was also rejected: an unexplained new card reads as a
bug. Announced-once delivers it and explains it, and the `removedIds`/`seenIds` pair keeps it
non-nagging — a deliberate removal stays removed forever, and the announcement fires once per widget
per user.

### 3.10 Safety-critical widgets

Two Overview widgets are **not removable**, and the reason is recorded here rather than left as a bare
Dart bool:

| Widget | Flag | Why |
|---|---|---|
| `clinical_status` | `removable: false`, `pinnedFirst: true` | It carries allergies, active problems and working diagnoses. Removing it takes the allergy list off the landing view of a chart. **Pinning matters as much as non-removability**: an allergy list sitting below three other cards is functionally hidden on a tablet held at arm's length. |
| `pending_actions` | `removable: false` | Outstanding labs, imaging, surgery and consults. A clinician who cannot see what is already ordered re-orders it, or assumes it was done. Reorderable and resizable, but never absent. |

Every other Overview widget is freely removable — including vitals, which is deliberate: vitals have
their own tab, their own chart and their own form, so the Overview copy is a convenience, not the
record.

---

## 4. Migration plan

Staged so each stage compiles, ships and is independently reviewable.

**Stage 0 — this document.**

**Stage 1 — normalise the six blocks behind the registry.** No edit mode, no persistence, no visual
change. Blocks 3 and 5 are extracted from the tab file into real widgets (block 5 becoming **two**
widgets, since fusing them is the layout decision the grid now owns); blocks 1, 2, 4 and 6 are wrapped
as descriptors that call the existing function or widget verbatim, with zero edits inside the four
large section files. `EncounterOverviewTab.build` becomes a single `SurfaceGrid`.
**Verify:** identical rendering at ~1300 / ~900 / ~400 px content width; conditional blocks still
hide; every body still resolves its `Get` and `PatientScope` reads.

> **Stage 1 landed.** The stack point is asserted rather than eyeballed:
> `AppBreakpoints.phone` is **850**, which is exactly where the old tab's
> `LayoutBuilder(maxWidth >= 850)` fused recent activity and pending actions. The grid measures the
> same inner constraint, so no window width renders differently than it did —
> `test/encounter_overview_surface_test.dart` pins all four cases (desktop, just above 850, just below
> it, phone).
>
> Two corrections to the sketch above are recorded inline: `IntrinsicHeight` could not be used (§3.5),
> and spans are **scaled** onto a narrower grid rather than clamped to it (§3.5). Clamping was tried
> first and was visibly wrong: two cards authored at six columns each would both clamp to six of eight,
> fail to share a row, and then sit one per row at three quarters of the width with dead space beside
> them.
>
> One deviation from the plan that is not a correction: the three extracted blocks are top-level
> `build…` **functions**, not `StatelessWidget`s. Three of the six original blocks were already written
> that way, so functions meant matching the majority rather than introducing a fourth style in one
> directory.

**Stage 2 — persistence layer, nothing reads it yet.** Migration, model, three service methods across
four layers, repository, store.
**Verify:** migration applies to a scratch database and its assertions pass; round-trip through the
mock; RLS proven with a second identity.

**Stage 3 — controller, load path, role defaults, degraded notice.** UI still read-only. Overview now
honours a saved layout, but nothing can create one — so the shipped value of this stage is
**role-tailored Overviews with no editor at all.**
**Verify:** nurse and doctor differ; an unknown role gets `universalDefault`; a forced fetch failure
shows the notice and refuses edit mode; a `schema_version: 99` row is ignored and not overwritten.

> **Stage 3 landed**, with three changes to the sketch above.
>
> **`reconcile` is a free function, not a method on `SurfaceLayout`.** It needs registry metadata, and
> `lib/data/models` must not import from `lib/ui`. It lives in
> `widget_surface/models/surface_reconciliation.dart` and is pure, which is what lets every rule in
> §3.9 be asserted without a controller or a database.
>
> **Clearing the cache on a user switch is done by a `SurfaceLayoutPrimer` service watching
> `AuthController.user`, not by the sign-out path.** The reason is the gap §3.8 already noted:
> `submitPin` calls `adoptBadgeSession`, so a shared-device switch goes from clinician A to clinician B
> **without ever passing through null**, and `switch_user_controller._onUserChanged` only clears on
> null. A watcher catches both transitions in one place. The *flush* still has to live in the two paths
> that change credentials, because a watcher fires after the change — too late to write under the
> outgoing clinician's token.
>
> **That flush is guarded by `hasPendingWrites` rather than always awaited.** Awaiting it
> unconditionally cost a turn of the event loop on every sign-out, and broke four existing
> `switch_user_test` cases whose pump budgets are timed against the lock screen and the session swap.
> Those tests were right and were not loosened. The guard is itself a hazard — if it ever
> under-reports, a clinician's last edit is silently lost — so it is pinned from both sides: a pending
> write **is** flushed on sign-out and on badge switch, and an empty one costs nothing.

**Stage 4 — edit mode:** reorder, remove, undo, the locks, debounced save.
**Verify:** the `tab_strip_reorder_test` drag idiom reorders with no exception; a burst of mutations
produces one upsert; the pinned card has no handle and no remove control.

> **Stage 4 landed.** Two changes worth recording.
>
> **The Overview tab now owns its own scrolling.** The always-reachable Done control was specified as a
> `Stack` overlay, and that does not work inside a page-level `SingleChildScrollView`: a `Positioned`
> anchors to the end of the **content**, so Done would have been reachable only by scrolling to the
> bottom of the surface — the opposite of the point. The chart no longer wraps this tab in a scroll
> view; the tab does it itself, which the timeline tab already did for a related reason. The 16px
> padding and 1400 cap are unchanged.
>
> **Reset asks first, unlike remove.** §3.7 said no confirmation on removal, and that stands — it is
> reversible and a dialog would be friction. Reset is not reversible and discards everything the
> clinician arranged, so it confirms, naming the role default it will fall back to.
>
> Discoverability goes through the command palette's existing contextual-provider mechanism
> (`CommandRegistryService.registerProvider`), registered by the tab while it is mounted, rather than
> relying on a clinician noticing a small icon button.
>
> One bug found by the tests rather than by inspection: the edit frame wrapped the card body in
> `Flexible`, inside a `Column` whose height is unbounded because a surface grows down the page. That
> throws on every card. It is now a plain child.
>
> **A second bug the tests did not find, and a user did.** Entering edit mode changed nothing on screen;
> the frames appeared only after switching tabs and back, and Done was just as unresponsive. The grid
> read `controller.editMode` inside `_buildCard`, while the only `Obx` in the tree was the host
> surface's, which tracked `layout.value` alone — so flipping the flag subscribed nothing and rebuilt
> nothing. A reorder happened to work because it also changed `layout`, which is why every existing
> test passed.
>
> There are two ways to get this wrong and the fix has to avoid both. Reading an observable further
> down the tree than the `Obx` subscribes nothing. **And reading one inside `LayoutBuilder.builder`
> subscribes nothing either, even directly under an `Obx`** — that callback runs during layout, after
> the `Obx` builder has returned and stopped listening. So `SurfaceGrid` now reads `editMode` and the
> highlight key in its own `Obx`, above its `LayoutBuilder`, and threads them down as plain values.
>
> The lesson for the next surface: whatever reads an observable must be inside an `Obx` that runs
> synchronously with the read, and a host surface must **not** try to subscribe on the grid's behalf.
> Guarded by the `edit mode reaches the cards` group in `test/surface_grid_reorder_test.dart`, whose
> four cases toggle edit mode and nothing else — all four fail against the old grid.

**Stage 5 — resize:** column and row handles, preview-then-commit, clamps.

> **Stage 5 landed.** The pinned widget gets a **height** handle but no width handle: it owns its whole
> row, and a narrowed allergy band is one with something else beside it — but how much of it is visible
> at a glance is a fair thing to want more of.
>
> Releasing a handle without having moved it is not an edit, so brushing one neither saves a layout nor
> counts as the clinician having arranged something.
>
> Worth knowing for anyone writing gesture tests here: a drag recognizer never reports the movement it
> swallows before accepting, so a test that moves "two columns" actually asks for slightly less and
> lands on whichever side of the rounding the step size falls. The first version of these tests passed
> for the width handle and failed for the height one purely on that. `dragHandle` in
> `test/surface_grid_resize_test.dart` consumes the slop with a separate first hop, which is what makes
> the span assertions exact rather than lucky.

**Stage 6 — gallery** and the one-time new-widget announcement.

> **Stage 6 landed.** The gallery lists **everything** registered and permitted, including what is
> already on the surface, marked "Already on this view" — rather than hiding those. A clinician who
> thinks they have lost a card goes looking for it there, and a list it is absent from tells them the
> wrong thing.
>
> Adding closes the dialog, rings the new card for about a second and a half, and scrolls it into view.
> The ring is on a timer rather than left on: a permanent highlight stops meaning anything, and a card
> appended to the bottom of a surface several screens tall is one nobody finds.
>
> `suitsRoles` orders the list and earns a "Recommended for you" chip. It is **not** a gate, and the
> tests assert that another role still sees the same widget — permissions gate, role hints do not.

**Stage 7 — a second surface.** Register the dashboard home's cards as `dashboard_home`. **This is the
acceptance test for the core: if it needs any change under `widget_surface/`, the core was wrong.**

> **Stage 7 landed, and the acceptance test did not pass cleanly.** The second surface needed one
> change under `widget_surface/`, and it is worth being precise about what kind.
>
> No new field, no new API, and no special case for the dashboard. What it found was that
> **`clampToRowSpan` did not do what it said.** It was implemented as `SizedBox(height:) +
> SingleChildScrollView`, and a scroll view hands its child unbounded height again — so a body that
> asked to be given a height still did not get one. Nothing on the encounter chart sets that flag, so
> nothing had ever exercised it.
>
> Every dashboard tile needs it, because every one was written for `GridView.count`'s fixed aspect
> ratio and uses `Expanded` or `MainAxisAlignment.spaceBetween`, both of which throw without a bounded
> height. It is now a bare `SizedBox`, and a body whose content can exceed its height wraps itself —
> the grid has no way to know whether scrolling a given card is sensible.
>
> So: the abstraction's *shape* held — one registry file, one line in `SurfaceRegistries`, and a
> payload of one controller where the chart's is nine fields including two callbacks. One of its
> implementations was wrong, and a second surface is exactly what was needed to find that. That is the
> stage working, not the stage failing.
>
> Three cards also overflowed once they could be narrowed on purpose — the same class of defect the
> Stage 1 extraction found in the activity and pending-actions headings, and fixed the same way. In the
> movements card the **counts** stay fixed and the labels ellipsize: a tile that cut its numbers rather
> than its captions would be worse than useless.
>
> Nothing on this surface is pinned or non-removable, and every widget is permission-gated — the
> mirror image of the chart, where nothing is gated and two widgets are mandatory. Both sets of
> invariants are now asserted by the same loop over `SurfaceRegistryMeta` in
> `test/dashboard_home_surface_test.dart`, which is the closest a test can come to saying "this holds
> for a surface the core has never heard of".

Follow-ups deliberately off this path: delete the two dead files in the encounter widgets directory
(`encounter_compact_metrics_section.dart`, 1107 lines, and `overview/encounter_arrival_info_card.dart`,
187 lines — neither imported anywhere in `lib/`); migrate the hardcoded breakpoints onto
`AppBreakpoints`; retire the fixed `width: 280` lens cards and the fixed `height: 215` vitals grid in
favour of span-aware layout.

---

## 5. Risks and required mitigations

### 5.1 A clinician hides a safety-critical widget — highest severity
See §3.10. Required, not optional: `removable: false` on both widgets named there, `pinnedFirst` on
the clinical status band, reconciliation re-inserting a missing non-removable widget on **every** load
so that no hand-edited row, older build or future bug can produce a chart without them, and the reason
for each recorded in §3.10 where it can be argued with.

### 5.2 Every widget stays mounted
All six blocks already build on every tick of the chart's big `Obx`
(`encounter_detail_view.dart:413`), so the grid does not change that — but it adds packing and
`IntrinsicHeight`. Mitigations: `packRows` pure and memoised on `(revision, columns)`;
`IntrinsicHeight` only on multi-child rows; the grid's `Obx` reads only the layout and the edit flag,
never the chart's three `StreamBuilder` payloads, so a MAR tick does not re-pack; `ValueKey` so a
reorder moves subtrees instead of rebuilding them.

### 5.3 Mutating layout state mid-frame
`.agents/AGENTS.md` forbids state mutation inside an `Obx` builder, and §2.4 records what happens when
layout mutates during layout. Three hazards, three mitigations: reconciliation runs in `onInit` or a
post-frame callback, never in a builder; drops fire from the gesture arena **after** layout, which is
the whole reason `Draggable`/`DragTarget` is mandated; resize previews in the handle's own `State` and
calls the controller once, on release. Asserted by `takeException()` tests rather than assumed.

### 5.4 The drag-feedback trap — a wrong-patient hazard
`Draggable.feedback` is built in the `Overlay`, a **different subtree** with no `PatientScope`
ancestor. Rendering a block body there would make `PatientScope.of(context)` fail, or — worse —
resolve to a different session, which is the wrong-patient failure
`docs/patient-tabs-design.md` §5.1 calls highest severity. **Feedback is a small icon + title + span
chip and never the body.** The same rule binds the gallery, which must not preview bodies. This is the
most likely defect in the feature and carries a comment at the `feedback:` line.

### 5.5 The chart's existing chrome
The grid lives inside `SingleChildScrollView(padding: 16) > Center > ConstrainedBox(maxWidth: 1400)`
and owns no scrolling, padding or width cap of its own — the 1400 cap is simply its `LayoutBuilder`
input. The edit bar renders inside the scrolling content, never in the chart's `TabBar` row. `editMode`
lives on the controller rather than in view `State`, so a stream-driven rebuild cannot silently exit
edit mode mid-rearrange.

### 5.6 One clinician's layout leaking to the next on a shared tablet
Would show A's arrangement to B, and could hide a widget B relies on. Mitigated by flush-then-clear at
both sign-out paths plus each controller watching `authCtrl.user` directly, because the existing clear
point only fires on sign-out to null (§3.8).

### 5.7 Permission gating versus startup order
`AuthController.can` denies while `permissionsReady` is false, which would blank the Overview during
startup. So until permissions land, only ungated placements render, and the grid reflows once they do.
Because `clinical_status` is ungated and pinned first, the chart is never blank. Filtering is
render-time only and never written back, so a card returns when a permission does.

### 5.8 Span math versus hardcoded content widths
`encounter_specialty_lenses_section.dart` lays out fixed `width: 280` cards in a `Wrap`; at three
columns of a 1000 px content width that is ~250 px and the cards wrap one per row, looking broken.
`encounter_vitals_section.dart` has a fixed 3×2 `Row`/`Expanded` grid and a `SizedBox(height: 215)`.
So `minColSpan` is set from **measured** minimums — `specialty_lenses: 4`, `vitals: 6`,
`clinical_status: 6` (it has its own three-column layout) — rather than guessed, and Stage 5 clamps to
them. Retiring those fixed numbers is a named follow-up.

> **Confirmed while implementing Stage 1, and worse than described above.** The vitals section does not
> merely look cramped when narrow — it **overflows**. Rendering it below about 420 pixels throws three
> `RenderFlex overflowed on the right` assertions: both `Tab` label rows (`:94`, `:105`) and a
> `spaceBetween` header row (`:199`).
>
> This predates the grid. The old `Column` handed the section the full content width, which on a
> phone-width chart is the same width the grid hands it — so a chart opened at that size has always
> overflowed here. It was simply never rendered at that size by a test. Two widget tests in
> `test/encounter_overview_surface_test.dart` therefore leave the vitals placement out at phone width,
> each saying why, so that a pre-existing defect elsewhere does not masquerade as a grid failure.
>
> The same pass found and **fixed** the equivalent problem in the two cards Stage 1 extracted: the
> heading rows in `encounter_recent_activity_card.dart` and `encounter_pending_actions_card.dart` both
> overflowed once their card was narrow (also true of the old tab, between roughly 850 and 900 pixels).
> Both now use `Flexible` with an ellipsis. The pending-actions **count** is deliberately left outside
> the `Flexible`: how many things are outstanding must never be the part that gets dropped.
>
> Fixing the vitals section itself is tracked separately; it needs its fixed `height: 215` and its
> fixed three-across metric grid replaced, which is more than a no-behaviour-change stage should carry.

### 5.9 A body that cannot be measured — resolved by not measuring
~~`IntrinsicHeight` throws on a child whose intrinsic height is not computable. Today's six bodies all
satisfy it.~~ **Both halves of that were wrong**, and the correction under §3.5 has the detail:
`clinical_status` contains a `LayoutBuilder`, which cannot be measured, and the grid no longer measures
anything.

What remains of the risk is the shape of it. Which widgets share a row is the clinician's choice at
runtime, so **every body has to survive every arrangement**, and a body that works alone but not beside
a neighbour is a defect that only a user can trigger. `test/encounter_overview_surface_test.dart`
therefore pumps every registered body on a shared row, and a new widget that breaks on one fails in CI
rather than on a ward.

---

## 6. Open questions

1. **An admin-facing "publish this arrangement as the role default" editor.** Not now — role defaults
   stay in Dart, reviewable in git. The forward path needs `created_by` nullable plus a `role_id`
   column and a `has_permission('configure_facility')` policy, which is exactly why the
   `created_by not null` choice is recorded as a deliberate deviation in the migration rather than
   left to be rediscovered.
2. **Per-form-factor layouts** — `(user, surface, form factor)` rather than `(user, surface)`.
   Decided against: one layout, clamped per breakpoint, editing disabled on phones. Revisit only if
   clinicians ask for a distinct tablet arrangement.
3. **Explicit `(x, y)` positions** instead of order-plus-greedy-packing. Order is simpler, survives a
   breakpoint change gracefully and keeps the JSON stable; positions would need `schema_version: 2`
   and a reflow policy for narrow widths.
