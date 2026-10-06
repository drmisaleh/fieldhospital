# Multi-Patient Tabs — Design Document

**Status:** Proposed
**Date:** 2026-09-04
**Scope:** Allow clinicians to keep several patient records open simultaneously and switch between them without losing loaded data, scroll position, or in-progress form entry.

---

## 1. Motivation

In a field hospital a clinician is routinely interrupted mid-task: part-way through a progress note on one patient, they are called to review another. Today the app can display exactly one patient at a time, and navigating away discards everything about the previous one. The clinician must re-navigate, wait for a refetch, and retype anything unsaved.

A tab system makes the open-patient set explicit and persistent, the way EHRs such as Epic and Cerner do.

---

## 2. Current architecture

### 2.1 State

`PatientController` is registered as a permanent singleton at app boot:

```dart
// lib/app/bindings/initial_binding.dart:32
Get.put<PatientController>(PatientController(Get.find<PatientRepository>()), permanent: true);
```

It mixes two very different kinds of state in one object (`lib/ui/features/patient/controllers/patient_controller.dart:21-50`):

**Shared corpus** — genuinely global, correctly a singleton:
`patients`, `filteredPatients`, `searchQuery`, `scrollOffset`, `allEncounters`, `allAnthropometrics`, `allLabRequests`, `allRadiologyRequests`, `allVitals`, `wards`, `outpatientClinics`, `isLoading`

**Per-patient view state** — single-slot, and the reason tabs do not work today:
`selectedPatient`, `selectedPatientEncounters`, `selectedPatientAnthropometrics`, `selectedEncounterAnthropometrics`, `selectedPatientLabRequests`, `selectedPatientRadiologyRequests`, `selectedEncounterClinicalEntries`, `selectedPatientVitals`, `selectedEncounterVitals`, `selectedEncounterFluidRecords`

### 2.2 Why this blocks tabs

Setting `selectedPatient` does not merely change a pointer — it tears down and rebinds live Supabase subscriptions (`patient_controller.dart:107-134`):

```dart
ever(selectedPatient, (Patient? patient) {
  if (patient != null) {
    if (_boundPatientId == patient.id) return;
    _boundPatientId = patient.id;
    selectedPatientEncounters.bindStream(_patientRepo.getEncounters(patient.id));
    // ... four more bindStream calls
  }
});
```

The single-slot `_boundPatientId` / `_boundClinicalEntriesEncounterId` / `_boundVitalsEncounterId` / `_boundAnthropometricsEncounterId` guards (`patient_controller.dart:52-57`, and `bindEncounterVitals` et al. at `:1047-1069`) each remember exactly one id. With two patients open, the guard either short-circuits a bind that a second tab needs, or the second tab's bind silently replaces the first tab's stream.

Consequence: drawing a tab strip on top of the current state layer produces N tabs that all display whichever patient was touched last. **The tab bar is the easy part; state scoping is the work.**

Scale of the coupling: **86 references to `selectedPatient` across 25 files**, plus roughly 200 more to the other `selected*` fields.

### 2.3 Views

Patient screens are `StatelessWidget`s that resolve the controller globally and trigger selection as a build side effect (`lib/ui/features/patient/views/patient_detail_view.dart:113-124`):

```dart
final patientCtrl = Get.find<PatientController>();
final String? targetId = patientId
    ?? (Get.arguments is Map ? Get.arguments['patientId'] as String? : null)
    ?? patientCtrl.selectedPatient.value?.id;

if (targetId != null) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    patientCtrl.selectPatientById(targetId);
  });
}
```

The fallback to `selectedPatient.value?.id` is itself a latent wrong-patient hazard once more than one patient is open.

### 2.4 Routing and chrome

