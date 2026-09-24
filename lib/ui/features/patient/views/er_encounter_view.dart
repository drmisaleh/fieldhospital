import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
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

/// ER Action Canvas: The dedicated, rapid-action encounter workstation for
/// Emergency Department visits. Replaces the monolithic multi-day inpatient
/// chart with an agile, high-acuity resuscitation and ordering environment.
class ErEncounterView extends StatefulWidget {
  final String? encounterId;
  final ClinicalService? staticEncounter;
  final Patient? staticPatient;

  const ErEncounterView({
    super.key,
    this.encounterId,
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

  final TextEditingController _chiefComplaintCtrl = TextEditingController();
  final TextEditingController _acuteNotesCtrl = TextEditingController();
  bool _isSavingNotes = false;
  Timer? _clockTimer;

  // Selected section to highlight/scroll or view
  String _activeSection = 'General';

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

      PatientScope.sessionOrFocused(context).bindEncounterVitals(targetId);
      PatientScope.sessionOrFocused(
        context,
      ).bindEncounterClinicalEntries(targetId);

      final dashCtrl = Get.isRegistered<DashboardController>()
          ? Get.find<DashboardController>()
          : Get.put(DashboardController(), permanent: true);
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
      }
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _chiefComplaintCtrl.dispose();
    _acuteNotesCtrl.dispose();
    super.dispose();
  }

