import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/diagnosis_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_disposition_scheduling_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_prescriptions_orders_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_soap_note_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_specialty_lens_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_vitals_intake_bar.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/patient_session_controller.dart';
import '../../../design_system/design_system.dart';
import '../widgets/checkpoint_forms/encounter_checkpoint_forms_card.dart';
import '../widgets/consents/encounter_consents_card.dart';
import '../widgets/open_follow_ups_card.dart';
import '../widgets/encounter/encounter_attending_line.dart';

/// OPD SOAP Canvas: The dedicated outpatient consultation workstation.
///
/// Replaces the monolithic multi-day inpatient chart for outpatient visits
/// (`encounter.type == ServiceType.opd`) with a streamlined single-page consultation sheet:
/// - Triage vitals intake bar with automatic BMI & urinalysis indicator
/// - Structured SOAP consultation documentation with ICD-10 integration
/// - Dynamic Specialty Lenses (Antenatal, Stoma Follow-up, Stump Revision, General)
/// - Outpatient prescriptions & POC/routine diagnostic ordering
/// - Follow-up interval scheduling & consultation sign-off
class OpdEncounterView extends StatefulWidget {
  final String? encounterId;
  final ClinicalService? staticEncounter;
  final Patient? staticPatient;

  const OpdEncounterView({
    super.key,
    this.encounterId,
    this.staticEncounter,
    this.staticPatient,
  });

  @override
  State<OpdEncounterView> createState() => _OpdEncounterViewState();
}

class _OpdEncounterViewState extends State<OpdEncounterView> {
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
  Stream<List<ClinicalAction>>? _actionsStream;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _checkAndBindStreams();
  }

  @override
  void didUpdateWidget(covariant OpdEncounterView oldWidget) {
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
      _actionsStream = db.getActionsForEncounterStream(targetId);

      session.bindEncounterVitals(targetId);
      session.bindEncounterClinicalEntries(targetId);
      session.bindEncounterCheckpointResponses(targetId);
      session.bindEncounterConsents(targetId);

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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final diagCtrl = Get.isRegistered<DiagnosisController>()
        ? Get.find<DiagnosisController>()
        : null;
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
            title: const Text('OPD Consultation Canvas'),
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
                m.definition.supportsService(ServiceType.opd) &&
                m.definition.availableFor(activePatient) &&
                !activeModules.contains(m),
          )
          .toList();

      final diagnoses = diagCtrl?.encounterDiagnoses.toList() ?? [];

      return Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFF8FAFC),
        appBar: _buildOpdAppBar(
          context,
          encounter: encounter,
          patient: activePatient,
          activeModules: activeModules,
          addableModules: addableModules,
          isDark: isDark,
          canEdit: canEdit,
          patientCtrl: patientCtrl,
        ),
        body: StreamBuilder<List<ClinicalAction>>(
          stream: _actionsStream,
          builder: (context, actionsSnap) {
            final actions = actionsSnap.data ?? const [];

            return Column(
              children: [
                // Triage Vitals Intake Bar at top
                OpdVitalsIntakeBar(
                  encounter: encounter,
                  patient: activePatient,
                  canEdit: canEdit,
                ),

                // Main Consultation Canvas: Left SOAP + Lens, Right Prescriptions & Orders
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
                              OpdSoapNoteSection(
                                encounter: encounter,
                                patient: activePatient,
                                diagnoses: diagnoses,
                                canEdit: canEdit,
                              ),
                              const SizedBox(height: 16),
                              OpdSpecialtyLensCard(
                                encounter: encounter,
                                patient: activePatient,
                                activeModules: activeModules,
                                canEdit: canEdit,
                              ),
                              const SizedBox(height: 16),
                              OpdPrescriptionsOrdersPanel(
                                encounter: encounter,
                                patient: activePatient,
                                actions: actions,
                                canEdit: canEdit,
                              ),
                            ],
                          ),
                        );
                      }

                      // Split 2-Column Desktop / Tablet Station
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Left Column: SOAP + Dynamic Specialty Lenses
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
                                    OpdSoapNoteSection(
                                      encounter: encounter,
                                      patient: activePatient,
                                      diagnoses: diagnoses,
                                      canEdit: canEdit,
                                    ),
                                    const SizedBox(height: 16),
                                    OpdSpecialtyLensCard(
                                      encounter: encounter,
                                      patient: activePatient,
                                      activeModules: activeModules,
                                      canEdit: canEdit,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),

                            // Right Column: Outpatient Prescriptions & Diagnostic Orders
                            Expanded(
                              flex: 5,
                              child: OpdPrescriptionsOrdersPanel(
                                encounter: encounter,
                                patient: activePatient,
                                actions: actions,
                                canEdit: canEdit,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                // Disposition & Sign-Off Bar at bottom
                OpdDispositionSchedulingBar(
                  encounter: encounter,
                  patient: activePatient,
                  onConsultationCompleted: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/dashboard');
                    }
                  },
                ),
              ],
            );
          },
        ),
      );
    });
  }

  PreferredSizeWidget _buildOpdAppBar(
    BuildContext context, {
    required ClinicalService encounter,
    required Patient patient,
    required List<ClinicalModule> activeModules,
    required List<ClinicalModule> addableModules,
    required bool isDark,
    required bool canEdit,
    required PatientController patientCtrl,
  }) {
    final theme = Theme.of(context);
    final clinicName = encounter.clinicName?.isNotEmpty == true
        ? encounter.clinicName!
        : 'Outpatient Clinic';

    return AppBar(
      elevation: 1,
      backgroundColor: theme.colorScheme.surface,
      leading: IconButton(
        icon: const Icon(LucideIcons.arrowLeft),
        tooltip: 'Back to Dashboard',
        onPressed: () =>
            context.canPop() ? context.pop() : context.go('/dashboard'),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          // Clinic badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF0D9488).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFF0D9488).withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  LucideIcons.stethoscope,
                  size: 14,
                  color: Color(0xFF0D9488),
                ),
                const SizedBox(width: 5),
                Text(
                  clinicName,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D9488),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Patient Demographics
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
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.textTheme.bodySmall?.color,
                    ),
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
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.textTheme.bodySmall?.color,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Visit: ${DateFormat('MMM d, HH:mm').format(encounter.timestamp)}',
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.textTheme.bodySmall?.color,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(width: 16),

          // Active Specialty Lenses Chips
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
                  tooltip: 'Add Specialty Lens to OPD Consultation',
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
        // Escape Hatch to Inpatient Chart
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: ElevatedButton.icon(
            key: const ValueKey('opd-view-full-chart-btn'),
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
}