- `go_router` is the live router; `lib/app/routes/app_pages.dart` (GetX `GetPage` list) is dead configuration and should be deleted.
- **51 `GoRoute` entries in a single flat list** in `lib/app/routes/app_router.dart` — no `ShellRoute`.
- The sidebar is built inside `DashboardView` (`lib/ui/features/dashboard/views/dashboard_view.dart:138`), so it is destroyed and rebuilt on every navigation. There is no persistent shell for a tab strip to live in.
- Navigation call sites: 56 `context.go` + 29 `context.push` across 21 files.
- Web build uses `usePathUrlStrategy()` (`lib/main.dart:14`), so URLs are real paths and deep links must keep working.

---

## 3. Target architecture

```
WorkspaceShell  (persistent: sidebar + tab strip)
      |
      +-- IndexedStack over open tabs        <- inactive tabs stay mounted
             |
             +-- Tab (patientId: p1) --> PatientScope --> PatientSessionController#p1
             +-- Tab (patientId: p2) --> PatientScope --> PatientSessionController#p2
             +-- Tab (no patient)    --> portal / dashboard content
```

Global `PatientController` keeps the shared corpus. Each tab owns an independent `PatientSessionController` holding that patient's `selected*` state and its own stream subscriptions.

### 3.1 New files

```
lib/ui/features/workspace/
  models/workspace_tab.dart
  controllers/tabs_controller.dart
  views/workspace_shell.dart
  widgets/tab_strip.dart
  widgets/patient_scope.dart
  routing/tab_content_factory.dart
lib/ui/features/patient/controllers/patient_session_controller.dart
```

### 3.2 `WorkspaceTab`

Immutable value type, `copyWith`-based updates.

| Field | Purpose |
|---|---|
| `id` | Stable UUID. Key for `IndexedStack` children and for `Get` tags. |
| `patientId` | `null` for non-patient tabs (dashboard, portals). |
| `location` | The go_router location this tab currently shows. |
| `history` | Per-tab back stack (`List<String>` of locations). |
| `title` / `subtitle` | Tab label, e.g. patient name and `"ER · 42y M"`. |
| `colorSeed` | Derived from `patientId`; drives per-patient color coding (§5.1). |
| `pinned` | Exempt from LRU eviction. |
| `dirty` | Unsaved form present; blocks silent close. |
| `lastActiveAt` | LRU eviction ordering. |

### 3.3 `TabsController`

Permanent GetX controller. Responsibilities:

- `openPatient(Patient p, {String? location})` — **reuses an existing tab with the same `patientId`** rather than opening a duplicate; otherwise appends and activates.
- `openLocation(String location)` — for non-patient destinations.
- `activate(String tabId)` — sets active, stamps `lastActiveAt`, and calls `router.go(tab.location)` so the URL follows the tab.
- `syncActiveLocation(String location)` — called by the shell when go_router's location changes, so deep links and in-tab navigation are recorded on the owning tab.
- `close(String tabId)` — dirty confirm, then `Get.delete<PatientSessionController>(tag: patientId, force: true)`, then remove.
- `reorder(int from, int to)` — drag-to-reorder.
- Eviction: cap at **`maxTabs = 8`**; on overflow close the least-recently-active tab that is neither pinned nor dirty. If none qualifies, refuse and surface a message rather than evicting a dirty tab.
- `activeSession` — the active tab's `PatientSessionController`, used by the compatibility shims in §4 Stage 4.

### 3.4 `PatientSessionController`

One instance per open patient, registered `Get.put(PatientSessionController(patientId), tag: patientId)`.

Owns every field currently listed under "per-patient view state" in §2.1, plus the current encounter id. The `ever(selectedPatient, ...)` block at `patient_controller.dart:107` and the three `bindEncounter*` methods at `:1047-1069` move here verbatim, with two changes:

1. Stream binding happens in `onInit()` against the controller's own `patientId` — no `ever` watcher, because the patient never changes for the lifetime of the instance.
2. The `_bound*Id` guards become per-instance fields, which is what makes them correct: each guard now protects exactly one patient's binds.

`onClose()` cancels every subscription. Closing a tab therefore releases its Supabase streams deterministically.

### 3.4a `PatientSessionRegistry`

