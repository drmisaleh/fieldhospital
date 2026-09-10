import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/diagnosis_controller.dart';
import '../controllers/patient_controller.dart';
import '../widgets/clinical_plan_form.dart';

/// The new clinical plan form as a page of its own, at `/encounters/:id/plan`.
///
/// It used to be a dialog, which had no URL - a link, a refresh or the tab
/// strip could not bring it back - and lost everything typed the moment the
/// clinician was called away. The form now keeps its input in the chart's
/// draft store (see [ClinicalPlanForm]); this page resolves the encounter from
/// the URL and does the navigating, so the form itself stays route-agnostic.
class ClinicalPlanFormView extends StatefulWidget {
  final String? encounterId;

  /// The order section on screen, from `?section=`.
  final ActionCategory section;

  /// The plan type a new plan starts as, from `?type=`.
  final PlanType? type;

  const ClinicalPlanFormView({
    super.key,
    required this.encounterId,
    this.section = ActionCategory.laboratory,
    this.type,
  });

  /// Open the form for an encounter.
  ///
  /// The objects the caller already holds ride along as `extra`, so the page
  /// renders at once instead of waiting for the encounter list; a deep link or
  /// a refresh, which has no `extra`, resolves them by id instead. `returnTo`
  /// is where Save and Cancel go back to.
  static void open(
    BuildContext context, {
    required String encounterId,
    ClinicalService? encounter,
    Patient? patient,
    ActionCategory section = ActionCategory.laboratory,
    PlanType? type,
  }) {
    // From the router rather than GoRouterState.of: some callers sit in menus
    // and dialogs, whose context is not under a route.
    final here = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri.toString();
    context.go(
      AppLinks.encounterPlan(encounterId, section: section, type: type),
      extra: {'encounter': encounter, 'patient': patient, 'returnTo': here},
    );
  }

  @override
  State<ClinicalPlanFormView> createState() => _ClinicalPlanFormViewState();
}

class _ClinicalPlanFormViewState extends State<ClinicalPlanFormView> {
  String? _diagnosesBoundTo;

  Map<Object?, Object?> _extra(BuildContext context) {
    final extra = GoRouterState.of(context).extra;
    return extra is Map ? extra : const {};
  }

  /// Where Save and Cancel return to. Only an in-app path is honoured, and
  /// never this form itself; otherwise the encounter's orders, which is where
  /// a saved plan shows up.
  String _returnTo(BuildContext context, String encounterId) {
    final candidate = _extra(context)['returnTo'];
    if (candidate is String &&
        candidate.startsWith('/') &&
        !candidate.startsWith('//') &&
        !Uri.parse(candidate).path.endsWith('/plan')) {
      return candidate;
    }
    return AppLinks.encounter(encounterId, tab: EncounterTab.orders);
  }

  /// A cold deep link lands here before the chart has bound this encounter's
  /// diagnoses, which the form's suggested order sets are built from.
  /// Deferred: binding writes observables, which must not happen mid-build.
  void _bindDiagnoses(ClinicalService encounter) {
    if (_diagnosesBoundTo == encounter.id) return;
    _diagnosesBoundTo = encounter.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final dx = Get.isRegistered<DiagnosisController>()
          ? Get.find<DiagnosisController>()
          : Get.put(DiagnosisController());
      dx.initEncounter(encounter.id, encounter.patientId);
    });
  }

  /// The same diagnoses the dialog's callers used to collect and pass in.
  List<String> _activeDiagnoses(String patientId) {
    final names = <String>{};
    void add(String name) {
      if (name.trim().isNotEmpty) names.add(name.trim());
    }

    if (Get.isRegistered<DiagnosisController>()) {
      final dx = Get.find<DiagnosisController>();
      for (final d in dx.activeDiagnoses) {
        add(d.diagnosisName);
      }
      for (final d in dx.encounterDiagnoses) {
        add(d.diagnosisName);
      }
      for (final d in dx.patientChronicProblems) {
        add(d.diagnosisName);
      }
    }
    for (final e in PatientScope.sessionFor(
      patientId,
    ).selectedEncounterClinicalEntries) {
      if (e.type == ClinicalEntryType.diagnosis && e.diagnosis != null) {
        add(e.diagnosis!.diagnosisName);
      }
    }
    return names.toList();
  }

  void _showSection(BuildContext context, ActionCategory section) {
    final state = GoRouterState.of(context);
    // Replace, don't push: a section is a view of the form, and Back should
    // leave the form rather than replay every section visited.
    Router.neglect(
      context,
      () => context.go(
        AppLinks.encounterPlan(
          widget.encounterId,
          section: section,
          type: widget.type,
        ),
        extra: state.extra,
      ),
    );
  }

  void _exit(BuildContext context, PlanFormExit exit, String encounterId) {
    if (exit == PlanFormExit.saved) {
      Get.snackbar(
        'Plan Created',
        'Clinical Management Plan and actions successfully saved',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: const Color(0xFF10B981),
        colorText: Colors.white,
      );
    }
    context.go(_returnTo(context, encounterId));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final patientCtrl = Get.find<PatientController>();
    final extra = _extra(context);
    final handedEncounter = extra['encounter'] is ClinicalService
        ? extra['encounter'] as ClinicalService
        : null;
    final handedPatient = extra['patient'] is Patient
        ? extra['patient'] as Patient
        : null;

    return Obx(() {
      final encounter =
          dashCtrl.allEncounters.firstWhereOrNull(
            (e) => e.id == widget.encounterId,
          ) ??
          (handedEncounter?.id == widget.encounterId ? handedEncounter : null);

      if (encounter == null) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('New Clinical Plan'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.go(AppLinks.dashboard),
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }

      _bindDiagnoses(encounter);
      final patient =
          patientCtrl.patients.firstWhereOrNull(
            (p) => p.id == encounter.patientId,
          ) ??
          handedPatient;

      return Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFF8FAFC),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Material(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  elevation: 1,
                  child: ClinicalPlanForm(
                    patientId: encounter.patientId,
                    encounterId: encounter.id,
                    patient: patient,
                    encounter: encounter,
                    activeDiagnoses: _activeDiagnoses(encounter.patientId),
                    isErEncounter: encounter.type == ServiceType.er,
                    initialCategory: widget.section,
                    initialPlanType: widget.type,
                    onSectionChanged: (section) =>
                        _showSection(context, section),
                    onExit: (exit) => _exit(context, exit, encounter.id),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
