import 'package:flutter/material.dart';

import 'workspace_portal.dart';

/// What kind of record a tab holds.
///
/// [patient] and [encounter] are two views of the same chart and collapse into
/// one tab. The record kinds each get their own tab, even for a patient who
/// already has a chart open: a surgeon working a dossier and a clinician
/// reading the chart are different tasks. Tabs sharing a patient share one
/// session, so that costs no extra streams.
enum TabKind {
  patient,
  encounter,
  surgery,
  labRequest,
  radiologyRequest,

  /// A department's worklist (`/lab-portal`, `/opd-portal?line=…`), keyed by
  /// [WorkspacePortal.keyFor]. Grouped ahead of the records in the strip,
  /// with a cap of its own, so moving between portals never pushes a chart
  /// out. See `docs/patient-tabs-design.md` §3.9.
  portal;

  /// Whether this kind is just another way of looking at the patient chart.
  bool get isChart => this == TabKind.patient || this == TabKind.encounter;
}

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

  /// What this tab holds.
  final TabKind kind;

  /// Surgery or request id, for the record kinds; the portal key
  /// ([WorkspacePortal.keyFor]) for a portal.
  final String? recordId;

  /// Location currently shown. Updated as the user navigates within the tab.
  final String location;

  /// What the router carried alongside [location] (`GoRouterState.extra`).
  /// Some screens are not rebuilt from their location alone: the encounter
  /// form at `/patients/:id/encounters/new` learns from it whether it is an ER
  /// visit, an admission or an edit of an existing visit, and without it opens
  /// as a blank OPD booking. Coming back to the tab passes it again.
  final Object? extra;

  /// Locations previously visited in this tab, oldest first. Drives per-tab
  /// back navigation; [location] is not included.
  final List<String> history;

  /// The tab that was in front when this one opened - the ER portal a chart
  /// was opened from, say. Back returns to it once [history] is used up.
  /// Null when nothing was, and for a tab put back after a restart.
  final String? openerId;

  /// Where the workspace was when this tab opened. Back returns there when it
  /// was a section with no tab of its own (the results inbox, the patient
  /// directory) and [openerId] names none.
  final String? openedFrom;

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
    this.kind = TabKind.patient,
    this.recordId,
    this.extra,
    this.history = const [],
    this.openerId,
    this.openedFrom,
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
    for (final unit in (patientId ?? recordId ?? encounterId ?? id).codeUnits) {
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
    // A record kind is its own tab, matched only by its own id. Without this
    // a dossier would fold into its patient's chart tab.
    if (!kind.isChart || !subject.kind.isChart) {
      return kind == subject.kind &&
          recordId != null &&
          recordId == subject.recordId;
    }
    if (patientId != null && patientId == subject.patientId) return true;
    if (encounterId != null && encounterId == subject.encounterId) return true;
    return false;
  }

  WorkspaceTab copyWith({
    String? patientId,
    String? encounterId,
    TabKind? kind,
    String? recordId,
    String? location,
    // Replaces [extra] when given, null included; kept otherwise.
    Object? extra = _keep,
    List<String>? history,
    String? title,
    String? subtitle,
    bool? pinned,
    bool? dirty,
    DateTime? lastActiveAt,
    // Replaces the opener with [openerId] and [openedFrom] as given, nulls
    // included, rather than keeping the old one.
    bool newOpener = false,
    String? openerId,
    String? openedFrom,
  }) {
    return WorkspaceTab(
      id: id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      kind: kind ?? this.kind,
      recordId: recordId ?? this.recordId,
      location: location ?? this.location,
      extra: identical(extra, _keep) ? this.extra : extra,
      history: history ?? this.history,
      openerId: newOpener ? openerId : this.openerId,
      openedFrom: newOpener ? openedFrom : this.openedFrom,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      pinned: pinned ?? this.pinned,
      dirty: dirty ?? this.dirty,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
    );
  }

  static const Object _keep = Object();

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

  /// Surgery or request id, for the record kinds.
  final String? recordId;

  final TabKind kind;

  const LocationSubject({
    this.patientId,
    this.encounterId,
    this.recordId,
    this.kind = TabKind.patient,
  });

  /// Identity of the tab that should own this location, or null when the
  /// location is a section that opens no tab (dashboard, patient directory,
  /// settings).
  String? get tabId => kind.isChart ? (patientId ?? encounterId) : recordId;

  bool get isEmpty => tabId == null;

  static const LocationSubject none = LocationSubject();

  /// Record routes, matched before the patient/encounter parsing below because
  /// `/lab-portal/:requestId` would otherwise look like a bare portal path.
  static LocationSubject? _parseRecord(List<String> segments) {
    String? after(String head, {int at = 0}) =>
        segments.length > at + 1 && segments[at] == head
            ? _nonEmpty(segments[at + 1])
            : null;

    // `/dossier/:id` and `/ot-portal/dossier/:id`
    final dossier = after('dossier') ??
        (segments.length > 2 && segments[0] == 'ot-portal'
            ? after('dossier', at: 1)
            : null);
    if (dossier != null) {
      return LocationSubject(kind: TabKind.surgery, recordId: dossier);
    }

    final lab = after('lab-portal');
    if (lab != null) {
      return LocationSubject(kind: TabKind.labRequest, recordId: lab);
    }

    final radiology = after('radiology-portal');
    if (radiology != null) {
      return LocationSubject(
        kind: TabKind.radiologyRequest,
        recordId: radiology,
      );
    }
    return null;
  }

  static LocationSubject parse(String location) {
    final uri = Uri.parse(location);
    final segments = uri.pathSegments;
    final query = uri.queryParameters;

    final record = _parseRecord(segments);
    if (record != null) return record;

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
      // `/er-portal/:encounterId/...` and `/mci-portal/:encounterId/...`
      if ((seg == 'er-portal' || seg == 'mci-portal') && encounterId == null) {
        encounterId = _nonEmpty(segments[i + 1]);
      }
    }

    // `/patients/:patientId/encounters/new` names no encounter.
    if (encounterId == 'new') encounterId = null;

    if (patientId == null && encounterId == null) {
      // Last, so `/lab-portal/:id` (a record) and `/er-portal/:encounterId`
      // (a chart) never read as their portal.
      final portal = WorkspacePortal.keyFor(location);
      return portal == null
          ? none
          : LocationSubject(kind: TabKind.portal, recordId: portal);
    }

    return LocationSubject(
      patientId: patientId,
      encounterId: encounterId,
      kind: patientId != null ? TabKind.patient : TabKind.encounter,
    );
  }

  static String? _nonEmpty(String? value) =>
      (value == null || value.isEmpty) ? null : value;

  @override
  bool operator ==(Object other) =>
      other is LocationSubject &&
      other.patientId == patientId &&
      other.encounterId == encounterId &&
      other.recordId == recordId &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(patientId, encounterId, recordId, kind);

  @override
  String toString() =>
      'LocationSubject($kind, p=$patientId, e=$encounterId, r=$recordId)';
}