  String _formatElapsedTime(DateTime start) {
    final diff = DateTime.now().difference(start);
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m';
    }
    final hours = diff.inHours;
    final mins = diff.inMinutes % 60;
    return '${hours}h ${mins}m';
  }

  Color _getElapsedColor(DateTime start) {
    final diff = DateTime.now().difference(start);
    if (diff.inHours >= 4) return const Color(0xFFDC2626); // > 4 hours
    if (diff.inHours >= 2) return const Color(0xFFEA580C); // 2-4 hours
    return const Color(0xFF10B981); // < 2 hours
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

  Future<void> _saveAcuteNote(
    ClinicalService encounter,
    Patient patient,
  ) async {
    final text = _acuteNotesCtrl.text.trim();
    if (text.isEmpty) return;

    setState(() => _isSavingNotes = true);
    try {
      final patientCtrl = Get.find<PatientController>();
      final authCtrl = Get.find<AuthController>();

      final entry = ClinicalEntry(
        id: '',
        patientId: patient.id,
        encounterId: encounter.id,
        type: ClinicalEntryType.genericNote,
        authorId: authCtrl.user.value?.uid ?? '',
        authorName: authCtrl.user.value?.name ?? '',
        authorRole:
            authCtrl.user.value?.roleDisplayName ??
            authCtrl.user.value?.role ??
            'Emergency Clinician',
        createdAt: DateTime.now(),
        genericNote: GenericNoteData(
          title: _chiefComplaintCtrl.text.trim().isNotEmpty
              ? 'ER: ${_chiefComplaintCtrl.text.trim()}'
              : 'ER Acute Assessment Note',
          content: text,
          category: 'ER Assessment',
        ),
      );

      await patientCtrl.addClinicalEntry(entry);

      if (mounted) {
        _acuteNotesCtrl.clear();
        AppToast.snackbar(
          'Assessment Note Logged',
          'Clinical note recorded for ${patient.name}',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Note Error',
          'Could not save assessment: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingNotes = false);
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
    final canEdit = authCtrl.can(AppPermissions.editEncounter);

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
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/dashboard'),
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }

      final activePatient = patient;
      final activeModules = patientCtrl.modulesFor(encounter, activePatient);
      final addableModules = ClinicalModule.values
          .where(
            (m) =>
                m.definition.supportsService(ServiceType.er) &&
                m.definition.availableFor(activePatient) &&
                !activeModules.contains(m),
          )
          .toList();

      final triageColor = _getTriageColor(encounter.triageLevel);
      final elapsed = _formatElapsedTime(encounter.timestamp);
      final elapsedColor = _getElapsedColor(encounter.timestamp);

      return Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFF1F5F9),
        appBar: _buildErAppBar(
          context,
          encounter: encounter,
          patient: activePatient,
          activeModules: activeModules,
          addableModules: addableModules,
          triageColor: triageColor,
          elapsed: elapsed,
          elapsedColor: elapsedColor,
          isDark: isDark,
          canEdit: canEdit,
          patientCtrl: patientCtrl,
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
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth >= 960;

                          if (!isWide) {
                            // Stacked for narrow/mobile
                            return SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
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
                                  ..._buildSpecialtySections(
                                    encounter,
                                    activePatient,
                                    activeModules,
                                    canEdit,
                                  ),
                                  const SizedBox(height: 16),
                                  ErStatOrdersPanel(
                                    encounter: encounter,
                                    patient: activePatient,
                                    actions: actions,
                                    plans: plans,
                                    canEdit: canEdit,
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
                                    child: ErStatOrdersPanel(
                                      encounter: encounter,
                                      patient: activePatient,
                                      actions: actions,
                                      plans: plans,
                                      canEdit: canEdit,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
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
    });
  }

  PreferredSizeWidget _buildErAppBar(
    BuildContext context, {
    required ClinicalService encounter,
    required Patient patient,
    required List<ClinicalModule> activeModules,
    required List<ClinicalModule> addableModules,
    required Color triageColor,
    required String elapsed,
    required Color elapsedColor,
    required bool isDark,
    required bool canEdit,
    required PatientController patientCtrl,
  }) {
    return AppBar(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      elevation: 1,
      leading: IconButton(
        icon: const Icon(LucideIcons.arrowLeft),
        onPressed: () =>
            context.canPop() ? context.pop() : context.go('/dashboard'),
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

          // Active Module Chips
          Wrap(
            spacing: 6,
            children: [
              for (final m in activeModules)
                InputChip(
                  label: Text(
                    m.definition.displayName,
                    style: const TextStyle(fontSize: 11),
                  ),
                  avatar: Icon(m.definition.icon, size: 14),
                  selected: _activeSection == m.definition.displayName,
                  onSelected: (_) =>
                      setState(() => _activeSection = m.definition.displayName),
                  onDeleted: canEdit
                      ? () => patientCtrl.setEncounterModules(
                          encounter,
                          activeModules.where((other) => other != m).toList(),
                        )
                      : null,
                  visualDensity: VisualDensity.compact,
                ),
              if (addableModules.isNotEmpty && canEdit)
                PopupMenuButton<ClinicalModule>(
                  icon: const Icon(LucideIcons.plusCircle, size: 18),
                  tooltip: 'Add Specialty Module to ER Visit',
                  itemBuilder: (ctx) => addableModules.map((m) {
                    return PopupMenuItem(
                      value: m,
                      child: Row(
                        children: [
                          Icon(m.definition.icon, size: 16),
                          const SizedBox(width: 8),
                          Text(m.definition.displayName),
                        ],
                      ),
                    );
                  }).toList(),
                  onSelected: (m) => patientCtrl.setEncounterModules(
                    encounter,
                    [...activeModules, m],
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: [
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
                      color: Color(0xFF2563EB),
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
                  onPressed: () {
                    context.push(AppLinks.encounterVitals(encounter.id));
                  },
                  icon: const Icon(LucideIcons.plus, size: 14),
                  label: const Text('Record Vitals'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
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
        color: const Color(0xFF2563EB).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF2563EB).withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF2563EB)),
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
                if (canEdit)
                  ElevatedButton.icon(
                    onPressed: _isSavingNotes
                        ? null
                        : () => _saveAcuteNote(encounter, patient),
                    icon: _isSavingNotes
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(LucideIcons.save, size: 14),
                    label: const Text('Save Note'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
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

            // Chief Complaint Field
            TextFormField(
              controller: _chiefComplaintCtrl,
              enabled: canEdit,
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(
                labelText: 'Chief Complaint / Presenting Problem',
                hintText:
                    'e.g. Shrapnel wound right thigh, Severe acute dyspnea...',
                border: OutlineInputBorder(),
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Acute Notes Field
            TextFormField(
              controller: _acuteNotesCtrl,
              enabled: canEdit,
              maxLines: 3,
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(
                labelText:
                    'Emergency Physical Examination & Resuscitation Note',
                hintText:
                    'Record immediate exam findings, interventions given, responsiveness...',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
                contentPadding: EdgeInsets.all(10),
              ),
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
          onOpenFullMaternity: () {
            context.go('${AppLinks.encounter(encounter.id)}/maternity');
          },
        ),
      );
      widgets.add(const SizedBox(height: 16));
    }

    return widgets;
  }
}
