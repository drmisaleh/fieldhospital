import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/surface_layout.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../workspace/widget_surface/models/surface_widget.dart';
import '../../../controllers/patient_controller.dart';
import '../../../models/encounter_timeline_models.dart';
import '../encounter_vitals_section.dart';
import 'encounter_discharge_summary_card.dart';
import 'encounter_clinical_status_section.dart';
import 'encounter_pending_actions_card.dart';
import 'encounter_recent_activity_card.dart';
import 'encounter_specialty_lenses_section.dart';
import 'encounter_visit_metadata_card.dart';
import '../../checkpoint_forms/encounter_checkpoint_forms_card.dart';
import '../../consents/encounter_consents_card.dart';
import '../../history/medication_reconciliation.dart';
import '../../open_follow_ups_card.dart';

/// What every widget on the Overview surface is handed.
///
/// These are the nine parameters `EncounterOverviewTab` used to take, moved into
/// a value class so the grid can pass them through without knowing what they
/// are. Data only — no `BuildContext`: a body is given the live context from
/// inside the chart tree instead, because several of them read
/// `PatientScope.of(context)` during build.
class EncounterOverviewArgs {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;
  final AuthController authCtrl;
  final List<EncounterEventItem> timelineEvents;
  final List<ClinicalAction> actions;
  final List<ClinicalPlan> plans;

  /// Moves the chart to another tab. The chart owns the tab controller, so the
  /// summaries here can only ask.
  final void Function(EncounterTab) onGoToTab;

  const EncounterOverviewArgs({
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
    required this.authCtrl,
    required this.timelineEvents,
    required this.onGoToTab,
    this.actions = const [],
    this.plans = const [],
  });
}

/// The Overview tab's widget set.
///
/// Deliberately the same shape as `ChartSections`
/// (lib/ui/features/patient/widgets/charts/chart_sections.dart): a list of
/// descriptors, so a widget can be added or retired without editing whatever
/// renders them.
///
/// Column minimums are measured, not guessed — see
/// docs/customisable-widget-surfaces-design.md §5.8. Two of these sections still
/// carry hardcoded internal widths, and a span narrower than the minimum here
/// makes them look broken rather than merely cramped.
class EncounterOverviewWidgets extends SurfaceRegistry<EncounterOverviewArgs> {
  static final EncounterOverviewWidgets instance = EncounterOverviewWidgets._();

  EncounterOverviewWidgets._();

  @override
  String get surfaceKey => 'encounter_overview';

  @override
  String get displayName => 'Overview';

