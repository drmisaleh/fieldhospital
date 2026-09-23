/// One clinician's arrangement of one customisable widget surface.
///
/// See docs/customisable-widget-surfaces-design.md §3.4. Stored as a jsonb blob
/// in `public.user_surface_layouts`; hand-written serialisation, like every
/// other model in this app.
library;

/// The number of vertical units a row span is counted in.
///
/// A widget's `rowSpan` is a *minimum* height in these units, not a clamp —
/// content that needs more room gets it. Only a widget that opts into
/// `clampToRowSpan` is held to exactly this height.
const double kSurfaceRowUnit = 48.0;

/// The full width of a surface, in columns.
const int kSurfaceColumns = 12;

/// One widget placed on a surface, at a size.
class SurfacePlacement {
  /// The registry id of the widget to render here.
  final String widgetId;

  /// Distinguishes two placements of the same repeatable widget. Null for the
  /// ordinary case, where a widget appears at most once.
  final String? instanceId;

  /// Width in twelfths. Stored as authored and clamped only at render time, so
  /// a layout arranged on a desktop survives being opened on a phone.
  final int colSpan;

  /// Minimum height in [kSurfaceRowUnit]s.
  final int rowSpan;

  const SurfacePlacement({
    required this.widgetId,
    this.instanceId,
    required this.colSpan,
    required this.rowSpan,
  });

  /// Identifies this placement within its layout. Drag data and widget keys use
  /// it, which is why a repeatable widget needs an instance id: without one,
  /// two placements would be indistinguishable to the grid.
  String get placementKey =>
      instanceId == null ? widgetId : '$widgetId#$instanceId';

  SurfacePlacement copyWith({int? colSpan, int? rowSpan}) => SurfacePlacement(
        widgetId: widgetId,
        instanceId: instanceId,
        colSpan: colSpan ?? this.colSpan,
        rowSpan: rowSpan ?? this.rowSpan,
      );

  Map<String, dynamic> toMap() => {
        'widget_id': widgetId,
        if (instanceId != null) 'instance_id': instanceId,
        'col_span': colSpan,
        'row_span': rowSpan,
      };

  /// Returns null for a row that cannot be read as a placement, so one bad
  /// entry costs its own card rather than the whole layout.
  static SurfacePlacement? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['widget_id'];
    if (id is! String || id.isEmpty) return null;
    final instance = raw['instance_id'];
    return SurfacePlacement(
      widgetId: id,
      instanceId: instance is String && instance.isNotEmpty ? instance : null,
      colSpan: _asInt(raw['col_span'], kSurfaceColumns),
      rowSpan: _asInt(raw['row_span'], 1),
    );
  }

  @override
  String toString() =>
      'SurfacePlacement($placementKey, $colSpan x $rowSpan)';
}

/// A surface's arrangement for one user.
class SurfaceLayout {
  /// Bumped when the blob's shape changes. A client that meets a version it
  /// does not know falls back to the role default and writes nothing, so an
  /// older build cannot clobber a newer one's layout.
  static const int currentSchemaVersion = 1;

  final String surfaceKey;

  /// Reading order. Rows are derived from this by greedy packing, not stored.
  final List<SurfacePlacement> placements;

  /// Widgets the user deliberately took out. Kept so that a removal sticks:
  /// without it, reconciliation would helpfully put every one of them back.
  final Set<String> removedIds;

  /// Every widget id this layout has been reconciled against. A widget that is
  /// neither placed nor removed nor seen is new, and only then is it appended.
  final Set<String> seenIds;

  final int schemaVersion;
  final DateTime? updatedAt;

  const SurfaceLayout({
    required this.surfaceKey,
    required this.placements,
    this.removedIds = const {},
    this.seenIds = const {},
    this.schemaVersion = currentSchemaVersion,
    this.updatedAt,
  });

  /// A layout holding nothing, for a surface with no saved row and no default.
  SurfaceLayout.empty(this.surfaceKey)
      : placements = const [],
        removedIds = const {},
        seenIds = const {},
        schemaVersion = currentSchemaVersion,
        updatedAt = null;

  /// True when this row came from a build newer than this one, and must be
  /// left alone.
  bool get isFromNewerSchema => schemaVersion > currentSchemaVersion;

  int indexOfPlacement(String placementKey) =>
      placements.indexWhere((p) => p.placementKey == placementKey);

  SurfaceLayout copyWith({
    List<SurfacePlacement>? placements,
    Set<String>? removedIds,
    Set<String>? seenIds,
    DateTime? updatedAt,
  }) =>
      SurfaceLayout(
        surfaceKey: surfaceKey,
        placements: placements ?? this.placements,
        removedIds: removedIds ?? this.removedIds,
        seenIds: seenIds ?? this.seenIds,
        schemaVersion: schemaVersion,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  /// The jsonb blob. The surface key and timestamps are columns, not blob keys.
  Map<String, dynamic> toMap() => {
        'schema_version': schemaVersion,
        'placements': placements.map((p) => p.toMap()).toList(),
        'removed': removedIds.toList()..sort(),
        'seen': seenIds.toList()..sort(),
      };

  /// Reads a blob. Tolerates junk: anything unreadable is simply absent, which
  /// degrades to a card missing rather than a chart that will not open.
  static SurfaceLayout fromMap(
    String surfaceKey,
    Map<String, dynamic> blob, {
    DateTime? updatedAt,
    int? schemaVersionColumn,
  }) {
    final rawPlacements = blob['placements'];
    return SurfaceLayout(
      surfaceKey: surfaceKey,
      placements: rawPlacements is List
          ? rawPlacements
              .map(SurfacePlacement.fromMap)
              .whereType<SurfacePlacement>()
              .toList()
          : const [],
      removedIds: _asStringSet(blob['removed']),
      seenIds: _asStringSet(blob['seen']),
      // The column wins when the two disagree: it is what a SQL migration
      // would have rewritten, and the blob may be the stale half.
      schemaVersion: schemaVersionColumn ??
          _asInt(blob['schema_version'], currentSchemaVersion),
      updatedAt: updatedAt,
    );
  }

  @override
  String toString() =>
      'SurfaceLayout($surfaceKey, v$schemaVersion, ${placements.length} placed, '
      '${removedIds.length} removed)';
}

int _asInt(Object? raw, int fallback) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw) ?? fallback;
  return fallback;
}

Set<String> _asStringSet(Object? raw) {
  if (raw is! List) return const {};
  return raw.whereType<String>().where((s) => s.isNotEmpty).toSet();
}
