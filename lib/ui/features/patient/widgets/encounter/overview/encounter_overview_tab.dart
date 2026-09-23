import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../common/command_palette/models/command_item.dart';
import '../../../../common/command_palette/services/command_registry_service.dart';
import '../../../../workspace/widget_surface/controllers/surface_layout_controller.dart';
import '../../../../workspace/widget_surface/widgets/surface_edit_bar.dart';
import '../../../../workspace/widget_surface/widgets/surface_gallery_dialog.dart';
import '../../../../workspace/widget_surface/widgets/surface_grid.dart';
import '../../../../workspace/widget_surface/widgets/surface_layout_notice.dart';
import '../../../controllers/patient_controller.dart';
import '../../../models/encounter_timeline_models.dart';
import 'encounter_overview_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// The landing tab: how the patient is now, what this visit is, the last
/// measurements, what happened lately, and what is still outstanding.
///
/// Nothing here is the whole story of anything. Every block is a summary with
/// a way through to the tab that holds the detail, which is why the chart
/// hands it [onGoToTab].
///
/// The blocks and their order are not decided here. They come from
/// [EncounterOverviewWidgets], arranged by the clinician's own saved layout or,
/// failing that, the default for their role — see
/// docs/customisable-widget-surfaces-design.md.
class EncounterOverviewTab extends StatefulWidget {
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
  State<EncounterOverviewTab> createState() => _EncounterOverviewTabState();
}

class _EncounterOverviewTabState extends State<EncounterOverviewTab> {
  late final SurfaceLayoutController _layoutCtrl;

  @override
  void initState() {
    super.initState();
    final registry = EncounterOverviewWidgets.instance;
    // Tagged by surface and kept, rather than created per chart: the arrangement
    // belongs to the clinician, not to the patient whose chart is open, and
    // rebuilding it on every chart would refetch and reflow each time.
    //
    // Resolved in initState rather than in build, because creating it reconciles
    // and can write — neither of which may happen inside an Obx builder.
    _layoutCtrl =
        Get.isRegistered<SurfaceLayoutController>(tag: registry.surfaceKey)
        ? Get.find<SurfaceLayoutController>(tag: registry.surfaceKey)
        : Get.put<SurfaceLayoutController>(
            SurfaceLayoutController(registry),
            tag: registry.surfaceKey,
            permanent: true,
          );

    // Contextual rather than global: rearranging the overview is only an option
    // while the overview is the thing on screen. Registered through the palette
    // that already exists rather than relying on a clinician noticing a small
    // icon button.
    CommandRegistryService.to.registerProvider(_commandScope, (context) {
      if (_layoutCtrl.editMode.value) return const [];
      final blocked = _layoutCtrl.editBlockedReason;
      return [
        CommandItem(
          id: 'customise-encounter-overview',
          title: 'Customise Overview layout',
          subtitle:
              blocked ??
              'Reorder, resize or remove the cards on this patient\'s overview',
          icon: LucideIcons.layoutGrid,
          category: CommandCategory.contextual,
          keywords: const [
            'layout',
            'arrange',
            'rearrange',
            'widgets',
            'cards',
            'overview',
            'customise',
            'customize',
            'personalise',
          ],
          onExecute: _layoutCtrl.enterEdit,
        ),
      ];
    });
  }

  static const String _commandScope = 'encounter_overview_surface';

  @override
  void dispose() {
    CommandRegistryService.to.unregisterProvider(_commandScope);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registry = EncounterOverviewWidgets.instance;
    final args = EncounterOverviewArgs(
      patient: widget.patient,
      encounter: widget.encounter,
      canEdit: widget.canEdit,
      patientCtrl: widget.patientCtrl,
      authCtrl: widget.authCtrl,
      timelineEvents: widget.timelineEvents,
      onGoToTab: widget.onGoToTab,
      actions: widget.actions,
      plans: widget.plans,
    );

    // This tab owns its own scrolling, so the Done pill below can sit against the
    // viewport rather than against the end of the content. The 16px padding and
    // the 1400 cap are the same envelope the chart used to wrap it in.
    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SurfaceLayoutNotice(controller: _layoutCtrl),
                  SurfaceNewWidgetNotice(controller: _layoutCtrl),
                  SurfaceCustomiseButton(controller: _layoutCtrl),
                  SurfaceEditBar(
                    controller: _layoutCtrl,
                    onAddWidget: () => showSurfaceGallery<EncounterOverviewArgs>(
                      context: context,
                      registry: registry,
                      controller: _layoutCtrl,
                      // The gallery needs these to answer "is there anything in
                      // this one right now" — it reads visibleWhen, never a body.
                      args: args,
                      currentRoleId: widget.authCtrl.user.value?.role,
                    ),
                  ),
                  // Reads only the arrangement. The chart above rebuilds on
                  // every vitals, orders and administrations tick; none of those
                  // change a layout, so this Obx must not be given a reason to
                  // care about them.
                  //
                  // Edit mode is deliberately *not* read here. The grid reads it
                  // itself, under its own Obx — an earlier version of this
                  // comment claimed this one covered it, and it did not, so
                  // entering edit mode changed nothing until something else
                  // rebuilt the subtree.
                  Obx(
                    () => SurfaceGrid<EncounterOverviewArgs>(
                      registry: registry,
                      args: args,
                      controller: _layoutCtrl,
                      placements: _layoutCtrl.layout.value.placements,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SurfaceEditDonePill(controller: _layoutCtrl),
      ],
    );
  }
}
