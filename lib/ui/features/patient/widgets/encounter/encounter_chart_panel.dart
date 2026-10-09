import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/routes/app_links.dart';
import '../../../../../app/theme/app_theme.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_plan_model.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/lab_models.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/standing_order_schedule.dart';
import '../../../../../data/services/database_service.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../surgery/controllers/surgery_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_controller.dart';
import '../../controllers/patient_session_controller.dart';
import 'encounter_chart_tab_body.dart';
import 'encounter_timeline_events.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// The chart tabs an ER or clinic board opens in its panel. Overview is not
/// among them: the board is that visit's overview.
const List<ChartTab> encounterPanelTabs = [
  ChartTab(EncounterTab.timeline),
  ChartTab(EncounterTab.notes),
  ChartTab(EncounterTab.charts),
  ChartTab(EncounterTab.medications),
  ChartTab(EncounterTab.diagnoses),
  ChartTab(EncounterTab.orders),
  ChartTab(EncounterTab.disposition),
];

/// Opens [tab] in the panel of [encounterId]'s board, or closes the panel
/// when [tab] is null or the Overview.
///
/// The panel lives in the location, the way the full chart's tab does, so a
/// link from the results inbox and a tap on the board land on the same
/// screen. `Router.neglect`, as the chart's tabs do: a panel is a view of the
/// visit, not a place, and Back should leave the visit rather than replay
/// every panel that was looked at.
void openEncounterPanel(
  BuildContext context,
  String encounterId,
  ChartTab? tab,
) {
  final state = GoRouterState.of(context);
  final parent = state.uri.queryParameters['parentEncounterId'];
  final link = tab == null || tab.tab == EncounterTab.overview
      ? AppLinks.encounter(encounterId, parentEncounterId: parent)
      : AppLinks.encounterChartTab(encounterId, tab, parentEncounterId: parent);
  // Carry `extra` over: the board falls back to the encounter it was handed
  // while the shared encounter list is still loading.
  Router.neglect(context, () => context.go(link, extra: state.extra));
}

/// A board with a chart tab beside it, or over it where there is no room.
///
/// At [AppBreakpoints.split] and wider the panel takes the larger share
/// beside the board: the tabs it shows (the orders list, the 24-hour
/// medication grid) want width more than the board does, and the board
/// reflows into one column. Narrower, the panel covers the board, which is
/// kept alive underneath so a note half-typed on it is still there when the
/// panel closes.
///
/// The board is held by a [GlobalKey], so opening or closing the panel, or
/// crossing the breakpoint, moves it rather than rebuilding it.
class EncounterPanelLayout extends StatefulWidget {
  final Widget board;

  /// The open panel, or null for the board alone.
  final Widget? panel;

  const EncounterPanelLayout({super.key, required this.board, this.panel});

  @override
  State<EncounterPanelLayout> createState() => _EncounterPanelLayoutState();
}

class _EncounterPanelLayoutState extends State<EncounterPanelLayout> {
  final GlobalKey _boardKey = GlobalKey(debugLabel: 'encounter-board');

  @override
  Widget build(BuildContext context) {
    final board = KeyedSubtree(key: _boardKey, child: widget.board);
    final panel = widget.panel;
    if (panel == null) return board;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= AppBreakpoints.split) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 5, child: board),
              VerticalDivider(width: 1, color: context.colors.border),
              Expanded(flex: 7, child: panel),
            ],
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            Visibility(visible: false, maintainState: true, child: board),
            panel,
          ],
        );
      },
    );
  }
}

/// One tab of an encounter's chart, opened beside its ER or clinic board.
///
/// The same page the full chart shows for that tab
/// ([buildEncounterChartTab]), with a header that names it, switches to
/// another, and closes it. Opens the queries its tabs read itself, so the
/// board pays for none of them until a panel is open.
class EncounterChartPanel extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final ChartTab tab;
  final bool canEdit;

  const EncounterChartPanel({
    super.key,
    required this.encounter,
    required this.patient,
    required this.tab,
    required this.canEdit,
  });

  @override
  State<EncounterChartPanel> createState() => _EncounterChartPanelState();
}