Added during implementation; not in the original sketch. `TabsController`
decides which chart is focused, and `PatientController`'s legacy shims need to
know which session to read — pointing those two at each other would be a
dependency cycle. Both talk to a registry instead.

It owns the session per patient id, creates them on demand, disposes them on
tab close, and hands out a permanently empty **detached** session when no chart
is focused. The empty fallback is a safety property, not a convenience: a
screen reading `selected*` with nothing focused must see nothing, never the
last patient looked at.

### 3.5 `PatientScope`

`InheritedWidget` placed by the shell around each tab's content:

```dart
class PatientScope extends InheritedWidget {
  final String patientId;

  static PatientSessionController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PatientScope>();
    assert(scope != null, 'PatientScope.of() called outside a patient tab');
    return Get.find<PatientSessionController>(tag: scope!.patientId);
  }
}
```

This is the migration target for the ~286 `selected*` call sites. It also removes the wrong-patient fallback described in §2.3: a view can no longer silently inherit "whatever patient was last selected", because the patient is determined by its position in the widget tree.

### 3.6 Routing

Wrap all authenticated routes in a single `ShellRoute`; `Routes.LOGIN` stays outside it.

```dart
ShellRoute(
  builder: (context, state, child) =>
      WorkspaceShell(location: state.uri.toString(), child: child),
  routes: [ /* all 51 existing GoRoutes, unchanged */ ],
),
```

The existing `redirect` (auth + `_sectionPermissions`) and `refreshListenable` are untouched.

### 3.7 Keep-alive strategy

A plain `ShellRoute` renders only the active route's `child`, so inactive tabs would unmount and lose scroll and form state. Instead the shell renders an `IndexedStack` keyed by tab id.

Each tab's content is produced by `TabContentFactory.build(location)` — a pure `String location -> Widget` function extracted from the existing 51 `pageBuilder` bodies. go_router and the `IndexedStack` then share one source of truth for what a location renders.

In-tab navigation pushes onto that tab's `history` and rebuilds only that tab's slot. Other tabs stay mounted.

**Nested `Navigator`s were considered and rejected.** They would give each tab a real back stack for free, but reconciling 51 routes and the browser URL across per-tab navigators is substantially more complex and more fragile than a per-tab `history` list. Revisit only if per-tab modal routes or transitions are needed later.

---

## 4. Migration plan

Staged so that each stage compiles, ships, and is independently reviewable.

### Stage 1 — Shell extraction (no behavior change)
Move the sidebar out of `DashboardView` into `WorkspaceShell`; introduce the `ShellRoute`; delete the dead `app_pages.dart`. **Verify:** every existing route still renders, sidebar no longer rebuilds on navigation.

### Stage 2 — Tab model and strip (visible, not yet isolated)
Add `WorkspaceTab`, `TabsController`, `TabStrip`; wire `openPatient` at the patient-list and portal entry points. Tabs render, switch, close, reorder, and drive the URL. Content still comes from the `ShellRoute` child, so switching re-navigates and state is still shared. **Verify:** URL and tab selection stay consistent through deep links and browser back.

### Stage 3 — `PatientSessionController` and `PatientScope`
Extract the per-patient fields and stream binds into a session per open chart,
add the registry, and convert the old fields into shims that read the focused
session. **Verify:** two patients open, both showing live correct data; closing
a tab cancels its subscriptions.

> **Correction, found while implementing Stage 3.** The `TabContentFactory` and
> `IndexedStack` keep-alive originally planned for this stage have moved
> *after* Stage 4, and must not land before it.
>
> Keep-alive means every open chart's widgets stay mounted. A background chart
> that still reads a shim resolves it to **whichever chart is focused** — so
> patient A's screen would render patient B's data, and switching to A could
> show that stale, wrong subtree before anything rebuilt it. That is precisely
> the wrong-patient failure in §5.1, introduced by the mechanism meant to make
> tabs useful.
>
> The shims are only safe while exactly one chart is mounted at a time. So the
> call sites must move to `PatientScope.of(context)` — which resolves to the
> chart a widget actually sits in — *before* keep-alive is switched on.

