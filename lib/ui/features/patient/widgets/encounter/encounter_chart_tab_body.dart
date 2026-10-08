import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/routes/app_links.dart';
import '../../../../../app/theme/app_theme.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_plan_model.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/lab_models.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/standing_order_schedule.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/encounter_draft_workspace.dart';
import '../../controllers/patient_controller.dart';
import '../../controllers/patient_session_controller.dart';
import '../../models/encounter_timeline_models.dart';
import '../charts/charts_tab_widget.dart';
import '../clinical_action_center_widget.dart';
import '../clinical_module_page.dart';
import '../diagnosis_management_widget.dart';
import 'disposition/encounter_disposition_tab.dart';
import 'encounter_medications_tab.dart';
import 'notes/encounter_notes_tab.dart';
import 'overview/encounter_overview_tab.dart';
import 'timeline/encounter_order_timeline_cards.dart' show EncounterLabResults;
import 'timeline/encounter_timeline_tab.dart';

/// What a chart tab is called and drawn with, wherever it is offered: the
/// full chart's tab strip, or the panel beside the ER and clinic boards.
extension ChartTabLabel on ChartTab {
  String get label => switch (tab) {
    EncounterTab.overview => 'Overview',
    EncounterTab.timeline => 'Timeline',
    EncounterTab.notes => 'Notes',
    EncounterTab.charts => 'Charts',
    EncounterTab.medications => 'Medications',
    EncounterTab.diagnoses => 'Diagnoses',
    EncounterTab.orders => 'Orders & Plan',
    EncounterTab.disposition => 'Disposition / Referral',
    _ => pageModule?.definition.displayName ?? slug,
  };

  IconData get icon => switch (tab) {
    EncounterTab.overview => LucideIcons.layoutDashboard,
    EncounterTab.timeline => LucideIcons.history,
    EncounterTab.notes => LucideIcons.fileText,
    EncounterTab.charts => LucideIcons.chartLine,
    EncounterTab.medications => LucideIcons.pill,
    EncounterTab.diagnoses => LucideIcons.stethoscope,
    EncounterTab.orders => LucideIcons.clipboardList,
    EncounterTab.disposition => LucideIcons.share2,
    _ => pageModule?.definition.icon ?? LucideIcons.layoutGrid,
  };
}

/// What the tabs of one encounter's chart read, gathered once by whoever
/// shows them.
///
/// Two hosts: the full chart, which holds every tab in a TabBarView, and the
/// panel the ER and clinic boards open one tab in. Both build a tab through
/// [buildEncounterChartTab], so a tab is the same page in either.
class EncounterChartTabData {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;
  final PatientController patientCtrl;
  final AuthController authCtrl;

  /// Null until the first emission: the Orders tab tells "loading" from
  /// "none".
  final List<ClinicalPlan>? plans;
  final List<ClinicalAction>? actions;

  /// Why the plans or orders could not be read, said by the Orders tab
  /// rather than spun on.
  final Object? ordersError;

  final List<EncounterEventItem> timelineEvents;
  final List<ClinicalModule> modules;
  final EncounterDraftWorkspace draftWorkspace;

  /// Each listened to by one tab only: a stream here may be listened to
  /// once, so the host opens one per tab that reads it.
  final Stream<List<LabResult>> labResults;
  final Stream<List<LabResult>> timelineLabResults;
  final Stream<List<StandingOrderCheck>> standingChecks;

  /// The session the host bound this encounter's vitals on; null before it
  /// has.
  final PatientSessionController? session;

  /// Moves to another tab of the same chart.
  final ValueChanged<EncounterTab> onGoToTab;

  const EncounterChartTabData({
    required this.encounter,
    required this.patient,
    required this.canEdit,
    required this.patientCtrl,
    required this.authCtrl,
    required this.plans,
    required this.actions,
    required this.ordersError,
    required this.timelineEvents,
    required this.modules,
    required this.draftWorkspace,
    required this.labResults,
    required this.timelineLabResults,
    required this.standingChecks,
    required this.session,
    required this.onGoToTab,
  });
}

/// When vitals were last taken on [encounterId], from the session the chart
/// bound them on; null before any, or when that session holds another
/// encounter's.
DateTime? lastVitalsAt(PatientSessionController session, String encounterId) {
  // Read first, so an Obx around this always has the list to watch.
  final vitals = session.selectedEncounterVitals.toList();
  if (session.boundVitalsEncounterId != encounterId) return null;
  DateTime? latest;
  for (final v in vitals) {
    if (latest == null || v.timestamp.isAfter(latest)) latest = v.timestamp;
  }
  return latest;
}