class _EncounterChartPanelState extends State<EncounterChartPanel> {
  /// The visit-wide queries: what the orders, disposition and timeline tabs
  /// read. Opened once per encounter.
  String? _streamsEncounterId;
  late Stream<List<ClinicalPlan>> _plansStream;
  late Stream<List<ClinicalAction>> _actionsStream;
  late Stream<List<MedicationAdministrationRecord>> _marStream;

  /// The queries one tab listens to. A stream here may be listened to once,
  /// so each tab shown opens its own rather than re-listening to the last
  /// tab's.
  String? _tabStreamsKey;
  late Stream<List<LabResult>> _labResultsStream;
  late Stream<List<LabResult>> _timelineLabResultsStream;
  late Stream<List<StandingOrderCheck>> _standingChecksStream;

  /// The encounter bound on the session, and the session it was bound into.
  /// See EncounterDetailView: the scope can appear after the first bind.
  String? _boundEncounterId;
  PatientSessionController? _boundSession;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(covariant EncounterChartPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id ||
        oldWidget.tab != widget.tab) {
      _bind();
    }
  }

  void _bind() {
    final id = widget.encounter.id;
    final db = Get.find<DatabaseService>();

    if (_streamsEncounterId != id) {
      _streamsEncounterId = id;
      _plansStream = LiveFeeds.stream('Plans', () => db.getPlansForEncounterStream(id));
      _actionsStream = LiveFeeds.stream('Orders', () => db.getActionsForEncounterStream(id));
      _marStream = LiveFeeds.stream('Doses given', () => db.getMedicationAdministrationsForEncounterStream(id));
    }

    final tabKey = '$id/${widget.tab.slug}';
    if (_tabStreamsKey != tabKey) {
      _tabStreamsKey = tabKey;
      _labResultsStream = LiveFeeds.stream('Lab results', () => db.getLabResultsForEncounterStream(id));
      _timelineLabResultsStream = LiveFeeds.stream('Lab results', () => db.getLabResultsForEncounterStream(id));
      _standingChecksStream = LiveFeeds.stream('Standing order checks', () => db.getStandingOrderChecksForEncounterStream(id));
    }

    // What the boards do not bind for themselves: the Charts tab's fluid
    // balance, the Medications tab's orders, and the note workspace the
    // Notes tab writes in. Every bind here is a no-op for an encounter
    // already bound.
    final session = PatientScope.sessionOrFocused(context);
    if (_boundEncounterId != id || !identical(_boundSession, session)) {
      _boundEncounterId = id;
      _boundSession = session;
      session.bindEncounterVitals(id);
      session.bindEncounterClinicalEntries(id);
      session.bindEncounterFluidRecords(id);
      session.bindEncounterCheckpointResponses(id);
      session.bindEncounterConsents(id);
      session.medications.bindEncounter(
        patientId: widget.patient.id,
        encounterId: id,
      );
      session.draftWorkspace(id);
    }
  }

  void _goToTab(EncounterTab tab) =>
      openEncounterPanel(context, widget.encounter.id, ChartTab(tab));

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final surgeryCtrl = Get.find<SurgeryController>();
    final session = PatientScope.sessionOrFocused(context);
    final encounter = widget.encounter;
    final patient = widget.patient;
    final tab = widget.tab;
    final readsTimeline =
        tab.tab == EncounterTab.timeline || tab.tab == EncounterTab.overview;

    final body = StreamBuilder<List<ClinicalPlan>>(
      stream: _plansStream,
      builder: (context, plansSnap) => StreamBuilder<List<ClinicalAction>>(
        stream: _actionsStream,
        builder: (context, actionsSnap) =>
            StreamBuilder<List<MedicationAdministrationRecord>>(
              stream: _marStream,
              builder: (context, marSnap) => Obx(() {
                // The timeline is built from the session's vitals, which no
                // stream above carries; read them so it follows them.
                session.selectedEncounterVitals.length;
                final plans = plansSnap.data ?? const <ClinicalPlan>[];
                final actions = actionsSnap.data ?? const <ClinicalAction>[];
                return buildEncounterChartTab(
                  tab,
                  EncounterChartTabData(
                    encounter: encounter,
                    patient: patient,
                    canEdit: widget.canEdit,
                    patientCtrl: patientCtrl,
                    authCtrl: authCtrl,
                    plans: plansSnap.hasData ? plans : null,
                    actions: actionsSnap.hasData ? actions : null,
                    ordersError: actionsSnap.error ?? plansSnap.error,
                    timelineEvents: readsTimeline
                        ? buildEncounterTimelineEvents(
                            context,
                            encounter,
                            patient,
                            surgeryCtrl,
                            patientCtrl,
                            actions,
                            plans,
                            marSnap.data ?? const [],
                          )
                        : const [],
                    modules: patientCtrl.modulesFor(encounter, patient),
                    draftWorkspace: session.draftWorkspace(encounter.id),
                    labResults: _labResultsStream,
                    timelineLabResults: _timelineLabResultsStream,
                    standingChecks: _standingChecksStream,
                    session: _boundSession,
                    onGoToTab: _goToTab,
                  ),
                );
              }),
            ),
      ),
    );

    return ColoredBox(
      color: context.colors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelHeader(encounterId: encounter.id, tab: tab),
          // Keyed by tab: a different tab is a different page, and its
          // State must not inherit the last one's.
          Expanded(
            child: KeyedSubtree(key: ValueKey(tab), child: body),
          ),
        ],
      ),
    );
  }
}

