import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/diagnosis_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/diagnosis_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_burns_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_mhpss_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_fast_disposition_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_maternity_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_stat_orders_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_complaints_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_assessment_choice.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_trauma_section.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/patient_session_controller.dart';
import '../widgets/encounter/closed_encounter_banner.dart';
import '../widgets/encounter/encounter_chart_panel.dart';
import '../widgets/encounter/notes/encounter_draft_panel.dart';
import '../widgets/encounter/notes/encounter_note_row.dart';
import '../widgets/er/er_visit_header.dart';
import '../widgets/encounter/encounter_detail_shared.dart';
import '../widgets/encounter/encounter_hero_header.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/services/shared_stream.dart';
import '../widgets/embedded_clinical_note_composer.dart';
import '../../../design_system/design_system.dart';
import '../widgets/checkpoint_forms/encounter_checkpoint_forms_card.dart';
import '../widgets/consents/encounter_consents_card.dart';
import '../widgets/open_follow_ups_card.dart';
import '../widgets/encounter/encounter_attending_line.dart';
import '../../workspace/widgets/workspace_back.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// ER Action Canvas: The dedicated, rapid-action encounter workstation for
/// Emergency Department visits. Replaces the monolithic multi-day inpatient
/// chart with an agile, high-acuity resuscitation and ordering environment.
class ErEncounterView extends StatefulWidget {
  final String? encounterId;
  final ClinicalService? staticEncounter;
  final Patient? staticPatient;

  /// The chart tab open beside the board, from the location; null for the
  /// board alone.
  final ChartTab? panel;

  const ErEncounterView({
    super.key,
    this.encounterId,
    this.panel,
    this.staticEncounter,
    this.staticPatient,
  });

  @override
  State<ErEncounterView> createState() => _ErEncounterViewState();
}

class _ErEncounterViewState extends State<ErEncounterView> {
  /// The encounter whose streams are bound, and the session they were bound
  /// into.
  ///
  /// The session matters as much as the encounter. A chart opened straight on
  /// an encounter does not know its patient yet, so there is no PatientScope
  /// above it and the first bind goes to whichever chart is focused. The scope
  /// appears once the encounter list resolves the patient — and guarding on
  /// the encounter id alone meant that rebuild returned early, leaving the
  /// notes bound to one session while the tab read another. The tab showed
  /// nothing until a different encounter was opened.
  String? _boundEncounterId;
  PatientSessionController? _boundSession;
  Stream<List<ClinicalPlan>>? _plansStream;
  Stream<List<ClinicalAction>>? _actionsStream;

  /// The visit's lab results, for the order tracker's values and flags.
  /// Shared: the tracker is built once in either layout, and crossing the
  /// breakpoint listens again.
  Stream<List<LabResult>>? _labResultsStream;

  Timer? _clockTimer;

  /// The assessment the clinician picked for a visit before writing it
  /// (ErAssessmentKind), by encounter id. Once written, the note decides.
  final Map<String, ErAssessmentKind> _chosenAssessment = {};