### Stage 4 — Call-site migration (incremental, low risk)
Do **not** rewrite 25 files up front. Leave forwarding getters on the global controller so everything keeps compiling:

```dart
@Deprecated('Use PatientScope.of(context) — see docs/patient-tabs-design.md')
Rxn<Patient> get selectedPatient =>
    Get.find<TabsController>().activeSession.selectedPatient;
```

Because the shim resolves through the *active* tab, behavior is correct from the moment Stage 3 lands. Migrate file by file behind the deprecation warning, largest consumers first:

1. `patient_detail_view.dart`
2. `encounter_detail_view.dart`
3. `patient_timeline_view.dart`
4. `vitals_form_view.dart`, `anthropometrics_form_view.dart`, `encounter_form_view.dart`
5. `widgets/charts/*`
6. Remainder

Stage 4 is complete when no screen reads the shims.

**Status: done.** All 92 call sites across 24 files now resolve their chart
explicitly. Three accessors cover the cases that came up:

| accessor | when |
|---|---|
| `PatientScope.of(context)` | the normal case — the patient is known from the route |
| `PatientScope.sessionOrFocused(context)` | screens that can render before their patient is resolved, i.e. encounter routes |
| `PatientScope.sessionFor(patientId)` | dialogs — `showDialog` defaults to the root navigator, which sits *above* the shell, so a dialog has no `PatientScope` ancestor |

The shims themselves stay, but only `PatientController`'s own mutation methods
use them now (32 uses). Those legitimately operate on the focused chart: they
run in response to the clinician acting on the chart they are looking at.

**Precondition to check before 4b:** those mutation methods write to whichever
chart is focused. That is safe while every write originates from a user action
in the focused chart. If keep-alive ever lets a background chart trigger a
write, the write needs to be keyed by patient id instead. Worth an explicit
audit when 4b lands.

**Twelve unsafe writes were removed during this stage.** Eleven were the
pre-tabs `selectedPatient.value = patient; context.go(...)` idiom in the
portals, ER cards and dossier, plus one in the patient directory. Each wrote
into *whichever chart was focused*, so opening a patient from a list while
reading another patient's chart overwrote that chart's patient. Navigation
alone opens the chart, so the writes were simply deleted.

### Stage 4b — draft preservation (replaces the planned keep-alive)

**The `IndexedStack` keep-alive was investigated and rejected.** Keeping every
chart mounted is unsafe here for a reason the original sketch missed: these
views ask the *router* where they are, 39 times across 19 files, and they use
the answer to build navigation targets —

```dart
final currentPath = GoRouterState.of(context).uri.path;
final targetPath = currentPath.endsWith('/') ? '${currentPath}vital' : ...;
```

A widget mounted outside the active route reads the **active** route's state.
So a background chart's "record vitals" button would target whichever patient
is currently on screen. That is not a rendering glitch — it is a clinical
action dispatched against the wrong patient, strictly worse than the failure
this design exists to prevent. Making it safe would mean a per-tab location
scope and migrating all 39 sites through the code that decides which patient
an action targets.

Instead, go_router keeps rendering exactly one chart at a time — which is what
keeps `GoRouterState` honest by construction — and the thing worth preserving
is preserved directly.

### 3.8 `FormDraftStore`

Each session owns a store of in-progress form input, keyed by form instance
(`vitals:$encounterId`, never `vitals`, so two encounters in one chart do not
share a draft). A form binds its controllers once, from `didChangeDependencies`:

```dart
final draft = PatientScope.sessionOrFocused(context).drafts.form('vitals:${encounter.id}');
draft.bindText('hr', hrCtrl);
```

Binding happens *after* the record is loaded into the form, so a saved record
always wins over a stale draft. The form discards its draft on a successful
save. Drafts die with the chart when its tab closes.

This also finally activates the unsaved-work affordances that had been dormant:
a chart holding a draft shows the marker in its tab, is never evicted by the
LRU, survives "close all", and prompts before closing.

