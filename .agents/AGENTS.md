# Project Guidelines & Rules

## 1. GetX & Reactive State Guidelines
- **Never call state-mutating or stream-binding methods (`bindStream`, `bindEncounter...`, `.value = ...`) inside `Obx` builder closures.**
  - `Obx` closures MUST strictly be pure read-only UI render functions.
  - Execute stream bindings during `initState()`, route parameter updates, or outside the `Obx` closure.
- **Enforce ID Tracking Guards on all `bindStream` controller methods.**
  - Always guard `bindStream` calls with a check (e.g., `if (_boundId == targetId) return;`) so repeated calls for the same entity are safe no-ops.

## 2. Flutter StreamBuilder & Stream Lifecycle Guidelines
- **Never instantiate streams inline inside `StreamBuilder(stream: ...)` during `build()`.**
  - Instantiating streams inside `build()` causes Flutter to cancel and recreate stream listeners on every single UI repaint/rebuild frame.
  - Always memoize streams as fields in `State` (initialized in `initState()` / `didUpdateWidget()`) or inside a `GetxController`.

## 3. Stream Combining & Event Batching
- **Batch multi-collection stream updates (`scheduleMicrotask`).**
  - When merging or combining multiple Firestore collection snapshot streams (such as clinical action categories), batch near-simultaneous snapshot updates to prevent rapid sequential repaints.

## 4. Supabase Database Migration Policy
- **Treat Supabase PostgreSQL database schema as a first-class citizen.**
- Whenever modifying, adding, removing, renaming, or restructuring any application model, repository, data structure, or feature affecting persisted data, evaluate whether a database schema migration is required.
- **Rules:**
  1. **Never silently change database schema**: Every schema change must be a version-controlled migration in `supabase/migrations/`.
  2. **Keep models and schema synchronized**: Inspect corresponding tables, columns, constraints, RLS, triggers, types, nullability, defaults, and foreign keys when updating Dart models.
  3. **Inspect before implementing**: Check existing migrations and schema definitions first.
  4. **Data preservation & backfills**: Prefer adding structure, backfilling, updating code, and deprecating later over dropping data. Never drop tables or columns as shortcuts. Warn before destructive changes.
  5. **Pre-Implementation Check**: Report the DATABASE IMPACT matrix (Affected model/table, Schema change required, Migration, Data migration, RLS impact, Index impact, Breaking change) before implementing changes.
  6. **Atomic Change Requirement**: Dart model ↔ Serialization ↔ Repository ↔ Supabase API ↔ PostgreSQL Schema ↔ RLS/Indexes must all be delivered and verified consistently together.
  7. **The local stack is the only backend**: the database is the local Supabase stack (`supabase start`, container `supabase_db_icrc_fieldhospital`). The hosted project was retired on 2026-10-06; never `supabase db push`, `supabase link` or deploy functions to a hosted project. Back up first (`docker exec supabase_db_icrc_fieldhospital pg_dump -U postgres -Fc`), validate in a scratch database, then apply with `supabase migration up --local`. Never `supabase db reset`: it wipes the hospital's data.

## 5. UI & Design System
- **The design system is the source of truth for UI.** Read `docs/design_system.md` before adding or changing a screen. Import `package:icrc_fieldhospital/ui/design_system/design_system.dart`.
- **Before adding UI:** inspect `lib/ui/design_system/` and an existing screen with similar functionality. Reuse a component (`AppCard`, `AppSectionHeader`, `AppPageHeader`, `AppBadge`, `AppStatCard`, `AppDetailRow`, `AppDialog`, `AppSearchField`, `AppTabBar`, `AppEmptyState`/`AppLoadingState`/`AppErrorState`, `AppToast`) before writing a new one. Domain widgets (a patient card, an order row) compose these; they do not redraw the shell.
- **No arbitrary values.** Colours come from `context.colors` (roles, light and dark) — never `isDark ? Color(0x…) : Color(0x…)` for a surface, border or text. Text styles from `context.text` / `AppTypography`. Spacing from `AppSpacing`/`AppInsets`, radii from `AppRadius`, shadows from `AppShadows`, sizes from `AppDimensions`, breakpoints from `AppBreakpoints`. No new gradients, shadows, colours or radii. The accent is teal (`colors.accent`). Meaning hues (lab flags, triage, allergy tiers, statuses) stay with what they mean.
- **Large text is a normal state.** The user's text size goes up to 200% (`AppTextScaling`). No fixed heights around text (use `minHeight`), `Expanded`/`Flexible` for text in a `Row`, `Wrap` for chip/button groups, no ellipsis on clinical values, no `fontSize * factor` or text-scale clamping in widgets. Fixed extents that must stay fixed use `AppDimensions.scaled`/`forText`. Test new components at 200% on a 360px view.
- **Guarded.** `test/design_system_guard_test.dart` fails if a file under `lib/ui` gains a hard-coded colour, `fontSize` or radius. Do not raise the baseline to get past it; use a token. After migrating a screen to tokens, run `dart run tool/design_system_baseline.dart` to lower its allowance.
- **New design-system component only when** no existing one can represent the pattern; add it under `lib/ui/design_system/`, export it from `design_system.dart`, add it to `test/design_system_text_scale_test.dart` and to the docs.

## 6. Live Data & Realtime Channels
- **Every new live feed rides a shared channel.** The realtime server allows a client 100 channels and refuses the rest (`ChannelRateLimitReached`), after which feeds stop being live. A feed is a read of its rows, done again when a shared channel (`ScopedChannels`, `lib/data/services/scoped_channels.dart`) reports a change to its table. Pick the channel by what the rows belong to:
  - one patient: `_scopedRows(table, 'patient_id', patientId)`;
  - one encounter: `_scopedRows(table, 'encounter_id', encounterId)`;
  - many encounters (boards): `_scopedAnyRows(table, 'encounter_id', chunk)` inside `_streamByIds` (at most 100 ids per channel);
  - a catalogue an administrator sets up: `_groupRows('catalogue', table, ...)`, or `_scoped.watchGroup('catalogue', [tables], fetch)` for a computed read;
  - a hospital-wide list opened at sign-in: `_scoped.watchGroup('caseload', [tables], fetch)`.
- **Never** a raw `.stream(primaryKey: ...)`, `_db.channel(...)` or a new `_liveQuery([...])` call: each opens a channel of its own. The ones written before this rule are frozen; migrate them to a shared channel when you touch them.
- **A new table** goes into the matching list in `ScopedChannels` (`tables`, `anyTables` or `groups`) and must be in the `supabase_realtime` publication (a migration). A channel's tables are fixed when it joins, so an unlisted table fails an assert in debug.
- **No channel fits?** Add a scope kind or a group to `ScopedChannels` rather than a channel of your own, and say why in its comment.
- **Filter on the server.** Reads go through `_allPages` with the filter in the query (never a whole table filtered on the device), so no list is cut at 1000 rows. Access is still row-level security: a shared channel only signals "read again"; the read is the user's own.
- **Guarded.** `test/live_channels_guard_test.dart` fails if a file gains a `.stream(primaryKey:`, `.channel(` or `_liveQuery([` call. It cannot be raised to get past it; when you migrate an old feed, lower the file's count in the test. Debug builds log the channels held (`RealtimeChannelCounter`).