  @override
  late final List<SurfaceWidget<EncounterOverviewArgs>> widgets = [
    // Not removable and pinned to the top: it carries allergies, active
    // problems and working diagnoses. See §3.10 of the design doc for why
    // pinning matters as much as non-removability.
    SurfaceWidget<EncounterOverviewArgs>(
      id: 'clinical_status',
      title: 'Clinical status',
      subtitle: 'Active problems, treatment in progress, and what is outstanding',
      icon: LucideIcons.activity,
      removable: false,
      pinnedFirst: true,
      minColSpan: 6,
      defaultRowSpan: 5,
      // Its own Obx: the diagnoses, long-term problems and notes it lists
      // arrive after the chart is drawn, and the grid around it watches only
      // the layout.
      build: (context, a) => Obx(
        () => buildEncounterClinicalStatusSection(
          context,
          a.patient,
          a.encounter,
          a.patientCtrl,
          a.canEdit,
          onGoToTab: a.onGoToTab,
          actions: a.actions,
          plans: a.plans,
        ),
      ),
    ),

    // The lens cards are a fixed 280px wide inside a Wrap, so below four
    // columns they wrap one per row.
    SurfaceWidget<EncounterOverviewArgs>(
      id: 'specialty_lenses',
      title: 'Specialty care',
      subtitle: 'A card per clinical module attached to this chart',
      icon: LucideIcons.layers,
      minColSpan: 4,
      defaultRowSpan: 3,
      suitsRoles: const {'doctor', 'surgeon', 'nurse'},
      // Lifted out of the section, which used to return SizedBox.shrink() for
      // itself. Answering here means the grid gives it no slot at all.
      visibleWhen: (a) => a.patientCtrl.modulesFor(a.encounter, a.patient).isNotEmpty,
      build: (context, a) => buildEncounterSpecialtyLensesSection(
        context,
        a.patient,
        a.encounter,
        a.patientCtrl,
        a.onGoToTab,
      ),
    ),

    SurfaceWidget<EncounterOverviewArgs>(
      id: 'visit_metadata',
      title: 'Visit details',
      subtitle: 'Admission time, allergies, and how the patient arrived',
      icon: LucideIcons.info,
      minColSpan: 4,
      defaultRowSpan: 1,
      maxRowSpan: 2,
      build: (context, a) => buildEncounterVisitMetadataCard(
        context,
        a.patient,
        a.encounter,
        a.canEdit,
      ),
    ),

    // The vitals grid is a fixed three-across Row inside a 215px-tall box, so
    // it needs half the surface before the numbers start colliding.
    SurfaceWidget<EncounterOverviewArgs>(
      id: 'vitals',
      title: 'Vitals & measurements',
      subtitle: 'The latest observations and anthropometrics',
      icon: LucideIcons.heartPulse,
      minColSpan: 6,
      defaultRowSpan: 5,
      suitsRoles: const {'nurse', 'doctor', 'anesthetist'},
      build: (context, a) => EncounterVitalsAnthropometricsSection(
        patient: a.patient,
        encounter: a.encounter,
        canEdit: a.canEdit,
        patientCtrl: a.patientCtrl,
      ),
    ),

    SurfaceWidget<EncounterOverviewArgs>(
      id: 'recent_activity',
      title: 'Recent activity',
      subtitle: 'The last few events on this chart',
      icon: LucideIcons.history,
      minColSpan: 4,
      defaultRowSpan: 4,
      build: (context, a) => buildEncounterRecentActivityCard(
        context,
        a.timelineEvents,
        a.onGoToTab,
      ),
    ),

    // Not removable: a clinician who cannot see what is already ordered either
    // orders it again or assumes it was done.
    SurfaceWidget<EncounterOverviewArgs>(
      id: 'pending_actions',
      title: 'Pending actions',
      subtitle: 'Labs, imaging, surgery and consults that are still open',
      icon: LucideIcons.clipboardList,
      removable: false,
      minColSpan: 4,
      defaultRowSpan: 4,
      build: (context, a) => buildEncounterPendingActionsCard(
        context,
        a.patient,
        a.encounter,
        a.patientCtrl,
        onGoToTab: a.onGoToTab,
        actions: a.actions,
      ),
    ),

    // Not removable: a follow-up from an earlier visit nobody is looking at
    // is the one that falls through.
    SurfaceWidget<EncounterOverviewArgs>(
      id: 'open_follow_ups',
      title: 'Open follow-ups',
      subtitle: 'Follow-ups from every visit still open, overdue first',
      icon: LucideIcons.calendarClock,
      removable: false,
      minColSpan: 4,
      defaultRowSpan: 3,
      build: (context, a) => PatientOpenFollowUps(
        encounter: a.encounter,
        patient: a.patient,
        showWhenEmpty: true,
      ),
    ),

    // An admission's home medicines: carried on, held or stopped on the way
    // in, and taken again or not on the way out (20261229200000).
    SurfaceWidget<EncounterOverviewArgs>(
      id: 'home_medicines',
      title: 'Home medicines',
      subtitle: 'Reconciled at admission and for discharge',
      icon: LucideIcons.pill,
      minColSpan: 4,
      defaultRowSpan: 3,
      visibleWhen: (a) => a.encounter.type == ServiceType.admission,
      build: (context, a) => MedicationReconciliationCard(patientId: a.patient.id, encounter: a.encounter),
    ),

    // Not removable: a form that holds discharge has to stay in sight, or
    // the first anyone hears of it is a refused discharge.
    SurfaceWidget<EncounterOverviewArgs>(
      id: 'checkpoint_forms',
      title: 'Checkpoint forms',
      subtitle: 'Forms filled in on this encounter, and those still to fill',
      icon: LucideIcons.clipboardList,
      removable: false,
      minColSpan: 4,
      defaultRowSpan: 3,
      build: (context, a) =>
          EncounterCheckpointForms(encounter: a.encounter, showWhenEmpty: true),
    ),

    // Who agreed to what: the operations and procedures on this encounter,
    // and any refusal, withdrawal or emergency override.
    SurfaceWidget<EncounterOverviewArgs>(
      id: 'consents',
      title: 'Consents',
      subtitle: 'Consent given, refused or withdrawn on this encounter',
      icon: LucideIcons.fileSignature,
      minColSpan: 4,
      defaultRowSpan: 3,
      suitsRoles: const {'doctor', 'surgeon', 'anesthetist'},
      build: (context, a) => EncounterConsents(
        encounter: a.encounter,
        patient: a.patient,
        showWhenEmpty: true,
      ),
    ),

    SurfaceWidget<EncounterOverviewArgs>(
      id: 'discharge_summary',
      title: 'Discharge & disposition',
      subtitle: 'Where the patient went, and in what condition',
      icon: LucideIcons.doorOpen,
      minColSpan: 6,
      defaultRowSpan: 4,
      visibleWhen: (a) => a.encounter.dischargeDateTime != null,
      build: (context, a) =>
          buildEncounterDischargeSummaryCard(context, a.encounter),
    ),
  ];

  late final Map<String, SurfaceWidget<EncounterOverviewArgs>> _byId = {
    for (final w in widgets) w.id: w,
  };

  @override
  SurfaceWidget<EncounterOverviewArgs>? byId(String id) => _byId[id];

