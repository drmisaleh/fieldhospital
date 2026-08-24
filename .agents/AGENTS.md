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
