import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/immunisation.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/diagnosis_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_disposition_scheduling_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_prescriptions_orders_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_soap_note_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_specialty_lens_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_visit_actions.dart';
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
import '../widgets/encounter/encounter_detail_shared.dart';
import '../widgets/encounter/encounter_hero_header.dart';
import '../widgets/encounter/encounter_chart_panel.dart';
import '../widgets/encounter/notes/encounter_draft_panel.dart';
import '../widgets/encounter/notes/encounter_note_row.dart';
import '../widgets/opd/visit_summary_print.dart';
import '../widgets/opd/opd_history_card.dart';
import '../widgets/opd/care_gaps_card.dart';
import '../../workspace/widgets/workspace_back.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../widgets/history/history_review_banner.dart';

/// OPD SOAP Canvas: The dedicated outpatient consultation workstation.
///
/// Replaces the monolithic multi-day inpatient chart for outpatient visits
/// (`encounter.type == ServiceType.opd`) with a streamlined single-page consultation sheet:
/// - Where the visit stands (booked, waiting, in consultation) and the step on it
/// - Triage vitals, the patient's height and BMI, and their last urine dipstick
/// - Structured SOAP consultation documentation with ICD-10 integration
/// - The visit's clinical modules, each opening its own record
/// - Outpatient prescriptions & POC/routine diagnostic ordering, with results
/// - Follow-up interval scheduling & consultation sign-off
class OpdEncounterView extends StatefulWidget {
  final String? encounterId;
  final ClinicalService? staticEncounter;
  final Patient? staticPatient;

  /// The chart tab open beside the sheet, from the location; null for the
  /// sheet alone.
  final ChartTab? panel;