/// The page [tab] shows for [d]'s encounter.
Widget buildEncounterChartTab(ChartTab tab, EncounterChartTabData d) {
  // A reading width for the tabs that are text; the medications grid and the
  // overview surface size themselves.
  Widget capped(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: AppDimensions.contentMaxWidth,
      ),
      child: child,
    ),
  );
  const tabPadding = EdgeInsets.symmetric(
    horizontal: AppSpacing.lg,
    vertical: AppSpacing.sm,
  );

  switch (tab.tab) {
    case EncounterTab.overview:
      // Scrolls itself: while it is being rearranged it floats a Done control
      // over the viewport, and a control inside a page-level scroll view
      // anchors to the end of the content instead.
      return EncounterOverviewTab(
        patient: d.patient,
        encounter: d.encounter,
        canEdit: d.canEdit,
        patientCtrl: d.patientCtrl,
        authCtrl: d.authCtrl,
        timelineEvents: d.timelineEvents,
        onGoToTab: d.onGoToTab,
        actions: d.actions ?? const [],
        plans: d.plans ?? const [],
      );

    case EncounterTab.timeline:
      // Scrolls itself. Its feed is built on demand, which a page-level
      // scroll view would defeat by asking for every event's height at once.
      return Padding(
        padding: tabPadding,
        child: capped(
          StreamBuilder<List<LabResult>>(
            stream: d.timelineLabResults,
            builder: (context, labSnap) => EncounterLabResults(
              results: labSnap.data ?? const [],
              child: EncounterTimelineTab(
                patient: d.patient,
                encounter: d.encounter,
                events: d.timelineEvents,
                canEdit: d.canEdit,
                patientCtrl: d.patientCtrl,
                authCtrl: d.authCtrl,
                onGoToTab: d.onGoToTab,
              ),
            ),
          ),
        ),
      );

    case EncounterTab.notes:
      return Padding(
        padding: tabPadding,
        child: capped(
          EncounterNotesTab(
            patient: d.patient,
            encounter: d.encounter,
            canEdit: d.canEdit,
            patientCtrl: d.patientCtrl,
            authCtrl: d.authCtrl,
            workspace: d.draftWorkspace,
          ),
        ),
      );

    case EncounterTab.charts:
      return ChartsTabWidget(
        patient: d.patient,
        encounter: d.encounter,
        canEdit: d.canEdit,
        patientCtrl: d.patientCtrl,
        modules: d.modules,
      );

    case EncounterTab.medications:
      // No page scroll: the chart inside fills its box and scrolls itself,
      // and a scroll view around it would swallow every drag over it. No
      // width cap: the 24-hour grid is wider than any screen.
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: EncounterMedicationsTab(
          patient: d.patient,
          encounter: d.encounter,
          canEdit: d.canEdit,
        ),
      );

    case EncounterTab.diagnoses:
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: capped(
          DiagnosisManagementWidget(
            patientId: d.patient.id,
            encounterId: d.encounter.id,
            readOnly: d.encounter.isClosed,
          ),
        ),
      );

    case EncounterTab.orders:
      // No page scroll: the tab scrolls itself and builds its rows as they
      // come into view. Its padding and width cap ride in.
      return StreamBuilder<List<LabResult>>(
        stream: d.labResults,
        builder: (context, labResults) =>
            StreamBuilder<List<StandingOrderCheck>>(
              stream: d.standingChecks,
              // The session's vitals are this encounter's: a vitals entry is
              // a vital-signs order carried out.
              builder: (context, checks) {
                Widget centre(DateTime? lastVitals) =>
                    ClinicalActionCenterWidget(
                      encounterId: d.encounter.id,
                      patient: d.patient,
                      encounter: d.encounter,
                      plans: d.plans,
                      actions: d.actions,
                      labResults: labResults.data ?? const [],
                      standingChecks: checks.data ?? const [],
                      lastVitalsAt: lastVitals,
                      // A failed stream is said, not spun on or dropped.
                      ordersError: d.ordersError,
                      labResultsError: labResults.error,
                      standingChecksError: checks.error,
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      maxContentWidth: AppDimensions.contentMaxWidth,
                    );
                final session = d.session;
                if (session == null) return centre(null);
                return Obx(() => centre(lastVitalsAt(session, d.encounter.id)));
              },
            ),
      );

    case EncounterTab.disposition:
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: capped(
          EncounterDispositionTab(
            activePatient: d.patient,
            encounter: d.encounter,
            canEdit: d.canEdit,
            patientCtrl: d.patientCtrl,
            authCtrl: d.authCtrl,
            actions: d.actions ?? const [],
            plans: d.plans ?? const [],
          ),
        ),
      );

    default:
      // A module's page, built-in or composed. [ClinicalModulePage] holds the
      // one switch from module to page.
      final module = tab.pageModule;
      if (module == null) return const SizedBox.shrink();
      return ClinicalModulePage(
        module: module,
        patient: d.patient,
        encounter: d.encounter,
      );
  }
}
