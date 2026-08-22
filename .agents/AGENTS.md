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