  /// The order and sizes the Overview tab had before it was customisable.
  ///
  /// Kept exactly so that anyone without a role default — including a role an
  /// admin creates at runtime — sees no change at all.
  @override
  late final List<SurfacePlacement> universalDefault = const [
    SurfacePlacement(widgetId: 'clinical_status', colSpan: 12, rowSpan: 5),
    // Once discharged, the summary is what the chart is opened for.
    SurfacePlacement(widgetId: 'discharge_summary', colSpan: 12, rowSpan: 4),
    SurfacePlacement(widgetId: 'specialty_lenses', colSpan: 12, rowSpan: 3),
    SurfacePlacement(widgetId: 'visit_metadata', colSpan: 12, rowSpan: 1),
    SurfacePlacement(widgetId: 'vitals', colSpan: 12, rowSpan: 5),
    SurfacePlacement(widgetId: 'recent_activity', colSpan: 6, rowSpan: 4),
    SurfacePlacement(widgetId: 'pending_actions', colSpan: 6, rowSpan: 4),
    SurfacePlacement(widgetId: 'open_follow_ups', colSpan: 12, rowSpan: 3),
    SurfacePlacement(widgetId: 'home_medicines', colSpan: 12, rowSpan: 3),
    SurfacePlacement(widgetId: 'checkpoint_forms', colSpan: 12, rowSpan: 3),
    SurfacePlacement(widgetId: 'consents', colSpan: 12, rowSpan: 3),
  ];

  /// Starting arrangements per role.
  ///
  /// Keyed by the role ids seeded in
  /// supabase/migrations/20260904000000_dynamic_roles_and_permissions.sql. A
  /// role absent from here — including one an admin creates later — falls
  /// through to [universalDefault], which is why these can be partial.
  ///
  /// Not yet consulted: the layout controller that resolves them arrives in a
  /// later stage. Authored now so that the defaults and the column minimums they
  /// have to respect are reviewed together.
  @override
  late final Map<String, List<SurfacePlacement>> roleDefaults = const {
    // Obs first: a nurse on a round is reading and recording numbers.
    'nurse': [
      SurfacePlacement(widgetId: 'clinical_status', colSpan: 12, rowSpan: 5),
      // Once discharged, the summary is what the chart is opened for.
      SurfacePlacement(widgetId: 'discharge_summary', colSpan: 12, rowSpan: 4),
      SurfacePlacement(widgetId: 'vitals', colSpan: 8, rowSpan: 6),
      SurfacePlacement(widgetId: 'specialty_lenses', colSpan: 4, rowSpan: 6),
      SurfacePlacement(widgetId: 'open_follow_ups', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'home_medicines', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'checkpoint_forms', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'pending_actions', colSpan: 12, rowSpan: 4),
      SurfacePlacement(widgetId: 'visit_metadata', colSpan: 12, rowSpan: 1),
      SurfacePlacement(widgetId: 'recent_activity', colSpan: 12, rowSpan: 4),
    ],
    // Modules and the narrative first: what is being treated, and what has
    // happened since the last review.
    'doctor': [
      SurfacePlacement(widgetId: 'clinical_status', colSpan: 12, rowSpan: 5),
      // Once discharged, the summary is what the chart is opened for.
      SurfacePlacement(widgetId: 'discharge_summary', colSpan: 12, rowSpan: 4),
      SurfacePlacement(widgetId: 'specialty_lenses', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'vitals', colSpan: 6, rowSpan: 5),
      SurfacePlacement(widgetId: 'recent_activity', colSpan: 6, rowSpan: 5),
      SurfacePlacement(widgetId: 'open_follow_ups', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'home_medicines', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'checkpoint_forms', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'consents', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'pending_actions', colSpan: 12, rowSpan: 4),
      SurfacePlacement(widgetId: 'visit_metadata', colSpan: 12, rowSpan: 1),
    ],
    // Outstanding operative work first; vitals matter but are not the reason a
    // surgeon opens the chart.
    'surgeon': [
      SurfacePlacement(widgetId: 'clinical_status', colSpan: 12, rowSpan: 5),
      // Once discharged, the summary is what the chart is opened for.
      SurfacePlacement(widgetId: 'discharge_summary', colSpan: 12, rowSpan: 4),
      SurfacePlacement(widgetId: 'specialty_lenses', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'pending_actions', colSpan: 6, rowSpan: 5),
      SurfacePlacement(widgetId: 'recent_activity', colSpan: 6, rowSpan: 5),
      SurfacePlacement(widgetId: 'open_follow_ups', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'home_medicines', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'checkpoint_forms', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'consents', colSpan: 12, rowSpan: 3),
      SurfacePlacement(widgetId: 'vitals', colSpan: 12, rowSpan: 5),
      SurfacePlacement(widgetId: 'visit_metadata', colSpan: 12, rowSpan: 1),
    ],
  };
}
