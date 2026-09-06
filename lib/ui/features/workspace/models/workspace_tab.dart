import 'package:flutter/material.dart';

/// One open record in the workspace — normally a patient chart.
///
/// Tabs are derived from the router location rather than created explicitly at
/// each navigation call site: with 56 `context.go` and 29 `context.push` calls
/// spread over 21 files, deriving is the only way to stay consistent without
/// rewiring all of them. See `docs/patient-tabs-design.md`.
@immutable
class WorkspaceTab {
  /// Opaque, stable handle for this tab. Deliberately *not* the patient or
  /// encounter id: a tab opened on a bare encounter later learns which patient
  /// it belongs to, and identity must survive that without the tab appearing
  /// to be a different one. Matching against a location goes through
  /// [matches] instead.
  final String id;

  /// Patient this tab is about, once known. Null for a tab opened on an
  /// encounter whose patient has not been named by any location yet.
  final String? patientId;

  /// Encounter this tab was opened on, when the location named one.
  final String? encounterId;

  /// Location currently shown. Updated as the user navigates within the tab.
  final String location;

  /// Locations previously visited in this tab, oldest first. Drives per-tab
  /// back navigation; [location] is not included.
  final List<String> history;

  final String title;
  final String? subtitle;

  /// Exempt from eviction when the tab cap is reached.
  final bool pinned;

  /// Unsaved work is present. Blocks silent close and eviction.
  final bool dirty;

  /// Ordering key for least-recently-used eviction.
  final DateTime lastActiveAt;

  const WorkspaceTab({
    required this.id,
    required this.location,
    required this.title,
    required this.lastActiveAt,
    this.patientId,
    this.encounterId,
    this.history = const [],
    this.subtitle,
    this.pinned = false,
    this.dirty = false,
  });

  /// Stable per-patient accent, used to tell charts apart at a glance.
  ///
  /// Having several charts open is the classic setup for documenting on the
  /// wrong patient, so colour is a safety affordance here, not decoration —
  /// it pairs with the identity banner the content area shows.
  Color get accent {
    const palette = [
      Color(0xFF14B8A6), // teal
      Color(0xFFF59E0B), // amber
      Color(0xFF8B5CF6), // violet
      Color(0xFFEC4899), // pink
      Color(0xFF3B82F6), // blue
      Color(0xFF10B981), // emerald
      Color(0xFFF43F5E), // rose
      Color(0xFF6366F1), // indigo
    ];
    // Keyed on the patient (not the tab handle) so one patient always reads
    // as the same colour, in this session and the next.
    var hash = 0;
    for (final unit in (patientId ?? encounterId ?? id).codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return palette[hash % palette.length];
  }

  /// True when [location] is this tab's current location or somewhere in the
  /// history it owns.
  bool owns(String candidate) =>
      location == candidate || history.contains(candidate);

  /// Whether this tab is the chart [subject] belongs to.
  ///
  /// Matching on either id is what stops a patient reached first by encounter
  /// (`/encounter-details/e1`) and then by name (`/patients/p1/encounter/e1`)
  /// from opening two charts for one person.
  bool matches(LocationSubject subject) {
    if (patientId != null && patientId == subject.patientId) return true;
    if (encounterId != null && encounterId == subject.encounterId) return true;
    return false;
  }

  WorkspaceTab copyWith({
    String? patientId,
    String? encounterId,
    String? location,
    List<String>? history,
    String? title,
    String? subtitle,
    bool? pinned,
    bool? dirty,
    DateTime? lastActiveAt,
  }) {
    return WorkspaceTab(
      id: id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      location: location ?? this.location,
      history: history ?? this.history,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      pinned: pinned ?? this.pinned,
      dirty: dirty ?? this.dirty,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is WorkspaceTab && other.id == id);

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'WorkspaceTab($id, $location)';
}

/// The patient and encounter a router location refers to, if any.
///
/// The route table spells the same ideas several ways — `/patients/:id`,
/// `/er-portal/:encounterId/patient/:patientId`, `?patientId=` — so this
/// normalises all of them into one subject. Kept as a pure function so it can
/// be tested without a router.
@immutable
class LocationSubject {
  final String? patientId;
  final String? encounterId;

  const LocationSubject({this.patientId, this.encounterId});

  /// Identity of the tab that should own this location, or null when the
  /// location is not about a specific record (dashboard, portals, settings).
  String? get tabId => patientId ?? encounterId;

  bool get isEmpty => patientId == null && encounterId == null;

  static const LocationSubject none = LocationSubject();

  static LocationSubject parse(String location) {
    final uri = Uri.parse(location);
    final segments = uri.pathSegments;
    final query = uri.queryParameters;

    String? patientId = _nonEmpty(query['patientId']);
    String? encounterId = _nonEmpty(query['encounterId']);

    // Path forms: `/patients/:patientId/...` and `.../patient/:patientId/...`
    for (var i = 0; i < segments.length - 1; i++) {
      final seg = segments[i];
      if ((seg == 'patients' || seg == 'patient') && patientId == null) {
        patientId = _nonEmpty(segments[i + 1]);
      }
      // `/encounter/:id`, `/encounters/:id`, `/encounter-details/:id`
      if ((seg == 'encounter' ||
              seg == 'encounters' ||
              seg == 'encounter-details' ||
              seg == 'er-end-visit') &&
          encounterId == null) {
        encounterId = _nonEmpty(segments[i + 1]);
      }
      // `/er-portal/:encounterId/...`
      if (seg == 'er-portal' && encounterId == null) {
        encounterId = _nonEmpty(segments[i + 1]);
      }
    }

    // `/patients/:patientId/encounters/new` names no encounter.
    if (encounterId == 'new') encounterId = null;

    if (patientId == null && encounterId == null) return none;

    return LocationSubject(patientId: patientId, encounterId: encounterId);
  }

  static String? _nonEmpty(String? value) =>
      (value == null || value.isEmpty) ? null : value;

  @override
  bool operator ==(Object other) =>
      other is LocationSubject &&
      other.patientId == patientId &&
      other.encounterId == encounterId;

  @override
  int get hashCode => Object.hash(patientId, encounterId);

  @override
  String toString() => 'LocationSubject(p=$patientId, e=$encounterId)';
}