/// The panel's title, which is also where it switches to another tab, and
/// its close button.
class _PanelHeader extends StatelessWidget {
  final String encounterId;
  final ChartTab tab;

  const _PanelHeader({required this.encounterId, required this.tab});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: EncounterPanelMenu(
                encounterId: encounterId,
                current: tab,
                builder: (context, toggle) => TextButton(
                  key: const ValueKey('encounter-panel-switch'),
                  onPressed: toggle,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        tab.icon,
                        size: AppDimensions.iconMd,
                        color: colors.accent,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(tab.label, style: context.text.cardTitle),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Icon(
                        LucideIcons.chevronDown,
                        size: AppDimensions.iconSm,
                        color: colors.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('encounter-panel-close'),
            icon: const Icon(LucideIcons.x, size: AppDimensions.iconMd),
            tooltip: 'Close ${tab.label}',
            onPressed: () => openEncounterPanel(context, encounterId, null),
          ),
        ],
      ),
    );
  }
}

/// A menu of [encounterPanelTabs] that opens the one picked in the board's
/// panel. [builder] draws what opens it, given the call that does: the
/// boards put a button in their app bar, the panel uses its own title.
class EncounterPanelMenu extends StatelessWidget {
  final String encounterId;

  /// The tab already open, marked in the menu; null when none is.
  final ChartTab? current;

  final Widget Function(BuildContext context, VoidCallback toggle) builder;

  const EncounterPanelMenu({
    super.key,
    required this.encounterId,
    required this.builder,
    this.current,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MenuAnchor(
      menuChildren: [
        for (final t in encounterPanelTabs)
          MenuItemButton(
            key: ValueKey('encounter-panel-menu-${t.slug}'),
            leadingIcon: Icon(
              t.icon,
              size: AppDimensions.iconSm,
              color: t == current ? colors.accent : colors.textMuted,
            ),
            onPressed: () => openEncounterPanel(context, encounterId, t),
            child: Text(
              t.label,
              style: t == current
                  ? context.text.body.copyWith(color: colors.accent)
                  : context.text.body,
            ),
          ),
      ],
      builder: (context, controller, _) => builder(
        context,
        () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