**What this does not preserve:** scroll position, and non-text form state
(dropdown selections, dates) except where a form explicitly stores it with
`setValue`. Three forms are wired — vitals, anthropometrics, encounter. Any
other form keeps its previous behaviour of losing input on a tab switch.

### Stage 5 — Persistence and polish
Serialize the tab list to `localStorage` and restore on load; `beforeunload` guard on web when any tab is dirty; keyboard shortcuts (`Ctrl/Cmd+W` close, `Ctrl/Cmd+1..8` select).

---

## 5. Risks and required mitigations

### 5.1 Wrong-patient error — highest severity
Multiple open charts is the textbook setup for documenting on the wrong patient, and a field hospital's tempo makes it more likely, not less.

Required, not optional:
- **Per-patient color coding** derived from `patientId`, applied to both the tab and a band on the content header.
- **A persistent identity banner inside the content area** — name, national ID, age, sex — not only in the tab strip. The clinician must be able to confirm identity without looking away from where they are typing.
- **Strong active-tab affordance.** The active tab must be unmistakable at a glance.
- **Confirm destructive or clinically significant writes** (discharge, close encounter, medication order) with the patient name in the dialog text.

### 5.2 Subscription load
N open tabs means N sets of live Supabase subscriptions. This is inherent to the feature, which is why `maxTabs = 8` and LRU eviction are part of the design rather than a later optimization. Worth measuring on the target hardware before raising the cap.

### 5.3 Memory
`IndexedStack` keeps every tab's widget subtree mounted, including charts. The tab cap bounds this too. If it proves heavy, the fallback is to keep only the N most recent tabs mounted and rebuild older ones from their retained `PatientSessionController` — data is preserved even when the widget subtree is not.

### 5.4 URL and history semantics
One URL, many open tabs. The active tab owns the URL. Browser back navigates within the active tab's `history`, and only pops to a previous tab when the active tab's history is exhausted. This needs explicit test coverage; it is the most likely source of subtle bugs.

**The in-app back arrow** (2026-10-06) is a tab's idea too. Portals open a
chart with `go`, replacing the screen, and a tab switch replaces the whole
stack, so a plain pop almost never had anywhere to go: each screen guessed
instead (an ER encounter went to the ER portal whichever portal it came
from, an OPD visit to the patient profile). Every back arrow now calls
`context.goBack(fallback:)` (`workspace/widgets/workspace_back.dart`), which
tries, in order:

1. a screen pushed on top within the tab (a form);
2. the tab's own `history` (`TabsController.goBackWithin`);
3. the tab it was opened from (`WorkspaceTab.openerId`), focused where it was
   left, filters and all; or the section it was opened from
   (`openedFrom`, e.g. the results inbox), which has no tab to focus;
4. the screen's own fallback, for a tab opened from nothing (a link, a
   restart). A closed opener is not reopened.

The tab going back stays open, as a browser tab does. A tab that is reached
again by a link from another tab - a chart already open, clicked from a
different portal - starts a new trail: its history is dropped and its opener
becomes where the clinician just came from. Moving between tabs through the
strip is not arriving, and changes neither. Openers are kept in memory only;
a tab put back after a restart has none.

### 5.4a Writes that assume a single selected patient
Any code that *writes* `selectedPatient` unconditionally becomes a corruption
bug the moment those writes land in a focused session. `registerPatient` did
exactly this — registering a patient while reading another chart overwrote that
chart's patient — and the write was removed. Guarded writes (`updatePatient`
only writes when the ids already match) are safe. Worth re-checking each
remaining write during the Stage 4 migration.

### 5.5 Dirty-state detection
`dirty` is only as good as the forms that report it. The large forms (`encounter_form_view.dart`, `vitals_form_view.dart`, `anthropometrics_form_view.dart`) must each call into the tab controller when they become dirty and when they save. Missing one produces silent data loss on close — the exact failure the feature exists to prevent.

---

### 3.9 Record tabs

