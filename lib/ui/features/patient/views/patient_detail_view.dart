import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/patient_controller.dart';
import '../controllers/patient_session_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../workspace/widgets/workspace_back.dart';
import '../../../../data/models/patient.dart';
import '../../../design_system/design_system.dart';
import '../../../../app/routes/app_links.dart';
import '../widgets/history/patient_history_card.dart';
import '../widgets/open_follow_ups_card.dart';
import '../widgets/profile/patient_encounter_history.dart';
import '../widgets/profile/patient_identity_banners.dart';
import '../widgets/profile/patient_measurements_card.dart';
import '../widgets/profile/patient_profile_header.dart';
import '../widgets/profile/patient_summary_card.dart';

/// The patient page: who the patient is, what a clinician needs first
/// (where they are, problems, medicines, teams, consents, follow-ups), their
/// history, the latest measurements, and every encounter as a row that
/// opens it.
class PatientDetailView extends StatelessWidget {
  final String? patientId;

  const PatientDetailView({super.key, this.patientId});

  @override
  Widget build(BuildContext context) {
    // If patientId was passed to this view directly and no PatientScope is
    // above us, establish it immediately so the entire subtree has a valid
    // scope from the start.
    if (patientId != null && PatientScope.maybeOf(context) == null) {
      return PatientScope(
        patientId: patientId!,
        child: Builder(builder: _buildView),
      );
    }
    return _buildView(context);
  }

  Widget _buildView(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    // The chart this screen belongs to. Previously the patient was resolved
    // with a fallback to "whoever was selected last", which is unsafe once
    // several charts are open — see docs/patient-tabs-design.md §5.1.
    //
    // sessionOrFocused, not maybeOf: the scope is published from a post-frame
    // callback, so on the first frame after navigating here there is none yet.
    // A null session made the Obx below read no observable at all, which Get
    // rejects outright ("improper use of a GetX"). The fallback session is a
    // real, empty one, so there is always something to watch.
    final session = PatientScope.sessionOrFocused(context);
    // The encounter the clinician arrived from: marked in the history, and
    // where Back goes when there is nothing to go back to.
    final parentEncounterId =
        GoRouterState.of(context).uri.queryParameters['parentEncounterId'];

    return Obx(() {
      final patient = session.selectedPatient.value;
      if (patient == null) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Patient'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.go(AppLinks.patients),
            ),
          ),
          body: const AppLoadingState(),
        );
      }

      final encounters = session.selectedPatientEncounters.isNotEmpty
          ? session.selectedPatientEncounters.toList()
          : patientCtrl.allEncounters.where((e) => e.patientId == patient.id).toList();
      final measurements = session.selectedPatientAnthropometrics.toList();

      final identity = [
        PatientIdentityBanners(patient: patient),
        PatientProfileHeader(
          patient: patient,
          actions: PatientNewEncounterMenu(patient: patient),
        ),
      ];
      final glance = [
        PatientSummaryCard(patient: patient, encounters: encounters),
        _OpenFollowUps(session: session, patient: patient),
      ];
      final measures = PatientMeasurementsCard(patient: patient, measurements: measurements);
      // Reviews and additions made here count for the visit the patient is
      // on now, if any.
      final patientHistory = PatientHistoryCard(
        patient: patient,
        encounterId: PatientSummaryCard.current(encounters).firstOrNull?.id,
      );
      final history = PatientEncounterHistory(
        patient: patient,
        encounters: encounters,
        parentEncounterId: parentEncounterId,
      );

      Widget view = Scaffold(
        appBar: AppBar(
          title: Text(patient.name),
          leading: IconButton(
            icon: const Icon(LucideIcons.arrowLeft),
            // No global selection to clear any more; the chart stays open in
            // its tab until the tab itself is closed. With nothing to go back
            // to, the encounter this chart was opened from when the link
            // said so.
            onPressed: () => context.goBack(
              fallback: parentEncounterId != null && parentEncounterId.isNotEmpty
                  ? AppLinks.encounter(parentEncounterId)
                  : AppLinks.patients,
            ),
          ),
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            // Large text makes the page behave as if it were narrower.
            final wide = width / AppDimensions.textFactor(context) >= AppBreakpoints.twoColumn;
            const gap = SizedBox(height: AppSpacing.section);
            return SingleChildScrollView(
              padding: AppInsets.pageFor(width),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: AppDimensions.contentMaxWidth),
                  child: wide
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...identity,
                            gap,
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // The history's nine sections went in the
                                // narrow column, three screens of it beside two
                                // rows of visits; it sits under the visits now,
                                // and the columns end nearer together.
                                Expanded(
                                  flex: 4,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [...glance, gap, measures],
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.section),
                                Expanded(
                                  flex: 6,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [history, gap, patientHistory],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...identity,
                            gap,
                            ...glance,
                            gap,
                            patientHistory,
                            gap,
                            history,
                            gap,
                            measures,
                          ],
                        ),
                ),
              ),
            );
          },
        ),
      );

      // Ensure the chart subtree is always enclosed in a PatientScope for
      // descendants.
      if (PatientScope.maybeOf(context) == null) {
        view = PatientScope(patientId: patient.id, child: view);
      }
      return view;
    });
  }
}

/// The patient's follow-ups still open, from every visit. Nothing when
/// there are none; the summary above already says where the patient is.
class _OpenFollowUps extends StatelessWidget {
  final PatientSessionController session;
  final Patient patient;

  const _OpenFollowUps({required this.session, required this.patient});

  @override
  Widget build(BuildContext context) {
    return Obx(
      () => OpenFollowUpsCard(
        followUps: session.openFollowUps.toList(),
        encounters: session.selectedPatientEncounters.toList(),
        currentEncounterId: '',
        patient: patient,
        margin: const EdgeInsets.only(top: AppSpacing.lg),
      ),
    );
  }
}