  const OpdEncounterView({
    super.key,
    this.encounterId,
    this.panel,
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

  /// Every lab result the patient has: this visit's orders show theirs, and
  /// the vitals bar finds the last urine dipstick among them.
  String? _labResultsPatientId;
  Stream<List<LabResult>>? _labResultsStream;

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

    if (targetId == null || targetId.isEmpty) return;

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
        session.selectedPatient.value?.id;

    if (_boundEncounterId != targetId || !identical(_boundSession, session)) {
      _boundEncounterId = targetId;
      _boundSession = session;

      final db = Get.find<DatabaseService>();
      _actionsStream = LiveFeeds.stream('Orders', () => db.getActionsForEncounterStream(targetId));

      session.bindEncounterVitals(targetId);
      session.bindEncounterClinicalEntries(targetId);
      session.bindEncounterCheckpointResponses(targetId);
      session.bindEncounterConsents(targetId);
      // Created here, outside any Obx, so the build only looks it up: the
      // Notes panel writes in it, and the host below shows it when floated.
      session.draftWorkspace(targetId);

      if (targetPatientId != null && targetPatientId.isNotEmpty) {
        final diagCtrl = Get.isRegistered<DiagnosisController>()
            ? Get.find<DiagnosisController>()
            : Get.put(DiagnosisController());
        diagCtrl.initEncounter(targetId, targetPatientId);
      }
    }

    // Guarded on the patient: the same stream for every rebuild of one chart.
    if (targetPatientId != null &&
        targetPatientId.isNotEmpty &&
        _labResultsPatientId != targetPatientId) {
      _labResultsPatientId = targetPatientId;
      _labResultsStream = LiveFeeds.stream('Lab results', () => Get.find<DatabaseService>()
          .getLabResultsForPatientStream(targetPatientId));
    }
  }

  void _leave() => context.goBack(fallback: '/dashboard');

  /// Signed off: back to the board, with the next patient at this clinic a
  /// tap away. The doctor used to go back, find the clinic and press Call
  /// Next - a second trip for every patient of the day.
  void _afterSignOff(ClinicalService visit) {
    final router = GoRouter.of(context);
    final me = Get.find<AuthController>().user.value?.uid;
    final dashCtrl = Get.find<DashboardController>();
    List<ClinicalService> queue() => [
      for (final e in dashCtrl.allEncounters)
        if (e.type == ServiceType.opd &&
            e.id != visit.id &&
            e.clinicId == visit.clinicId &&
            (e.opdState == OpdVisitState.waiting ||
                e.opdState == OpdVisitState.ready))
          e,
    ];
    final waiting = queue().length;
    _leave();
    if (waiting == 0) return;
    final clinic = visit.clinicName?.trim().isNotEmpty == true
        ? visit.clinicName!
        : 'this clinic';
    // Also after a visit is closed as opened in error: the same next step.
    AppToast.info(
      'Next Patient',
      '$waiting waiting at $clinic.',
      duration: const Duration(seconds: 10),
      actionLabel: 'Call next',
      onAction: () async {
        // The queue as it is when tapped; one called meanwhile is passed.
        final passed = <String>{};
        while (true) {
          final next = nextOpdPatient(
            queue().where((v) => !passed.contains(v.id)),
            me: me,
          );
          if (next == null) return;
          switch (await callOpdPatientIn(next)) {
            case OpdCallIn.called:
              router.go(AppLinks.encounter(next.id));
              return;
            case OpdCallIn.takenByOthers:
              passed.add(next.id);
            case OpdCallIn.failed:
              return;
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final diagCtrl = Get.isRegistered<DiagnosisController>()
        ? Get.find<DiagnosisController>()
        : null;
    final mayEditEncounter = authCtrl.can(AppPermissions.editEncounter);
    final session = PatientScope.sessionOrFocused(context);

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
          appBar: AppBar(
            title: const Text('OPD Consultation Canvas'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: _leave,
            ),
          ),
          body: const AppLoadingState(),
        );
      }

      final activePatient = patient;
      final activeModules = patientCtrl.modulesFor(encounter, activePatient);

      // This visit's and this patient's, never the last chart's.
      final diagnoses = diagCtrl?.diagnosesOf(encounter.id) ?? <DiagnosisModel>[];
      final problems = diagCtrl?.chronicProblemsOf(encounter.patientId) ?? <DiagnosisModel>[];
      final lastVisit = OpdHistoryCard.lastVisitBefore(
        encounter,
        dashCtrl.allEncounters.where((e) => e.patientId == encounter.patientId),
      );

      // The visit's latest vitals, which the bar used never to be given: it
      // showed dashes after every save.
      final vitals = session.selectedEncounterVitals.toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final heights =
          session.selectedPatientAnthropometrics
              .where((a) => a.height != null && a.height! > 0)
              .toList()
            ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final labOrders = session.selectedPatientLabRequests.toList();

      // What sign-off asks about: a signed clinician's note, and the SOAP
      // drafts this clinician has not signed. A draft of anyone else's is
      // theirs to sign; other entries (a booking's complaint, an escalation
      // note) are drafts by default and are not notes waiting to be signed.
      final entries = session.selectedEncounterClinicalEntries.toList();
      final me = authCtrl.user.value?.uid;
      const clinicianNotes = {
        ClinicalEntryType.clinicalProgress,
        ClinicalEntryType.consultation,
        ClinicalEntryType.fullHxEx,
      };
      final hasSignedNote = entries.any(
        (e) =>
            clinicianNotes.contains(e.type) &&
            e.status == ClinicalNoteStatus.signed,
      );
      final unsignedDrafts = entries
          .where(
            (e) =>
                e.type == ClinicalEntryType.clinicalProgress &&
                e.status == ClinicalNoteStatus.draft &&
                e.authorId == me,
          )
          .length;

      final state = encounter.opdState;
      final isOpen =
          state != OpdVisitState.done &&
          state != OpdVisitState.cancelled &&
          state != OpdVisitState.noShow;
      // A closed visit is read-only whoever is looking (isClosed); the
      // database refuses what gets past this.
      final canEdit = mayEditEncounter && !encounter.isClosed;

      final panel = widget.panel;

      // The orders feed the header (what is in force on the patient's care)
      // as well as the sheet, so both are read once, above the Scaffold.
      final scaffold = StreamBuilder<List<LabResult>>(
        stream: _labResultsStream,
        builder: (context, labSnap) {
          final allResults = labSnap.data ?? const <LabResult>[];
          final visitResults = allResults
              .where((r) => r.encounterId == encounter.id)
              .toList();
          final urinalysis = OpdUrinalysis.latestFrom(labOrders, allResults);

          return StreamBuilder<List<ClinicalAction>>(
            stream: _actionsStream,
            builder: (context, actionsSnap) {
              final actions = actionsSnap.data ?? const <ClinicalAction>[];

              final leftColumn = <Widget>[
                if (state != OpdVisitState.inConsultation)
                  _VisitStateBanner(
                    encounter: encounter,
                    patient: activePatient,
                    diagnoses: [for (final d in diagnoses) d.diagnosisName],
                    // Restoring a cancelled or missed visit is how it
                    // reopens, so the banner keeps the permission.
                    canEdit: mayEditEncounter,
                  ),
                OpdVitalsIntakeBar(
                  encounter: encounter,
                  patient: activePatient,
                  latestVitals: vitals.firstOrNull,
                  heightCm: heights.firstOrNull?.height,
                  urinalysis: urinalysis,
                  canEdit: canEdit,
                ),
                const SizedBox(height: AppSpacing.md),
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
                // Sections of the history past their review interval.
                HistoryReviewBanner(
                  key: ValueKey('history-review-${activePatient.id}'),
                  patient: activePatient,
                  encounterId: encounter.id,
                  readOnly: encounter.isClosed,
                  margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                ),
                // What the patient is due for: a child's vaccinations, a
                // pregnancy's antenatal care. Nothing for anyone else.
                CareGapsCard(
                  patient: activePatient,
                  encounterId: encounter.id,
                  readOnly: encounter.isClosed,
                  schedule:
                      patientCtrl.outpatientClinics
                          .firstWhereOrNull((c) => c.id == encounter.clinicId)
                          ?.schedule ??
                      epiSchedule,
                ),
                OpdHistoryCard(
                  encounter: encounter,
                  problems: problems,
                  lastVisit: lastVisit,
                  results: allResults,
                ),
                const SizedBox(height: AppSpacing.lg),
                OpdSoapNoteSection(
                  encounter: encounter,
                  patient: activePatient,
                  diagnoses: diagnoses,
                  canEdit: canEdit,
                  onAddToProblemList: diagCtrl == null
                      ? null
                      : (d) => diagCtrl.convertToChronicProblem(d.id),
                ),
                const SizedBox(height: AppSpacing.lg),
                // The SOAP note once signed, the nurse's protocol note,
                // a consult: each read here and added to here. A signed
                // SOAP note used to leave the sheet as the composer
                // started the next one, readable only on the full chart.
                EncounterRecentNotes(
                  encounterId: encounter.id,
                  inPlaceType: ClinicalEntryType.clinicalProgress,
                  onOpenNotes: () => openEncounterPanel(
                    context,
                    encounter.id,
                    const ChartTab(EncounterTab.notes),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                OpdSpecialtyLensCard(
                  encounter: encounter,
                  patient: activePatient,
                  activeModules: activeModules,
                  canEdit: canEdit,
                ),
              ];
              final ordersPanel = OpdPrescriptionsOrdersPanel(
                encounter: encounter,
                patient: activePatient,
                actions: actions,
                labResults: visitResults,
                canEdit: canEdit,
              );

              return Scaffold(
                appBar: _buildOpdAppBar(
                  context,
                  encounter: encounter,
                  patient: activePatient,
                  actions: actions,
                  canEdit: canEdit,
                ),
                body: Column(
                  children: [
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
                              return SingleChildScrollView(
                                padding: const EdgeInsets.all(AppSpacing.lg),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    ...leftColumn,
                                    const SizedBox(height: AppSpacing.lg),
                                    ordersPanel,
                                  ],
                                ),
                              );
                            }

                            return Padding(
                              padding: const EdgeInsets.all(AppSpacing.lg),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 7,
                                    child: SingleChildScrollView(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: leftColumn,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.lg),
                                  Expanded(
                                    flex: 5,
                                    child: SingleChildScrollView(
                                      child: ordersPanel,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),

                    // Sign-off belongs to a visit still under way.
                    if (isOpen && canEdit)
                      OpdDispositionSchedulingBar(
                        encounter: encounter,
                        patient: activePatient,
                        hasSignedNote: hasSignedNote,
                        unsignedDraftCount: unsignedDrafts,
                        diagnoses: [for (final d in diagnoses) d.diagnosisName],
                        onConsultationCompleted: () => _afterSignOff(encounter),
                      ),
                  ],
                ),
              );
            },
          );
        },
      );

      // A note started in the Notes panel can float over the sheet or pin
      // beside it, as it can over the full chart; docking it reopens Notes.
      return EncounterDraftHost(
        workspace: session.draftWorkspace(encounter.id),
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
  /// (EncounterAppBarTitle): the patient, their status - and here the
  /// clinic, where the visit stands and when it was - then allergies, what
  /// is in force on their care, record numbers and the modules.
  PreferredSizeWidget _buildOpdAppBar(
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
        onPressed: _leave,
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
        statusBadges: opdVisitBadges(context, encounter),
        onOpenPatientProfile: () {
          PatientScope.sessionOrFocused(context).selectedPatient.value =
              patient;
          context.go(
            AppLinks.patient(patient.id, parentEncounterId: encounter.id),
          );
        },
      ),
      actions: [
        // The rest of the chart, one tab at a time beside the sheet.
        EncounterPanelMenu(
          encounterId: encounter.id,
          current: widget.panel,
          builder: (context, toggle) => OutlinedButton.icon(
            key: const ValueKey('opd-chart-menu-btn'),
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
}

/// What a clinic visit adds to the chart's header (EncounterAppBarTitle),
/// beside the patient's status: the clinic, where the visit stands, and when
/// it was. Allergies, the consulting teams and the modules are the header's
/// own, as on an admission's chart.
List<Widget> opdVisitBadges(BuildContext context, ClinicalService encounter) {
  final clinicName = encounter.clinicName?.isNotEmpty == true
      ? encounter.clinicName!
      : 'Outpatient Clinic';
  return [
    AppBadge(
      key: const Key('opd-clinic-badge'),
      label: clinicName,
      color: context.colors.accent,
      icon: LucideIcons.stethoscope,
      outlined: true,
    ),
    OpdVisitStateBadge(state: encounter.opdState),
    Text(
      opdVisitTimeLine(encounter),
      key: const Key('opd-visit-time'),
      style: context.text.caption.copyWith(color: context.colors.textSecondary),
    ),
  ];
}

/// A visit not yet under way, or no longer going ahead, says so above the
/// sheet, with the step that moves it on.
class _VisitStateBanner extends StatelessWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<String> diagnoses;
  final bool canEdit;

  const _VisitStateBanner({
    required this.encounter,
    required this.patient,
    required this.diagnoses,
    required this.canEdit,
  });

  @override
  Widget build(BuildContext context) {
    final state = encounter.opdState;
    final hue = opdVisitStateHue(context.colors, state);
    final dateTime = DateFormat('EEE d MMM, HH:mm');

    final (String message, List<Widget> steps) = switch (state) {
      OpdVisitState.booked => (
        'Booked for ${dateTime.format(encounter.timestamp)}. The patient has not been checked in.',
        [
          OutlinedButton(
            onPressed: () =>
                changeOpdVisitState(context, encounter, OpdVisitState.waiting),
            child: const Text('Check In'),
          ),
          FilledButton(
            key: const Key('opd-start-consultation'),
            onPressed: () => changeOpdVisitState(
              context,
              encounter,
              OpdVisitState.inConsultation,
            ),
            child: const Text('Start Consultation'),
          ),
        ],
      ),
      OpdVisitState.waiting => (
        'Waiting ${opdWaitLabel(encounter.timestamp)} since arrival.',
        [
          OutlinedButton(
            key: const Key('opd-mark-ready'),
            onPressed: () =>
                changeOpdVisitState(context, encounter, OpdVisitState.ready),
            child: const Text('Ready for Doctor'),
          ),
          FilledButton(
            key: const Key('opd-start-consultation'),
            onPressed: () => changeOpdVisitState(
              context,
              encounter,
              OpdVisitState.inConsultation,
            ),
            child: const Text('Start Consultation'),
          ),
        ],
      ),
      OpdVisitState.ready => (
        'Ready for the doctor${encounter.opdRoom?.isNotEmpty == true ? ' in ${encounter.opdRoom}' : ''} '
            'for ${opdWaitLabel(encounter.readyAt!)}.',
        [
          FilledButton(
            key: const Key('opd-start-consultation'),
            onPressed: () => changeOpdVisitState(
              context,
              encounter,
              OpdVisitState.inConsultation,
            ),
            child: const Text('Start Consultation'),
          ),
          TextButton(
            onPressed: () =>
                changeOpdVisitState(context, encounter, OpdVisitState.waiting),
            child: const Text('Back to Waiting'),
          ),
        ],
      ),
      OpdVisitState.done => (
        'Signed off ${dateTime.format(encounter.dischargeDateTime!)}.',
        const <Widget>[],
      ),
      OpdVisitState.noShow => (
        'Marked a no-show. Restore it if the patient has come after all.',
        [
          OutlinedButton(
            onPressed: () => restoreOpdVisit(encounter),
            child: const Text('Restore'),
          ),
        ],
      ),
      OpdVisitState.cancelled => (
        opdVisitTimeLine(encounter),
        [
          OutlinedButton(
            onPressed: () => restoreOpdVisit(encounter),
            child: const Text('Restore'),
          ),
        ],
      ),
      OpdVisitState.inConsultation => ('', const <Widget>[]),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        key: const Key('opd-visit-state-banner'),
        padding: AppInsets.cardDense,
        color: AppColors.tint(hue),
        borderColor: AppColors.tintBorder(hue),
        child: Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  opdVisitStateIcon(state),
                  size: AppDimensions.iconMd,
                  color: hue,
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(child: Text(message, style: context.text.body)),
              ],
            ),
            if (canEdit) ...steps,
            // Anyone who can see a finished visit can print the patient's
            // paper again.
            if (state == OpdVisitState.done)
              OutlinedButton.icon(
                key: const Key('opd-reprint-visit-summary'),
                onPressed: () =>
                    printOpdVisitSummary(
                      patient: patient,
                      encounterId: encounter.id,
                      diagnoses: diagnoses,
                    ).catchError((Object e) {
                      AppToast.error(
                        'Not Printed',
                        '$e'.replaceFirst('Bad state: ', ''),
                      );
                    }),
                icon: const Icon(
                  LucideIcons.printer,
                  size: AppDimensions.iconSm,
                ),
                label: const Text('Print Visit Summary'),
              ),
          ],
        ),
      ),
    );
  }
}