Surgical dossiers, lab requests and radiology requests open as tabs of their
own. They are not really "non-patient": every `ClinicalAction` carries a
`patientId`, so a record tab resolves its owner, gets a real session, and is
titled with the patient plus the record ("Ahmed K." / "Laparotomy").

`TabKind` distinguishes them. `patient` and `encounter` are two views of one
chart and collapse into a single tab; the record kinds match only on their own
id, so a dossier never folds into its patient's chart tab. Several tabs may
therefore share a patient — which is safe, because sessions are keyed by
patient, not by tab: they share one session, one set of streams, and closing
one does not release it while another still reads it.

In the strip a record tab carries a kind glyph instead of the plain colour dot,
and the full label is on hover. Without that, two dossiers for one patient read
identically, since both are titled with the patient's name.

Portals open as tabs too (`TabKind.portal`, 2026-10-06), reversing the first
decision that only records under them would. A clinician working from the lab
worklist and the ward board wants to step between them as they step between
charts. The two worries that kept them out are answered by keeping portals a
group of their own:

- **One tab per portal.** Coming back to the Laboratory portal focuses its tab,
  wherever it was left; the tab key is the portal root
  (`WorkspacePortal.keyFor`), and a service line's entry
  (`/opd-portal?line=…`) is a tab of its own because the portal reads its line
  filter once. Filters the portal writes into the URL are the tab's location,
  never back steps.
- **A cap of their own.** `maxPortalTabs` (5), with least-recently-used
  eviction among portals only. Moving between departments never pushes a chart
  out of the strip, and charts never push out a portal.
- **Grouped ahead of the charts**, set apart by a gap, with the portal's
  sidebar icon and a neutral mark. The per-patient hues are a safety signal and
  a portal wearing one would read as a patient. A drag never mixes the groups,
  and "close all" leaves the portals.
- **Not the sidebar's job to collapse.** Opening a chart puts the sidebar away;
  opening a portal does not, since the clinician is still moving between
  departments.
- **A badge switch closes the portals the new user may not open**
  (`TabsController.dropForbiddenPortals`); a sign-out empties the strip as
  before.

`WorkspacePortal` is the one table of portals, read by the sidebar and the
strip alike. The dashboard, patient directory, results inbox, roster, settings
and user management stay untabbed sections.

Switching to a portal tab re-navigates to its location, so the portal's screen
is rebuilt each time it comes to the front. What it shows comes back from two
places:

- **The URL** carries the filters: date, clinic, grouping, triage, the
  Pathways list and phase, the Physio and MHPSS list, the pharmacy queue
  filter, the blood bank shelf and donor panel, the OT board. A link, a
  refresh and a restart land on the same view.
- **`PortalTabMemory`**, kept per portal tab by `TabsController`, carries the
  rest: the search box, the scroll position (`RemembersPortalView`
  .`rememberedScroll`) and groups folded away. The search stays out of the
  URL on purpose: it is usually a patient's name, and the URL ends up in the
  browser history of a shared workstation. The memory is never written to the
  device and goes when its tab closes or is evicted, and at sign-out.

A remembered scroll position waits for rows that arrive over a stream after
the screen opens, rather than being clamped to the top and recorded there.

## 6. Open questions

1. ~~Should non-patient screens be tabbable?~~ **Decided.** Records (dossier,
   lab, radiology) and portals open as tabs; the remaining sections stay as
   navigation. See §3.9.
2. **Tab persistence across sessions**, or only across page refresh? Restoring yesterday's tabs may be undesirable in a shared-workstation setting.
3. ~~**Shared workstations and handover.** If several clinicians use one terminal, open tabs should almost certainly be cleared on logout.~~ **Decided.** A sign-out empties the strip and releases every chart session (`TabsController.clearForSignOut`, fired when the signed-in user becomes null); the on-disk memory goes with the form drafts. A badge switch (`docs/shared-device-auth-design.md`) never passes through "nobody signed in", so it keeps the tabs open, which is its purpose.
4. **Should `dirty` block logout**, not just tab close?
