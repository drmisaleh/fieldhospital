import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_module_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/consulting_teams.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/er_board.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/diagnosis_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/diagnosis_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_burns_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_mhpss_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_fast_disposition_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_maternity_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_stat_orders_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_trauma_section.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';
import 'package:icrc_fieldhospital/ui/widgets/edit_triage_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/patient_session_controller.dart';
import '../widgets/encounter/closed_encounter_banner.dart';
import '../widgets/encounter/encounter_chart_panel.dart';
import '../widgets/encounter/notes/encounter_draft_panel.dart';
import '../widgets/encounter/notes/encounter_note_row.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../../../widgets/edit_allergies_dialog.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/services/shared_stream.dart';
import '../widgets/embedded_clinical_note_composer.dart';
import '../../../design_system/design_system.dart';
import '../widgets/checkpoint_forms/encounter_checkpoint_forms_card.dart';
import '../widgets/consents/encounter_consents_card.dart';
import '../widgets/open_follow_ups_card.dart';
import '../widgets/encounter/encounter_attending_line.dart';
import '../../workspace/widgets/workspace_back.dart';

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
      _plansStream = db.getPlansForEncounterStream(targetId);
      _actionsStream = db.getActionsForEncounterStream(targetId);
      final encounterId = targetId;
      _labResultsStream = SharedReplayStream(
        () => db.getLabResultsForEncounterStream(encounterId),
      ).stream;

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

  /// The time-in-ER pill: ErBoard's bands, as the board's cards show them.
  String _formatElapsedTime(ClinicalService encounter) =>
      ErBoard.formatStay(ErBoard.stay(encounter, DateTime.now()));

  Color _getElapsedColor(ClinicalService encounter) {
    final colors = context.colors;
    return switch (ErBoard.stayBand(ErBoard.stay(encounter, DateTime.now()))) {
      ErStayBand.overLimit => colors.danger,
      ErStayBand.long => colors.warning,
      ErStayBand.short => colors.success,
    };
  }

  Color _getTriageColor(ErTriageLevel? level) {
    switch (level) {
      case ErTriageLevel.immediate:
        return const Color(0xFFDC2626); // Red
      case ErTriageLevel.urgent:
        return const Color(0xFFEA580C); // Yellow/Amber
      case ErTriageLevel.nonUrgent:
        return const Color(0xFF10B981); // Green
      case ErTriageLevel.expectant:
        return const Color(0xFF2563EB); // Blue
      case ErTriageLevel.deceased:
        return const Color(0xFF334155); // Black
      case null:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
          backgroundColor: isDark
              ? const Color(0xFF0F172A)
              : const Color(0xFFF8FAFC),
          appBar: AppBar(
            title: const Text('ER Encounter Record'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.goBack(fallback: '/dashboard'),
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }

      final activePatient = patient;
      final activeModules = patientCtrl.modulesFor(encounter, activePatient);
      // A closed visit is read-only whoever is looking (isClosed); the
      // database refuses what gets past this.
      final canEdit = mayEditEncounter && !encounter.isClosed;

      final triageColor = _getTriageColor(encounter.triageLevel);
      final elapsed = _formatElapsedTime(encounter);
      final elapsedColor = _getElapsedColor(encounter);

      final panel = widget.panel;

      final scaffold = Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFF1F5F9),
        appBar: _buildErAppBar(
          context,
          encounter: encounter,
          patient: activePatient,
          triageColor: triageColor,
          elapsed: elapsed,
          elapsedColor: elapsedColor,
          isDark: isDark,
          canEdit: canEdit,
        ),
        body: StreamBuilder<List<ClinicalPlan>>(
          stream: _plansStream,
          builder: (context, plansSnap) {
            final plans = plansSnap.data ?? const [];

            return StreamBuilder<List<ClinicalAction>>(
              stream: _actionsStream,
              builder: (context, actionsSnap) {
                final actions = actionsSnap.data ?? const [];

                return Column(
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
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    EncounterAttendingLine(encounter: encounter),
                                    const SizedBox(height: AppSpacing.md),
                                    PatientOpenFollowUps(
                                      encounter: encounter,
                                      patient: activePatient,
                                      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                                    ),
                                    EncounterCheckpointForms(
                                      encounter: encounter,
                                      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                                    ),
                                    EncounterConsents(
                                      encounter: encounter,
                                      patient: activePatient,
                                      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                                    ),
                                    _buildBedsideVitalsCard(
                                      context,
                                      encounter,
                                      isDark,
                                    ),
                                    const SizedBox(height: 16),
                                    _buildGeneralAssessmentCard(
                                      context,
                                      encounter,
                                      activePatient,
                                      isDark,
                                      canEdit,
                                    ),
                                    const SizedBox(height: 16),
                                    _buildRecentNotes(encounter),
                                    const SizedBox(height: 16),
                                    ..._buildSpecialtySections(
                                      encounter,
                                      activePatient,
                                      activeModules,
                                      canEdit,
                                    ),
                                    const SizedBox(height: 16),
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
                              padding: const EdgeInsets.all(16),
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
                                          EncounterAttendingLine(encounter: encounter),
                                          const SizedBox(height: AppSpacing.md),
                                          PatientOpenFollowUps(
                                            encounter: encounter,
                                            patient: activePatient,
                                            margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                                          ),
                                          EncounterCheckpointForms(
                                            encounter: encounter,
                                            margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                                          ),
                                          EncounterConsents(
                                            encounter: encounter,
                                            patient: activePatient,
                                            margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                                          ),
                                          _buildBedsideVitalsCard(
                                            context,
                                            encounter,
                                            isDark,
                                          ),
                                          const SizedBox(height: 16),
                                          _buildGeneralAssessmentCard(
                                            context,
                                            encounter,
                                            activePatient,
                                            isDark,
                                            canEdit,
                                          ),
                                          const SizedBox(height: 16),
                                          _buildRecentNotes(encounter),
                                          const SizedBox(height: 16),
                                          ..._buildSpecialtySections(
                                            encounter,
                                            activePatient,
                                            activeModules,
                                            canEdit,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 16),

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
                );
              },
            );
          },
        ),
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

  PreferredSizeWidget _buildErAppBar(
    BuildContext context, {
    required ClinicalService encounter,
    required Patient patient,
    required Color triageColor,
    required String elapsed,
    required Color elapsedColor,
    required bool isDark,
    required bool canEdit,
  }) {
    return AppBar(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      elevation: 1,
      leading: IconButton(
        icon: const Icon(LucideIcons.arrowLeft),
        onPressed: () => context.goBack(fallback: '/dashboard'),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          // Patient Identity Badge
          CircleAvatar(
            radius: 18,
            backgroundColor: const Color(0xFFDC2626).withValues(alpha: 0.15),
            child: Text(
              patient.name.isNotEmpty ? patient.name[0].toUpperCase() : '?',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFFDC2626),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    patient.name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${patient.age}y / ${patient.gender}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  if (patient.bloodGroup != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        patient.bloodGroup!,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Row(
                children: [
                  Text(
                    'MRN: ${patient.id.length > 8 ? patient.id.substring(0, 8) : patient.id}',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                  // Before anything is given: the allergy record, tapped to
                  // review it, as on the clinic sheet and the full chart.
                  const SizedBox(width: AppSpacing.sm),
                  AllergyBannerChip(
                    key: const Key('er-allergy-chip'),
                    patient: patient,
                    compact: true,
                    onTap: canEdit
                        ? () => showEditAllergiesDialog(
                            context,
                            patient,
                            encounter: encounter,
                          )
                        : null,
                  ),
                  if (encounter.casualtyTag != null &&
                      encounter.casualtyTag!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'TAG: ${encounter.casualtyTag}',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(width: 16),

          // Triage Pill (Interactive)
          InkWell(
            onTap: canEdit
                ? () => showEditTriageDialog(context, encounter)
                : null,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: triageColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: triageColor, width: 1.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    encounter.triageLevel?.icon ?? LucideIcons.circleDot,
                    size: 13,
                    color: triageColor,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    encounter.triageLevel?.displayName ?? 'Untriaged',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: triageColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),

          // ER Stay Timer Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: elapsedColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: elapsedColor.withValues(alpha: 0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.clock, size: 13, color: elapsedColor),
                const SizedBox(width: 5),
                Text(
                  'ER: $elapsed',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: elapsedColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // The modules on this visit, and the controls that change them
          EncounterModuleBar(
            encounter: encounter,
            patient: patient,
            canEdit: canEdit,
            leading: [ConsultingTeams(encounter: encounter)],
            onOpen: (m) => openEncounterPanel(
              context,
              encounter.id,
              ChartTab.forModule(m),
            ),
          ),
        ],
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
            icon: const Icon(LucideIcons.panelRight, size: AppDimensions.iconXs),
            label: const Text('Chart'),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        // View Full Chart Escape Hatch Button
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: ElevatedButton.icon(
            key: const ValueKey('er-view-full-chart-btn'),
            onPressed: () {
              context.go('${AppLinks.encounter(encounter.id)}?view=full');
            },
            icon: const Icon(LucideIcons.fileSpreadsheet, size: 14),
            label: const Text('View Inpatient Chart'),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFE2E8F0),
              foregroundColor: isDark ? Colors.white : Colors.black87,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBedsideVitalsCard(
    BuildContext context,
    ClinicalService encounter,
    bool isDark,
  ) {
    final vitals = PatientScope.sessionOrFocused(
      context,
    ).selectedEncounterVitals;
    final latestVital = vitals.isNotEmpty ? vitals.first : null;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(
                      LucideIcons.activity,
                      size: 18,
                      color: AppTheme.action,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Bedside Vitals',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  // A closed visit takes no new vitals.
                  onPressed: encounter.isClosed
                      ? null
                      : () => context.push(
                            AppLinks.encounterVitals(encounter.id),
                          ),
                  icon: const Icon(LucideIcons.plus, size: 14),
                  label: const Text('Record Vitals'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.action,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    textStyle: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (latestVital == null)
              Container(
                padding: const EdgeInsets.all(16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      LucideIcons.alertCircle,
                      size: 16,
                      color: Colors.orange.shade700,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'No vitals logged yet for this ER visit',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              )
            else
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  _vitalBadge(
                    'BP',
                    latestVital.bloodPressure ?? '--/--',
                    'mmHg',
                    LucideIcons.gauge,
                  ),
                  _vitalBadge(
                    'HR',
                    latestVital.heartRate != null
                        ? '${latestVital.heartRate}'
                        : '--',
                    'bpm',
                    LucideIcons.heartPulse,
                  ),
                  _vitalBadge(
                    'SpO2',
                    latestVital.spo2 != null ? '${latestVital.spo2}' : '--',
                    '%',
                    LucideIcons.wind,
                  ),
                  _vitalBadge(
                    'RR',
                    latestVital.respiratoryRate != null
                        ? '${latestVital.respiratoryRate}'
                        : '--',
                    '/min',
                    LucideIcons.activity,
                  ),
                  _vitalBadge(
                    'Temp',
                    latestVital.temperature != null
                        ? '${latestVital.temperature}°'
                        : '--',
                    '°C',
                    LucideIcons.thermometer,
                  ),
                  _vitalBadge(
                    'Pain',
                    latestVital.painLevel != null
                        ? '${latestVital.painLevel}/10'
                        : '--',
                    '',
                    LucideIcons.frown,
                  ),
                  if (latestVital.bloodGlucoseLevel != null)
                    _vitalBadge(
                      'Glucose',
                      '${latestVital.bloodGlucoseLevel}',
                      'mg/dL',
                      LucideIcons.testTube,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _vitalBadge(String label, String value, String unit, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.action.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: AppTheme.action.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.action),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
              Text(
                '$value $unit'.trim(),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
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
  /// the assessment written here. The assessment's own draft is in the
  /// composer above, so it is not listed twice.
  Widget _buildRecentNotes(ClinicalService encounter) => EncounterRecentNotes(
    encounterId: encounter.id,
    exclude: (n) =>
        n.type == ClinicalEntryType.initialAssessment &&
        n.status == ClinicalNoteStatus.draft,
    onOpenNotes: () => openEncounterPanel(
      context,
      encounter.id,
      const ChartTab(EncounterTab.notes),
    ),
  );

  Widget _buildGeneralAssessmentCard(
    BuildContext context,
    ClinicalService encounter,
    Patient patient,
    bool isDark,
    bool canEdit,
  ) {
    final diagCtrl = Get.isRegistered<DiagnosisController>()
        ? Get.find<DiagnosisController>()
        : null;
    final diagnoses = diagCtrl?.activeDiagnoses ?? const [];

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(
                      LucideIcons.stethoscope,
                      size: 18,
                      color: Color(0xFF10B981),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Emergency Clinical Assessment',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Diagnoses Row
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Text(
                  'Diagnoses: ',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                Expanded(
                  child: diagnoses.isEmpty
                      ? Text(
                          'No diagnosis logged yet',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade500,
                          ),
                        )
                      : Wrap(
                          spacing: 6,
                          children: diagnoses.map((d) {
                            return Chip(
                              label: Text(
                                d.diagnosisName,
                                style: const TextStyle(fontSize: 11),
                              ),
                              visualDensity: VisualDensity.compact,
                            );
                          }).toList(),
                        ),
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
                    icon: const Icon(LucideIcons.plus, size: 14),
                    label: const Text('Add Dx'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // The initial assessment itself: the same composer as the notes
            // tab, editing this encounter's open draft. Chief complaint, HPI
            // and impression are its sections; the examination is its
            // structured body. It checkpoints as they type and is signed
            // here, so nothing is saved as a titled dump of free text.
            EmbeddedClinicalNoteComposer(
              key: ValueKey('er-assessment-${encounter.id}'),
              patientId: patient.id,
              encounterId: encounter.id,
              type: ClinicalEntryType.initialAssessment,
              canEdit: canEdit,
              visitClosed: encounter.isClosed,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSpecialtySections(
    ClinicalService encounter,
    Patient patient,
    List<ClinicalModule> modules,
    bool canEdit,
  ) {
    final widgets = <Widget>[];

    if (modules.contains(ClinicalModule.trauma)) {
      widgets.add(
        ErTraumaSection(
          encounter: encounter,
          patient: patient,
          canEdit: canEdit,
        ),
      );
      widgets.add(const SizedBox(height: 16));
    }

    if (modules.contains(ClinicalModule.burns)) {
      widgets.add(
        ErBurnsSection(
          encounter: encounter,
          patient: patient,
          canEdit: canEdit,
        ),
      );
      widgets.add(const SizedBox(height: 16));
    }

    if (modules.contains(ClinicalModule.mhpss)) {
      widgets.add(
        ErMhpssSection(
          encounter: encounter,
          patient: patient,
          canEdit: canEdit,
        ),
      );
      widgets.add(const SizedBox(height: 16));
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
      widgets.add(const SizedBox(height: 16));
    }

    return widgets;
  }
}