  // Selected section to highlight/scroll or view

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _checkAndBindStreams();
  }

  @override
  void didUpdateWidget(covariant ErEncounterView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounterId != widget.encounterId ||
        oldWidget.staticEncounter?.id != widget.staticEncounter?.id) {
      _checkAndBindStreams();
    }
  }

  void _checkAndBindStreams() {
    final routerState = GoRouterState.of(context);
    final routerExtra = routerState.extra as Map<String, dynamic>?;
    final pathEncId = routerState.pathParameters['encounterId'];
    final queryEncId = routerState.uri.queryParameters['encounterId'];
    final staticEnc =
        widget.staticEncounter ?? routerExtra?['encounter'] as ClinicalService?;
    final targetId =
        widget.encounterId ?? pathEncId ?? queryEncId ?? staticEnc?.id;

    final session = PatientScope.sessionOrFocused(context);

    if (targetId != null &&
        targetId.isNotEmpty &&
        (_boundEncounterId != targetId || !identical(_boundSession, session))) {
      _boundEncounterId = targetId;
      _boundSession = session;

      final db = Get.find<DatabaseService>();
      _plansStream = LiveFeeds.stream('Plans', () => db.getPlansForEncounterStream(targetId));
      _actionsStream = LiveFeeds.stream('Orders', () => db.getActionsForEncounterStream(targetId));
      final encounterId = targetId;
      _labResultsStream = LiveFeeds.stream('Lab results', () => SharedReplayStream(
        () => db.getLabResultsForEncounterStream(encounterId),
      ).stream);

      session.bindEncounterVitals(targetId);
      session.bindEncounterClinicalEntries(targetId);
      session.bindEncounterCheckpointResponses(targetId);
      session.bindEncounterConsents(targetId);
      // Created here, outside any Obx, so the build only looks it up: the
      // Notes panel writes in it, and the host below shows it when floated.
      session.draftWorkspace(targetId);

      final dashCtrl = Get.isRegistered<DashboardController>()
          ? Get.find<DashboardController>()
          : Get.put(DashboardController(), permanent: true);
      dashCtrl.requireEncounter(targetId);
      final foundEnc =
          dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == targetId) ??
          staticEnc;
      final targetPatientId =
          foundEnc?.patientId ??
          widget.staticPatient?.id ??
          (routerExtra?['patient'] as Patient?)?.id ??
          PatientScope.sessionOrFocused(context).selectedPatient.value?.id;

      if (targetPatientId != null && targetPatientId.isNotEmpty) {
        final diagCtrl = Get.isRegistered<DiagnosisController>()
            ? Get.find<DiagnosisController>()
            : Get.put(DiagnosisController());
        diagCtrl.initEncounter(targetId, targetPatientId);
        // The STAT doses ordered here, and whether each has been given.
        session.medications.bindEncounter(
          patientId: targetPatientId,
          encounterId: targetId,
        );
      }
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final mayEditEncounter = authCtrl.can(AppPermissions.editEncounter);

    final routerState = GoRouterState.of(context);
    final routerExtra = routerState.extra as Map<String, dynamic>?;
    final pathEncId = routerState.pathParameters['encounterId'];
    final queryEncId = routerState.uri.queryParameters['encounterId'];
    final staticEnc =
        widget.staticEncounter ?? routerExtra?['encounter'] as ClinicalService?;
    final targetId =
        widget.encounterId ?? pathEncId ?? queryEncId ?? staticEnc?.id;

    return Obx(() {
      final encounter =
          (targetId != null
              ? dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == targetId)
              : null) ??
          staticEnc;

      final targetPatientId =
          encounter?.patientId ??
          widget.staticPatient?.id ??
          (routerExtra?['patient'] as Patient?)?.id;

      Patient? patient;
      if (targetPatientId != null) {
        patient = patientCtrl.patients.firstWhereOrNull(
          (p) => p.id == targetPatientId,
        );
      }
      patient ??= widget.staticPatient ?? routerExtra?['patient'] as Patient?;

      if (encounter == null || patient == null) {
        return Scaffold(
          backgroundColor: context.colors.background,
          appBar: AppBar(
            title: const Text('ER Encounter Record'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.goBack(fallback: '/dashboard'),
            ),
          ),
          body: const AppLoadingState(),
        );
      }

      final activePatient = patient;
      final activeModules = patientCtrl.modulesFor(encounter, activePatient);
      // A closed visit is read-only whoever is looking (isClosed); the
      // database refuses what gets past this.
      final canEdit = mayEditEncounter && !encounter.isClosed;

      final panel = widget.panel;

      // The orders feed the header (what is in force on the patient's care)
      // as well as the board, so both are read once, above the Scaffold.
      final scaffold = StreamBuilder<List<ClinicalPlan>>(
        stream: _plansStream,
        builder: (context, plansSnap) {
          final plans = plansSnap.data ?? const [];

          return StreamBuilder<List<ClinicalAction>>(
            stream: _actionsStream,
            builder: (context, actionsSnap) {
              final actions = actionsSnap.data ?? const [];

              return Scaffold(
                backgroundColor: context.colors.background,
                appBar: _buildErAppBar(
                  context,
                  encounter: encounter,
                  patient: activePatient,
                  actions: actions,
                  canEdit: canEdit,
                ),
                body: Column(
                  children: [
                    if (encounter.isClosed)
                      ClosedEncounterBanner(encounter: encounter),
                    Expanded(
                      child: EncounterPanelLayout(
                        panel: panel == null
                            ? null
                            : EncounterChartPanel(
                                encounter: encounter,
                                patient: activePatient,
                                tab: panel,
                                canEdit: canEdit,
                              ),
                        board: LayoutBuilder(
                          builder: (context, constraints) {
                            final isWide =
                                constraints.maxWidth >= AppBreakpoints.split;

                            if (!isWide) {
                              // Stacked for narrow/mobile
                              return SingleChildScrollView(
                                padding: const EdgeInsets.all(AppSpacing.lg),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    EncounterAttendingLine(
                                      encounter: encounter,
                                    ),
                                    const SizedBox(height: AppSpacing.md),
                                    ErComplaintsCard(
                                      encounter: encounter,
                                      patient: activePatient,
                                      canEdit: canEdit,
                                    ),
                                    const SizedBox(height: AppSpacing.lg),
                                    PatientOpenFollowUps(
                                      encounter: encounter,
                                      patient: activePatient,
                                      margin: const EdgeInsets.only(
                                        bottom: AppSpacing.lg,
                                      ),
                                    ),
                                    EncounterCheckpointForms(
                                      encounter: encounter,
                                      margin: const EdgeInsets.only(
                                        bottom: AppSpacing.lg,
                                      ),
                                    ),
                                    EncounterConsents(
                                      encounter: encounter,
                                      patient: activePatient,
                                      margin: const EdgeInsets.only(
                                        bottom: AppSpacing.lg,
                                      ),
                                    ),
                                    _buildBedsideVitalsCard(context, encounter),
                                    const SizedBox(height: AppSpacing.lg),
                                    _buildGeneralAssessmentCard(
                                      context,
                                      encounter,
                                      activePatient,
                                      activeModules,
                                      canEdit,
                                    ),
                                    const SizedBox(height: AppSpacing.lg),
                                    _buildRecentNotes(encounter, activeModules),
                                    const SizedBox(height: AppSpacing.lg),
                                    ..._buildSpecialtySections(
                                      encounter,
                                      activePatient,
                                      activeModules,
                                      canEdit,
                                      actions,
                                    ),
                                    const SizedBox(height: AppSpacing.lg),
                                    _buildOrdersPanel(
                                      encounter,
                                      activePatient,
                                      actions,
                                      plans,
                                      canEdit,
                                    ),
                                  ],
                                ),
                              );
                            }

                            // Split 2-Column Action Station
                            return Padding(
                              padding: const EdgeInsets.all(AppSpacing.lg),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Left Column: Vitals + Clinical Assessment + Specialty Cards
                                  Expanded(
                                    flex: 7,
                                    child: SingleChildScrollView(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          EncounterAttendingLine(
                                            encounter: encounter,
                                          ),
                                          const SizedBox(height: AppSpacing.md),
                                          ErComplaintsCard(
                                            encounter: encounter,
                                            patient: activePatient,
                                            canEdit: canEdit,
                                          ),
                                          const SizedBox(height: AppSpacing.lg),
                                          PatientOpenFollowUps(
                                            encounter: encounter,
                                            patient: activePatient,
                                            margin: const EdgeInsets.only(
                                              bottom: AppSpacing.lg,
                                            ),
                                          ),
                                          EncounterCheckpointForms(
                                            encounter: encounter,
                                            margin: const EdgeInsets.only(
                                              bottom: AppSpacing.lg,
                                            ),
                                          ),
                                          EncounterConsents(
                                            encounter: encounter,
                                            patient: activePatient,
                                            margin: const EdgeInsets.only(
                                              bottom: AppSpacing.lg,
                                            ),
                                          ),
                                          _buildBedsideVitalsCard(
                                            context,
                                            encounter,
                                          ),
                                          const SizedBox(height: AppSpacing.lg),
                                          _buildGeneralAssessmentCard(
                                            context,
                                            encounter,
                                            activePatient,
                                            activeModules,
                                            canEdit,
                                          ),
                                          const SizedBox(height: AppSpacing.lg),
                                          _buildRecentNotes(
                                            encounter,
                                            activeModules,
                                          ),
                                          const SizedBox(height: AppSpacing.lg),
                                          ..._buildSpecialtySections(
                                            encounter,
                                            activePatient,
                                            activeModules,
                                            canEdit,
                                            actions,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.lg),

                                  // Right Column: STAT Orders + Live Order Tracker
                                  Expanded(
                                    flex: 5,
                                    child: SingleChildScrollView(
                                      child: _buildOrdersPanel(
                                        encounter,
                                        activePatient,
                                        actions,
                                        plans,
                                        canEdit,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),

                    // Docked ER Fast Disposition Bar
                    ErFastDispositionBar(
                      encounter: encounter,
                      patient: activePatient,
                      canEdit: canEdit,
                    ),
                  ],
                ),
              );
            },
          );
        },
      );

      // A note started in the Notes panel can float over the board or pin
      // beside it, as it can over the full chart; docking it reopens Notes.
      return EncounterDraftHost(
        workspace: PatientScope.sessionOrFocused(
          context,
        ).draftWorkspace(encounter.id),
        canDock: true,
        onDock: () => openEncounterPanel(
          context,
          encounter.id,
          const ChartTab(EncounterTab.notes),
        ),
        child: scaffold,
      );
    });
  }

  /// The chart's header, as an admission's chart has it
  /// (EncounterAppBarTitle): the patient, their status and bed - and here
  /// how long they have been in the ER and any mass-casualty tag - then
  /// allergies, what is in force on their care, record numbers, triage and
  /// the modules.
  PreferredSizeWidget _buildErAppBar(
    BuildContext context, {
    required ClinicalService encounter,
    required Patient patient,
    required List<ClinicalAction> actions,
    required bool canEdit,
  }) {
    return AppBar(
      // As the full chart's: three rows of 8.5-14.5pt text, 62 at 100%.
      toolbarHeight: AppDimensions.forText(
        context,
        62,
        fontSize: AppTypography.caption.fontSize!,
        lines: 3,
      ),
      leading: IconButton(
        icon: const Icon(LucideIcons.arrowLeft),
        tooltip: 'Back',
        onPressed: () => context.goBack(fallback: '/dashboard'),
      ),
      titleSpacing: 0,
      centerTitle: false,
      elevation: 0,
      title: EncounterAppBarTitle(
        patient: patient,
        encounter: encounter,
        accentColor: encounterAccentColor(encounter),
        canEdit: canEdit,
        actions: actions,
        statusBadges: erVisitBadges(context, encounter, DateTime.now()),
        onOpenPatientProfile: () {
          PatientScope.sessionOrFocused(context).selectedPatient.value =
              patient;
          context.go(
            AppLinks.patient(patient.id, parentEncounterId: encounter.id),
          );
        },
      ),
      actions: [
        // The rest of the chart, one tab at a time beside the board.
        EncounterPanelMenu(
          encounterId: encounter.id,
          current: widget.panel,
          builder: (context, toggle) => OutlinedButton.icon(
            key: const ValueKey('er-chart-menu-btn'),
            onPressed: toggle,
            style: AppButtonStyles.dense(),
            icon: const Icon(
              LucideIcons.panelRight,
              size: AppDimensions.iconXs,
            ),
            label: const Text('Chart'),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
      ],
    );
  }

  Widget _buildBedsideVitalsCard(
    BuildContext context,
    ClinicalService encounter,
  ) {
    final colors = context.colors;
    // Newest first, as the vitals stream sorts them.
    final vitals = PatientScope.sessionOrFocused(
      context,
    ).selectedEncounterVitals;
    final latestVital = vitals.isNotEmpty ? vitals.first : null;

    return AppCard(
      key: const Key('er-bedside-vitals'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: 'Bedside Vitals',
            icon: LucideIcons.activity,
            trailing: FilledButton.icon(
              // A closed visit takes no new vitals.
              onPressed: encounter.isClosed
                  ? null
                  : () => context.push(AppLinks.encounterVitals(encounter.id)),
              style: AppButtonStyles.dense(),
              icon: const Icon(LucideIcons.plus, size: AppDimensions.iconXs),
              label: const Text('Record Vitals'),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (latestVital == null)
            Row(
              children: [
                Icon(
                  LucideIcons.alertCircle,
                  size: AppDimensions.iconSm,
                  color: colors.warningStrong,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'No vitals logged yet for this ER visit',
                    style: context.text.bodySmall,
                  ),
                ),
              ],
            )
          else
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              children: [
                _vitalBadge(
                  context,
                  'BP',
                  latestVital.bloodPressure ?? '--/--',
                  'mmHg',
                  LucideIcons.gauge,
                ),
                _vitalBadge(
                  context,
                  'HR',
                  latestVital.heartRate != null
                      ? '${latestVital.heartRate}'
                      : '--',
                  'bpm',
                  LucideIcons.heartPulse,
                ),
                _vitalBadge(
                  context,
                  'SpO2',
                  latestVital.spo2 != null ? '${latestVital.spo2}' : '--',
                  '%',
                  LucideIcons.wind,
                ),
                _vitalBadge(
                  context,
                  'RR',
                  latestVital.respiratoryRate != null
                      ? '${latestVital.respiratoryRate}'
                      : '--',
                  '/min',
                  LucideIcons.activity,
                ),
                // The unit says degrees: the value used to as well, and
                // read "37.2° °C".
                _vitalBadge(
                  context,
                  'Temp',
                  latestVital.temperature != null
                      ? '${latestVital.temperature}'
                      : '--',
                  '°C',
                  LucideIcons.thermometer,
                ),
                _vitalBadge(
                  context,
                  'Pain',
                  latestVital.painLevel != null
                      ? '${latestVital.painLevel}/10'
                      : '--',
                  '',
                  LucideIcons.frown,
                ),
                if (latestVital.bloodGlucoseLevel != null)
                  _vitalBadge(
                    context,
                    'Glucose',
                    '${latestVital.bloodGlucoseLevel}',
                    'mg/dL',
                    LucideIcons.testTube,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// One reading: what it is above its value. Never cut short; the Wrap
  /// around it moves it to the next line instead.
  Widget _vitalBadge(
    BuildContext context,
    String label,
    String value,
    String unit,
    IconData icon,
  ) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smPlus,
        vertical: AppSpacing.xsPlus,
      ),
      decoration: BoxDecoration(
        color: colors.inset,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppDimensions.iconSm, color: colors.accent),
          const SizedBox(width: AppSpacing.xsPlus),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: context.text.caption),
              Text('$value $unit'.trim(), style: context.text.clinicalValue),
            ],
          ),
        ],
      ),
    );
  }

  /// The STAT order packs and the visit's orders, each with its result.
  Widget _buildOrdersPanel(
    ClinicalService encounter,
    Patient patient,
    List<ClinicalAction> actions,
    List<ClinicalPlan> plans,
    bool canEdit,
  ) => StreamBuilder<List<LabResult>>(
    stream: _labResultsStream,
    builder: (context, labs) => ErStatOrdersPanel(
      encounter: encounter,
      patient: patient,
      actions: actions,
      plans: plans,
      canEdit: canEdit,
      labResults: labs.data ?? const [],
    ),
  );

  /// The visit's other notes - the nurse's, a consult, an addendum - under
  /// the assessment written here. The draft the composer above is writing
  /// is not listed twice; a signed assessment is, to be read and added to.
  /// The assessment the ER writes for [encounter] (ErAssessmentKind): read
  /// inside an Obx, as it follows the visit's notes.
  ErAssessmentKind _assessmentFor(
    ClinicalService encounter,
    List<ClinicalModule> modules,
  ) => erAssessmentFor(
    entries: PatientScope.sessionOrFocused(
      context,
    ).selectedEncounterClinicalEntries,
    encounterId: encounter.id,
    traumaOnChart: modules.contains(ClinicalModule.trauma),
    chosen: _chosenAssessment[encounter.id],
  );

  Widget _buildRecentNotes(
    ClinicalService encounter,
    List<ClinicalModule> modules,
  ) => Obx(() {
    final kind = _assessmentFor(encounter, modules);
    return EncounterRecentNotes(
      encounterId: encounter.id,
      inPlaceType: kind.type,
      inPlaceTypeCode: kind.typeCode,
      onOpenNotes: () => openEncounterPanel(
        context,
        encounter.id,
        const ChartTab(EncounterTab.notes),
      ),
    );
  });

  Widget _buildGeneralAssessmentCard(
    BuildContext context,
    ClinicalService encounter,
    Patient patient,
    List<ClinicalModule> modules,
    bool canEdit,
  ) {
    final colors = context.colors;
    final diagCtrl = Get.isRegistered<DiagnosisController>()
        ? Get.find<DiagnosisController>()
        : null;
    // This encounter's, never the last chart's while this one's load: one
    // controller serves every chart.
    final diagnoses = diagCtrl
            ?.diagnosesOf(encounter.id)
            ?.where(DiagnosisController.isActive)
            .toList() ??
        const <DiagnosisModel>[];

    return AppCard(
      key: const Key('er-assessment'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'Emergency Clinical Assessment',
            icon: LucideIcons.stethoscope,
            tintTitle: false,
          ),
          const SizedBox(height: AppSpacing.smPlus),

          // Diagnoses stay beside the assessment, in a Wrap as the clinic
          // sheet has them: the assessment is where they are reasoned
          // about, the diagnosis record is where they are coded.
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Diagnoses: ', style: context.text.label),
              if (diagnoses.isEmpty)
                Text(
                  'No diagnosis logged yet',
                  style: context.text.bodySmall.copyWith(
                    color: colors.textFaint,
                  ),
                )
              else
                for (final d in diagnoses)
                  AppBadge(
                    label: d.diagnosisName,
                    color: colors.warningStrong,
                    icon: LucideIcons.activity,
                  ),
              if (canEdit)
                TextButton.icon(
                  onPressed: () {
                    DiagnosisFormDialog.show(
                      context,
                      patientId: patient.id,
                      encounterId: encounter.id,
                    );
                  },
                  style: AppButtonStyles.dense(),
                  icon: const Icon(
                    LucideIcons.plus,
                    size: AppDimensions.iconXs,
                  ),
                  label: const Text('Add Dx'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.smPlus),

          // The visit's assessment itself: the same composer as the notes
          // tab, editing this encounter's open draft. An injured patient's
          // is the trauma assessment (the Trauma module on the chart), with
          // the survey and the injuries as its structured body; anyone
          // else's the initial assessment, with the examination. Until
          // something is written either can be picked; after that the note
          // written decides, one per visit.
          Obx(() {
            final kind = _assessmentFor(encounter, modules);
            final written = erAssessmentWritten(
              PatientScope.sessionOrFocused(
                context,
              ).selectedEncounterClinicalEntries,
              encounter.id,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (written == null && canEdit) ...[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppTabBar<ErAssessmentKind>(
                      key: const Key('er-assessment-kind'),
                      fitContent: true,
                      items: [
                        for (final k in ErAssessmentKind.values)
                          AppTabItem(value: k, label: k.label),
                      ],
                      selectedValue: kind,
                      onSelected: (k) =>
                          setState(() => _chosenAssessment[encounter.id] = k),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ] else if (written != null) ...[
                  Text(
                    'Written as the ${kind.label.toLowerCase()}. The other '
                    'can still be written from Notes.',
                    style: context.text.caption,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                EmbeddedClinicalNoteComposer(
                  key: ValueKey('er-assessment-${encounter.id}-${kind.name}'),
                  patientId: patient.id,
                  encounterId: encounter.id,
                  type: kind.type,
                  typeCode: kind.typeCode,
                  canEdit: canEdit,
                  visitClosed: encounter.isClosed,
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  List<Widget> _buildSpecialtySections(
    ClinicalService encounter,
    Patient patient,
    List<ClinicalModule> modules,
    bool canEdit,
    List<ClinicalAction> actions,
  ) {
    final widgets = <Widget>[];

    if (modules.contains(ClinicalModule.trauma)) {
      widgets.add(
        ErTraumaSection(
          encounter: encounter,
          patient: patient,
          canEdit: canEdit,
          actions: actions,
        ),
      );
      widgets.add(const SizedBox(height: AppSpacing.lg));
    }

    if (modules.contains(ClinicalModule.burns)) {
      widgets.add(
        ErBurnsSection(
          encounter: encounter,
          patient: patient,
          canEdit: canEdit,
        ),
      );
      widgets.add(const SizedBox(height: AppSpacing.lg));
    }

    if (modules.contains(ClinicalModule.mhpss)) {
      widgets.add(
        ErMhpssSection(
          encounter: encounter,
          patient: patient,
          canEdit: canEdit,
        ),
      );
      widgets.add(const SizedBox(height: AppSpacing.lg));
    }

    if (modules.contains(ClinicalModule.maternity)) {
      widgets.add(
        ErMaternitySection(
          encounter: encounter,
          patient: patient,
          canEdit: canEdit,
          onOpenFullMaternity: () => openEncounterPanel(
            context,
            encounter.id,
            const ChartTab(EncounterTab.maternity),
          ),
        ),
      );
      widgets.add(const SizedBox(height: AppSpacing.lg));
    }

    return widgets;
  }
}
