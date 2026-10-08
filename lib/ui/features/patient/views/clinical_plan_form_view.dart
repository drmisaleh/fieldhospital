import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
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

  /// An existing plan to add orders to, from `?plan=`; none for a new plan.
  final String? planId;

  /// Orders placed outside any plan (`/encounters/:id/order`): the form
  /// without a plan's type, title or narrative.
  final bool outsidePlan;

  const ClinicalPlanFormView({
    super.key,
    required this.encounterId,
    this.section = ActionCategory.laboratory,
    this.type,
    this.planId,
    this.outsidePlan = false,
  });

  /// Open the form for orders placed outside any plan. As [open], with
  /// `returnTo` and the objects in hand riding along.
  static void openOrders(
    BuildContext context, {
    required String encounterId,
    ClinicalService? encounter,
    Patient? patient,
    ActionCategory section = ActionCategory.laboratory,
    bool openOrderSets = false,
  }) {
    final here = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri.toString();
    context.go(
      AppLinks.encounterOrder(encounterId, section: section),
      extra: {
        'encounter': encounter,
        'patient': patient,
        'returnTo': here,
        _openOrderSetsKey: openOrderSets,
      },
    );
  }

  /// Open the form for an encounter.
  ///
  /// The objects the caller already holds ride along as `extra`, so the page
  /// renders at once instead of waiting for the encounter list; a deep link or
  /// a refresh, which has no `extra`, resolves them by id instead. `returnTo`
  /// is where Save and Cancel go back to. [openOrderSets] opens the order
  /// set picker over the form as it appears; a link or a refresh does not.
  static void open(
    BuildContext context, {
    required String encounterId,
    ClinicalService? encounter,
    Patient? patient,
    ActionCategory section = ActionCategory.laboratory,
    PlanType? type,
    ClinicalPlan? addingTo,
    bool openOrderSets = false,
  }) {
    // From the router rather than GoRouterState.of: some callers sit in menus
    // and dialogs, whose context is not under a route.
    final here = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri.toString();
    context.go(
      AppLinks.encounterPlan(
        encounterId,
        section: section,
        type: type,
        plan: addingTo?.id,
      ),
      extra: {
        'encounter': encounter,
        'patient': patient,
        'plan': addingTo,
        'returnTo': here,
        _openOrderSetsKey: openOrderSets,
      },
    );
  }

  /// The `extra` entry asking for the order set picker on arrival.
  static const _openOrderSetsKey = 'openOrderSets';

  @override
  State<ClinicalPlanFormView> createState() => _ClinicalPlanFormViewState();
}

class _ClinicalPlanFormViewState extends State<ClinicalPlanFormView> {
  String? _diagnosesBoundTo;

  /// This page's encounter and its patient, as [_resolveSubject] last found
  /// them. The page's Obx reads these, not the hospital-wide lists: reading
  /// `allEncounters` and `patients` there rebuilt the whole order form -
  /// some fifty fields - whenever anyone was admitted or updated anywhere,
  /// as encounter_detail_view.dart found for the chart.
  final Rx<ClinicalService?> _encounter = Rx<ClinicalService?>(null);
  final Rx<Patient?> _patient = Rx<Patient?>(null);

  /// What was published last, in full: neither model defines `==`, and both
  /// lists are rebuilt from the wire on every emission.
  String? _encounterSignature;
  String? _patientSignature;

  /// Watch the lists off the build path, for a cold deep link that arrives
  /// before they hold this encounter, and for changes to it.
  Worker? _encountersWorker;
  Worker? _patientsWorker;

  /// The route's hand-off, kept for the workers, which have no context.
  Map<Object?, Object?> _routeExtra = const {};

  DashboardController get _dashCtrl => Get.isRegistered<DashboardController>()
      ? Get.find<DashboardController>()
      : Get.put(DashboardController(), permanent: true);

  @override
  void initState() {
    super.initState();
    _encountersWorker = ever(_dashCtrl.allEncounters, (_) => _resolveSubject());
    _patientsWorker = ever(Get.find<PatientController>().patients, (_) => _resolveSubject());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeExtra = _extra(context);
    // An encounter older than the working set is fetched as it is opened.
    _dashCtrl.requireEncounter(widget.encounterId);
    _resolveSubject();
  }

