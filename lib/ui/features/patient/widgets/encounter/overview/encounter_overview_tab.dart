import 'package:flutter/material.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../workspace/widget_surface/widgets/surface_grid.dart';
import '../../../controllers/patient_controller.dart';
import '../../../models/encounter_timeline_models.dart';
import 'encounter_overview_widgets.dart';

/// The landing tab: how the patient is now, what this visit is, the last
/// measurements, what happened lately, and what is still outstanding.
///
/// Nothing here is the whole story of anything. Every block is a summary with
/// a way through to the tab that holds the detail, which is why the chart
/// hands it [onGoToTab].
///
/// The blocks and their order are no longer decided here. They come from
/// [EncounterOverviewWidgets], and a clinician will be able to rearrange them —
/// see docs/customisable-widget-surfaces-design.md. For now the surface renders
/// the same arrangement this tab always had.
class EncounterOverviewTab extends StatelessWidget {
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

  const EncounterOverviewTab({
    super.key,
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

  @override
  Widget build(BuildContext context) {
    final registry = EncounterOverviewWidgets.instance;
    return SurfaceGrid<EncounterOverviewArgs>(
      registry: registry,
      // Resolving the saved layout per user is the next stage. Until then every
      // clinician gets the arrangement the tab has always had.
      placements: registry.universalDefault,
      args: EncounterOverviewArgs(
        patient: patient,
        encounter: encounter,
        canEdit: canEdit,
        patientCtrl: patientCtrl,
        authCtrl: authCtrl,
        timelineEvents: timelineEvents,
        onGoToTab: onGoToTab,
        actions: actions,
        plans: plans,
      ),
    );
  }
}
