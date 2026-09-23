import '../../../../../data/models/surface_layout.dart';
import 'surface_widget.dart';

/// The result of bringing a saved arrangement up to date with the code.
class SurfaceReconciliation {
  /// The arrangement to render.
  final SurfaceLayout layout;

  /// Widgets that appeared in this release and were appended, so the surface can
  /// say so once rather than letting a card turn up unexplained.
  final List<String> newWidgetIds;

  /// Whether [layout] differs from what was read, and so wants saving.
  final bool changed;

  /// True when the saved row came from a newer build and was left alone. Nothing
  /// may be written back in that case.
  final bool ignoredNewerSchema;

  const SurfaceReconciliation({
    required this.layout,
    this.newWidgetIds = const [],
    this.changed = false,
    this.ignoredNewerSchema = false,
  });
}

/// Brings [saved] into line with what [registry] actually offers.
///
/// Lives here rather than on [SurfaceLayout] because it needs registry
/// metadata, and `lib/data/models` must not import from `lib/ui`. Pure, so the
/// rules below are testable without a controller or a database.
///
/// Pass [saved] as null when the user has never saved an arrangement; the role
/// default is then returned untouched apart from the ledger.
///
/// The rules, in order — see docs/customisable-widget-surfaces-design.md §3.9:
///
/// 1. A newer `schema_version` is left entirely alone.
/// 2. Placements naming a widget the registry no longer has are dropped.
/// 3. A widget that is new — not placed, not removed, not previously seen — is
///    appended and reported.
/// 4. A widget that must never be absent is re-inserted.
/// 5. The pinned widget is forced to the top at full width.
SurfaceReconciliation reconcileSurfaceLayout({
  required SurfaceRegistryMeta registry,
  required List<SurfacePlacement> roleDefault,
  SurfaceLayout? saved,
}) {
  final metas = {for (final m in registry.metas) m.id: m};
  final everyId = metas.keys.toSet();

  // 1. A row written by a newer build. Render the default and write nothing:
  // on a shared tablet mid-rollout, an older build must not rewrite a layout it
  // does not understand.
  if (saved != null && saved.isFromNewerSchema) {
    return SurfaceReconciliation(
      layout: SurfaceLayout(
        surfaceKey: registry.surfaceKey,
        placements: List.unmodifiable(roleDefault),
        seenIds: everyId,
      ),
      ignoredNewerSchema: true,
    );
  }

  final startedFromDefault = saved == null;
  final removed = Set<String>.from(saved?.removedIds ?? const <String>{});
  final seen = Set<String>.from(saved?.seenIds ?? const <String>{});
  var changed = false;

  // 2. Drop what no longer exists. A retired widget costs its own card, and
  // silently: there is nothing useful to tell a clinician about an id.
  final placements = <SurfacePlacement>[];
  for (final p in (saved?.placements ?? roleDefault)) {
    if (!metas.containsKey(p.widgetId)) {
      changed = true;
      continue;
    }
    placements.add(p);
  }

  // A first-ever load has seen nothing, but everything in the default is by
  // definition not new to this user — so the ledger starts full rather than
  // announcing the whole surface as new.
  if (startedFromDefault && seen.isEmpty) {
    seen.addAll(everyId);
  }

  // 3. Append what shipped since this layout was last touched.
  final placedIds = placements.map((p) => p.widgetId).toSet();
  final newWidgetIds = <String>[];
  for (final meta in registry.metas) {
    if (placedIds.contains(meta.id)) continue;
    if (removed.contains(meta.id)) continue; // deliberately taken out, stays out
    if (seen.contains(meta.id)) continue; // known about and not placed: leave it
    placements.add(meta.defaultPlacement());
    placedIds.add(meta.id);
    seen.add(meta.id);
    newWidgetIds.add(meta.id);
    changed = true;
  }

  // 4. A widget that must never be absent. Reached by a hand-edited row, an
  // older build, or a bug — and the point is that none of those can produce a
  // chart without an allergy list on it.
  for (final meta in registry.nonRemovableMetas) {
    if (placedIds.contains(meta.id)) continue;
    placements.insert(0, meta.defaultPlacement());
    placedIds.add(meta.id);
    removed.remove(meta.id);
    seen.add(meta.id);
    changed = true;
  }

  // 5. The pinned widget goes first, at full width. Its position is as much of
  // the safety property as its presence: an allergy list below three other
  // cards is functionally hidden on a tablet.
  final pinned = registry.pinnedMeta;
  if (pinned != null) {
    final at = placements.indexWhere((p) => p.widgetId == pinned.id);
    if (at > 0) {
      placements.insert(0, placements.removeAt(at));
      changed = true;
    }
    if (placements.isNotEmpty &&
        placements.first.widgetId == pinned.id &&
        placements.first.colSpan != kSurfaceColumns) {
      placements[0] = placements.first.copyWith(colSpan: kSurfaceColumns);
      changed = true;
    }
  }

  if (!setEquals(seen, saved?.seenIds) || !setEquals(removed, saved?.removedIds)) {
    changed = true;
  }

  return SurfaceReconciliation(
    layout: SurfaceLayout(
      surfaceKey: registry.surfaceKey,
      placements: List.unmodifiable(placements),
      removedIds: Set.unmodifiable(removed),
      seenIds: Set.unmodifiable(seen),
      updatedAt: saved?.updatedAt,
    ),
    newWidgetIds: List.unmodifiable(newWidgetIds),
    // A first load off the role default has nothing worth saving: the user has
    // not arranged anything, and writing now would freeze today's default.
    changed: changed && !startedFromDefault,
  );
}

bool setEquals(Set<String> a, Set<String>? b) {
  if (b == null) return a.isEmpty;
  return a.length == b.length && a.containsAll(b);
}