  @override
  void didUpdateWidget(covariant ClinicalPlanFormView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounterId != widget.encounterId) {
      _dashCtrl.requireEncounter(widget.encounterId);
      _resolveSubject();
    }
  }

  @override
  void dispose() {
    _encountersWorker?.dispose();
    _patientsWorker?.dispose();
    super.dispose();
  }

  /// Finds this page's encounter - in the encounter list, or the object
  /// handed in - and its patient, and publishes them only when either has
  /// changed. Then binds the encounter's diagnoses, outside any build.
  void _resolveSubject() {
    if (!mounted) return;
    final extra = _routeExtra;
    final handed = extra['encounter'] is ClinicalService ? extra['encounter'] as ClinicalService : null;
    final encounter = _dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == widget.encounterId) ??
        (handed?.id == widget.encounterId ? handed : null);
    final handedPatient = extra['patient'] is Patient ? extra['patient'] as Patient : null;
    final patient = encounter == null
        ? null
        : Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == encounter.patientId) ??
            handedPatient;

    final encounterSignature = encounter?.toMap().toString();
    if (encounterSignature != _encounterSignature) {
      _encounterSignature = encounterSignature;
      _encounter.value = encounter;
    }
    final patientSignature = patient?.toMap().toString();
    if (patientSignature != _patientSignature) {
      _patientSignature = patientSignature;
      _patient.value = patient;
    }
    if (encounter != null) _bindDiagnoses(encounter);
  }

  /// The plan being added to, looked up once when the page was reached by a
  /// link or a refresh rather than from its card.
  Future<ClinicalPlan?>? _planLookup;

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
        !Uri.parse(candidate).path.endsWith('/plan') &&
        !Uri.parse(candidate).path.endsWith('/order')) {
      return candidate;
    }
    return AppLinks.encounter(encounterId, tab: EncounterTab.orders);
  }

  /// A cold deep link lands here before the chart has bound this encounter's
  /// diagnoses, which the form's suggested order sets are built from.
  /// Deferred: binding writes observables, which must not happen while a
  /// frame is being built.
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

  /// This encounter's diagnoses and the patient's chronic problems; never
  /// another chart's, which the shared controller may still hold.
  List<String> _activeDiagnoses(ClinicalService encounter) {
    // Read inside the Obx builder, which follows the controller's lists.
    return PlanFormDiagnoses.collect(
      patientId: encounter.patientId,
      encounterId: encounter.id,
    ).offered;
  }

  void _showSection(BuildContext context, ActionCategory section) {
    final state = GoRouterState.of(context);
    // Replace, don't push: a section is a view of the form, and Back should
    // leave the form rather than replay every section visited.
    Router.neglect(
      context,
      () => context.go(
        widget.outsidePlan
            ? AppLinks.encounterOrder(widget.encounterId, section: section)
            : AppLinks.encounterPlan(
                widget.encounterId,
                section: section,
                type: widget.type,
                plan: widget.planId,
              ),
        // The picker opened on arrival; another section does not reopen it.
        extra: state.extra is Map
            ? {...state.extra as Map, ClinicalPlanFormView._openOrderSetsKey: false}
            : state.extra,
      ),
    );
  }

  void _exit(BuildContext context, PlanFormExit exit, String encounterId) {
    if (exit == PlanFormExit.saved) {
      // The toast's own success colour, which the green written out here
      // never reached: AppToast.snackbar picks its colour from the title.
      AppToast.success(
        widget.outsidePlan
            ? 'Orders placed'
            : widget.planId == null
                ? 'Plan Created'
                : 'Orders Added',
        widget.outsidePlan
            ? 'The orders were placed'
            : widget.planId == null
                ? 'Clinical Management Plan and actions successfully saved'
                : 'The orders were added to the plan',
      );
    }
    context.go(_returnTo(context, encounterId));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final patientCtrl = Get.find<PatientController>();
    final extra = _extra(context);

    return Obx(() {
      // This encounter and its patient only; _resolveSubject did the looking
      // up, and this rebuilds only when what it found changed.
      final encounter = _encounter.value;

      if (encounter == null) {
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.outsidePlan ? 'New orders' : 'New Clinical Plan'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.go(AppLinks.dashboard),
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }

      // A closed visit takes no new orders (encounter_is_closed): every way
      // into this form - a chart button, a link, a refresh - ends here.
      if (encounter.isClosed) {
        return Scaffold(
          backgroundColor: colors.background,
          appBar: AppBar(
            title: Text(widget.outsidePlan ? 'New orders' : 'New Clinical Plan'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.go(_returnTo(context, encounter.id)),
            ),
          ),
          body: AppEmptyState(
            key: const ValueKey('plan-form-closed-encounter'),
            icon: LucideIcons.lock,
            title: 'This visit is closed',
            message: 'A closed visit takes no new orders. Revert the '
                "discharge to reopen it, or order on the patient's current visit.",
            action: OutlinedButton(
              onPressed: () => context.go(_returnTo(context, encounter.id)),
              child: const Text('Back'),
            ),
          ),
        );
      }

      final patient = _patient.value;

      Widget form(ClinicalPlan? addingTo) => Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: ClinicalPlanForm(
            patientId: encounter.patientId,
            encounterId: encounter.id,
            patient: patient,
            encounter: encounter,
            activeDiagnoses: _activeDiagnoses(encounter),
            isErEncounter: encounter.type == ServiceType.er,
            initialCategory: widget.section,
            initialPlanType: widget.type,
            addingTo: addingTo,
            outsidePlan: widget.outsidePlan,
            openOrderSets: extra[ClinicalPlanFormView._openOrderSetsKey] == true,
            onSectionChanged: (section) =>
                _showSection(context, section),
            onExit: (exit) => _exit(context, exit, encounter.id),
          ),
        ),
      );

      final planId = widget.planId;
      if (planId == null) return form(null);
      final handedPlan = extra['plan'];
      if (handedPlan is ClinicalPlan &&
          handedPlan.id == planId &&
          handedPlan.encounterId == encounter.id) {
        return form(handedPlan);
      }
      return FutureBuilder<ClinicalPlan?>(
        future: _planLookup ??=
            patientCtrl.patientRepo.db.getClinicalPlan(planId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          // Only a plan of this encounter: a link naming another's would
          // show this patient while add_to_clinical_plan wrote the orders
          // to the plan's own encounter.
          final found = snapshot.data;
          final plan = found?.encounterId == encounter.id ? found : null;
          if (plan == null) {
            return Scaffold(
              appBar: AppBar(
                title: const Text('Add orders'),
                leading: IconButton(
                  icon: const Icon(LucideIcons.arrowLeft),
                  onPressed: () =>
                      context.go(_returnTo(context, encounter.id)),
                ),
              ),
              body: Center(
                child: Text(
                  found == null
                      ? 'That plan no longer exists.'
                      : 'That plan belongs to another encounter.',
                ),
              ),
            );
          }
          return form(plan);
        },
      );
    });
  }
}
