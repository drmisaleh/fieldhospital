import 'dart:async';

import 'package:get/get.dart';

import 'patient_session_controller.dart';

/// Owns one [PatientSessionController] per open chart.
///
/// Exists to break what would otherwise be a dependency cycle: `TabsController`
/// decides which chart is focused, and [PatientController] needs to know which
/// session its legacy `selected*` shims should read. Both talk to this registry
/// instead of to each other. See `docs/patient-tabs-design.md` §3.4.
class PatientSessionRegistry extends GetxService {
  /// [mayOpenChart] is asked before a session is created. A session streams
  /// the patient's encounters, vitals, notes and allergies the moment it
  /// exists, so a chart the workspace shell refuses to show must not get one —
  /// otherwise the screen is locked while the data arrives anyway.
  ///
  /// The app passes the user's `view_patient_chart`; left out, every chart
  /// may open, which is what a test that never signs anybody in wants.
  PatientSessionRegistry({bool Function()? mayOpenChart})
      : _mayOpenChart = mayOpenChart ?? _ungated;

  static bool _ungated() => true;

  final bool Function() _mayOpenChart;

  static const String _detachedTag = '__detached_patient_session__';

  /// Patient whose chart is focused, or null on a dashboard or portal screen.
  final RxnString currentPatientId = RxnString();

  /// Session for the focused chart, or a permanently empty one when no chart
  /// is focused.
  ///
  /// The empty fallback matters: a screen that reads `selected*` while no chart
  /// is open must see nothing, never the last patient looked at. Showing a
  /// stale patient is the failure mode this whole design exists to prevent.
  PatientSessionController get current {
    final id = currentPatientId.value;
    return id == null ? detached : session(id);
  }

  PatientSessionController get detached {
    if (!Get.isRegistered<PatientSessionController>(tag: _detachedTag)) {
      Get.put(
        PatientSessionController.detached(),
        tag: _detachedTag,
        permanent: true,
      );
    }
    return Get.find<PatientSessionController>(tag: _detachedTag);
  }

  /// The session for [patientId], creating and starting it if needed.
  ///
  /// The empty [detached] session when the user may not open charts: nothing
  /// is fetched, and a caller that reads it sees no patient rather than null.
  /// A session that already exists is returned regardless — a badge switch on
  /// a shared tablet keeps the previous user's charts open behind the shell's
  /// gate rather than destroying their unsaved drafts.
  PatientSessionController session(String patientId) {
    _touch(patientId);
    if (Get.isRegistered<PatientSessionController>(tag: patientId)) {
      return Get.find<PatientSessionController>(tag: patientId);
    }
    if (!_mayOpenChart()) return detached;
    return Get.put(
      PatientSessionController(patientId: patientId),
      tag: patientId,
    );
  }

  /// How many charts besides the focused one keep their live feeds: the
  /// ones most recently looked at. Each chart holds some twenty realtime
  /// channels and the server refuses every channel past 100 on one
  /// connection, so a workspace with many chart tabs open went not live
  /// everywhere. A chart further back pauses its feeds, keeping what they
  /// showed, and they reopen, fetched afresh, when it is looked at again.
  static const liveRecentCharts = 2;

  /// Patients whose charts were asked for, least recently first.
  final List<String> _recent = [];
  bool _enforceScheduled = false;

  void _touch(String patientId) {
    if (_recent.isNotEmpty && _recent.last == patientId) return;
    _recent
      ..remove(patientId)
      ..add(patientId);
    _scheduleEnforce();
  }

  /// Pauses and resumes charts' feeds outside the build that asked for a
  /// chart: starting subscriptions inside a build is what rebuilt pages
  /// mid-layout.
  void _scheduleEnforce() {
    if (_enforceScheduled) return;
    _enforceScheduled = true;
    scheduleMicrotask(() {
      _enforceScheduled = false;
      final focused = currentPatientId.value;
      final live = <String>{
        ?focused,
        ..._recent.reversed.take(liveRecentCharts + (focused == null ? 0 : 1)),
      };
      for (final id in [..._recent]) {
        if (!Get.isRegistered<PatientSessionController>(tag: id)) {
          _recent.remove(id);
          continue;
        }
        final s = Get.find<PatientSessionController>(tag: id);
        if (live.contains(id)) {
          s.resumeFeeds();
        } else {
          s.pauseFeeds();
        }
      }
    });
  }

  bool has(String patientId) =>
      Get.isRegistered<PatientSessionController>(tag: patientId);

  /// Whether any open chart holds unsaved form input. Signing out clears
  /// every draft, so this is asked before it.
  bool get anyUnsavedDrafts => _recent.any(hasUnsavedDrafts);

  /// Whether [patientId]'s chart holds unsaved form input, **without creating
  /// a session** for a chart that has none yet.
  ///
  /// The tab strip asks this while building each chip. Going through [session]
  /// there would call `Get.put`, whose `onInit` opens this patient's Supabase
  /// subscriptions — starting streams from inside a widget build, whose
  /// emissions then rebuild the routed page mid-layout.
  bool hasUnsavedDrafts(String patientId) {
    if (!has(patientId)) return false;
    final s = session(patientId);
    return s.drafts.hasUnsavedDrafts.value || s.hasUnsavedNoteWork;
  }

  /// Point the legacy shims at [patientId]. Null means no chart is focused.
  ///
  /// Also opens the session here, which is deliberate. TabsController calls
  /// this from a post-frame callback, so the chart's streams start outside any
  /// build; by the time the screen renders, `PatientScope.of` finds an
  /// existing session instead of creating one — and starting subscriptions
  /// during build is what rebuilt pages mid-layout.
  void focus(String? patientId) {
    if (patientId != null) session(patientId);
    if (currentPatientId.value == patientId) return;
    currentPatientId.value = patientId;
    _scheduleEnforce();
  }

  /// Open the focused chart's session if it may open now.
  ///
  /// A restored tab is focused before the permission matrix has loaded, when
  /// [session] still refuses; the app calls this when the matrix arrives, or
  /// the user changes, so the chart does not stay empty until the next tab
  /// switch.
  void reopen() {
    final id = currentPatientId.value;
    if (id != null) session(id);
  }

  /// Dispose the session for [patientId], cancelling its Supabase streams.
  /// Called when a tab closes — without it, every chart ever opened would keep
  /// its subscriptions for the life of the session.
  void release(String patientId) {
    _recent.remove(patientId);
    if (currentPatientId.value == patientId) currentPatientId.value = null;
    if (Get.isRegistered<PatientSessionController>(tag: patientId)) {
      Get.delete<PatientSessionController>(tag: patientId, force: true);
    }
  }
}
