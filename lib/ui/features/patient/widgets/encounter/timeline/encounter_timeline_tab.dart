import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../controllers/encounter_tab_memory.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/app_permissions.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../generate_document_dialog.dart';
import '../../../controllers/patient_controller.dart';
import '../../../models/encounter_timeline_models.dart';
import '../encounter_detail_shared.dart';
import '../encounter_order_dialogs.dart';
import 'encounter_clinical_entry_card.dart';
import 'encounter_order_timeline_cards.dart';
import 'encounter_surgical_card.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// The whole encounter in one chronological column: notes, orders, results,
/// drugs given, vitals taken.
///
/// The filter along the top is the point of the tab. Everything that happened
/// is here, which is too much to read at once, so a clinician narrows to the
/// one kind of event they came looking for.
class EncounterTimelineTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final List<EncounterEventItem> events;
  final bool canEdit;
  final PatientController patientCtrl;
  final AuthController authCtrl;
  final void Function(EncounterTab)? onGoToTab;

  const EncounterTimelineTab({
    super.key,
    required this.patient,
    required this.encounter,
    required this.events,
    required this.canEdit,
    required this.patientCtrl,
    required this.authCtrl,
    this.onGoToTab,
  });

  @override
  State<EncounterTimelineTab> createState() => _EncounterTimelineTabState();
}

class _EncounterTimelineTabState extends State<EncounterTimelineTab> {
  /// Which kind of event the column is showing. It lives here rather than in
  /// the chart so that moving to another tab and back leaves the filter where
  /// the clinician set it — and it starts where this encounter's timeline
  /// was last left on this device.
  late final RxString selectedTimelineFilter =
      EncounterTabMemory.loadTimelineFilter(widget.encounter.id).obs;

  void _setFilter(String key) {
    selectedTimelineFilter.value = key;
    EncounterTabMemory.saveTimelineFilter(widget.encounter.id, key);
  }

  /// The feed scrolls itself now, so the position is ours to hold.
  ///
  /// Changing the filter rebuilds the scroll view; without a controller of
  /// our own that would hand the clinician back to the top of the timeline
  /// every time they narrowed it. It starts where this encounter's feed was
  /// last left on this device; an offset past the end is clamped on attach.
  late final ScrollController _feedScrollController = ScrollController(
    initialScrollOffset: EncounterTabMemory.loadTimelineScroll(
      widget.encounter.id,
    ),
  );

  /// Scrolling is continuous; the memory is written once it settles.
  Timer? _scrollSaveTimer;

  @override
  void initState() {
    super.initState();
    _feedScrollController.addListener(_onScrolled);
  }

  void _onScrolled() {
    _scrollSaveTimer?.cancel();
    _scrollSaveTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || !_feedScrollController.hasClients) return;
      EncounterTabMemory.saveTimelineScroll(
        widget.encounter.id,
        _feedScrollController.offset,
      );
    });
  }

  @override
  void dispose() {
    _scrollSaveTimer?.cancel();
    _feedScrollController.dispose();
    super.dispose();
  }

  Patient get patient => widget.patient;
  ClinicalService get encounter => widget.encounter;
  List<EncounterEventItem> get events => widget.events;
  bool get canEdit => widget.canEdit;
  PatientController get patientCtrl => widget.patientCtrl;
  AuthController get authCtrl => widget.authCtrl;

  /// Whether [e] belongs under [filter]; 'all' takes everything.
  ///
  /// One predicate answers both for the count on a chip and for what the
  /// feed shows, so a chip cannot promise a number the list below it then
  /// disagrees with. These were two parallel copies of the same eight
  /// conditions.
  static bool _matchesFilter(EncounterEventItem e, String filter) {
    switch (filter) {
      case 'notes':
        return e.type == TimelineEventType.clinicalEntry ||
            e.type == TimelineEventType.initialAssessment ||
            e.type == TimelineEventType.consultation ||
            e.type == TimelineEventType.progressNote;
      case 'diagnosis':
        return e.type == TimelineEventType.diagnosis;
      case 'plan':
        return e.type == TimelineEventType.plan;
      case 'medications':
        return e.type == TimelineEventType.medicationOrdered ||
            e.type == TimelineEventType.medicationAdministered ||
            (e.type == TimelineEventType.action &&
                e.action?.actionCategory == ActionCategory.medication);
      case 'labs':
        return e.type == TimelineEventType.lab ||
            e.type == TimelineEventType.labOrdered ||
            e.type == TimelineEventType.labResult ||
            (e.type == TimelineEventType.action &&
                e.action?.actionCategory == ActionCategory.laboratory);
      case 'radiology':
        return e.type == TimelineEventType.radiology ||
            e.type == TimelineEventType.imaging ||
            (e.type == TimelineEventType.action &&
                e.action?.actionCategory == ActionCategory.radiology);
      case 'surgeries':
        return e.type == TimelineEventType.surgery ||
            e.type == TimelineEventType.procedure ||
            (e.type == TimelineEventType.action &&
                e.action?.actionCategory == ActionCategory.surgery);
      case 'vitals':
        return e.type == TimelineEventType.vitalSigns;
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    // One walk of the list for all eight chip counts. It was eight.
    var clinicalNotesCount = 0;
    var diagnosisCount = 0;
    var planCount = 0;
    var medsCount = 0;
    var labsCount = 0;
    var radiologyCount = 0;
    var surgeriesCount = 0;
    var vitalsCount = 0;
    for (final e in events) {
      if (_matchesFilter(e, 'notes')) clinicalNotesCount++;
      if (_matchesFilter(e, 'diagnosis')) diagnosisCount++;
      if (_matchesFilter(e, 'plan')) planCount++;
      if (_matchesFilter(e, 'medications')) medsCount++;
      if (_matchesFilter(e, 'labs')) labsCount++;
      if (_matchesFilter(e, 'radiology')) radiologyCount++;
      if (_matchesFilter(e, 'surgeries')) surgeriesCount++;
      if (_matchesFilter(e, 'vitals')) vitalsCount++;
    }

    // One Obx for the whole tab, where there were two reading the same
    // filter. Rebuilding the scroll view is cheap now that the feed under
    // it is lazy, and the controller below keeps the scroll offset across
    // that rebuild.
    return Obx(() {
      final filter = selectedTimelineFilter.value;
      final filteredEvents = filter == 'all'
          ? events
          : events.where((e) => _matchesFilter(e, filter)).toList();

      return SizedBox(
        width: double.infinity,
        child: AppCard(
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: AppRadius.cardAll,
            child: CustomScrollView(
              // The chart's own, so that changing the filter - which rebuilds
              // everything below - does not drop the clinician back to the top.
              controller: _feedScrollController,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.smPlus,
                    AppSpacing.lg,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // UNIFIED CLINICAL TIMELINE TOOLBAR
                        LayoutBuilder(
                          builder: (context, toolbarConstraints) {
                            // Large text needs the room a narrower toolbar would.
                            final isNarrow =
                                toolbarConstraints.maxWidth /
                                    AppDimensions.textFactor(context) <
                                800;

                            final filterChipsWidget = SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _buildFilterChip(
                                    'all',
                                    'All (${events.length})',
                                    filter,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  _buildFilterChip(
                                    'notes',
                                    'Notes ($clinicalNotesCount)',
                                    filter,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  _buildFilterChip(
                                    'diagnosis',
                                    'Diagnoses ($diagnosisCount)',
                                    filter,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  _buildFilterChip(
                                    'plan',
                                    'Plans ($planCount)',
                                    filter,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  _buildFilterChip(
                                    'medications',
                                    'Meds ($medsCount)',
                                    filter,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  _buildFilterChip(
                                    'labs',
                                    'Labs ($labsCount)',
                                    filter,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  _buildFilterChip(
                                    'radiology',
                                    'Radiology ($radiologyCount)',
                                    filter,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  _buildFilterChip(
                                    'surgeries',
                                    'Surgeries ($surgeriesCount)',
                                    filter,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  _buildFilterChip(
                                    'vitals',
                                    'Vitals ($vitalsCount)',
                                    filter,
                                  ),
                                ],
                              ),
                            );

                            final actionsWidget = Wrap(
                              spacing: AppSpacing.xsPlus,
                              runSpacing: AppSpacing.xsPlus,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                // Dedicated Notes Tab Shortcut
                                if (widget.onGoToTab != null)
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        widget.onGoToTab!(EncounterTab.notes),
                                    icon: const Icon(
                                      LucideIcons.fileText,
                                      size: AppDimensions.iconXs,
                                    ),
                                    label: Text(
                                      'Notes Workspace',
                                      style: AppTypography.label.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: colors.accent,
                                      side: BorderSide(color: colors.accent),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.smPlus,
                                        vertical: AppSpacing.xsPlus,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      shape: const RoundedRectangleBorder(
                                        borderRadius: AppRadius.badgeAll,
                                      ),
                                    ),
                                  ),

                                // Order & Procedure Menu. Every item opens the plan form.
                                // Not on a closed visit (canEdit).
                                if (canEdit &&
                                    authCtrl.can(
                                      AppPermissions.createClinicalPlan,
                                    ))
                                  PopupMenuButton<String>(
                                    tooltip: 'Order / Procedure',
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.smPlus,
                                        vertical: AppSpacing.xsPlus,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.accent,
                                        borderRadius: AppRadius.badgeAll,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            LucideIcons.plus,
                                            size: AppDimensions.iconXs,
                                            color: colors.onAccent,
                                          ),
                                          const SizedBox(width: AppSpacing.xs),
                                          Flexible(
                                            child: Text(
                                              'Order / Procedure',
                                              style: AppTypography.label
                                                  .copyWith(
                                                    color: colors.onAccent,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                            ),
                                          ),
                                          const SizedBox(width: AppSpacing.xxs),
                                          Icon(
                                            LucideIcons.chevronDown,
                                            size: AppDimensions.iconXs,
                                            color: colors.onAccent,
                                          ),
                                        ],
                                      ),
                                    ),
                                    onSelected: (val) {
                                      if (!canEdit) {
                                        showEncounterPermissionDenied();
                                        return;
                                      }
                                      if (val == 'lab') {
                                        showEncounterRequestLabDialog(
                                          context,
                                          patientCtrl,
                                          encounter,
                                        );
                                      } else if (val == 'rad') {
                                        showEncounterRequestRadiologyDialog(
                                          context,
                                          patientCtrl,
                                          encounter,
                                        );
                                      } else if (val == 'med') {
                                        showEncounterPrescribeMedicationDialog(
                                          context,
                                          patientCtrl,
                                          encounter,
                                        );
                                      } else if (val == 'surgery') {
                                        showEncounterAddSurgeryDialog(
                                          context,
                                          patient,
                                          encounter,
                                        );
                                      } else if (val == 'plan') {
                                        showEncounterClinicalPlanDialog(
                                          context,
                                          patientCtrl,
                                          encounter,
                                        );
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      _menuItem(
                                        'plan',
                                        LucideIcons.clipboardCheck,
                                        AppTheme.action,
                                        'Clinical Plan & Orders',
                                      ),
                                      _menuItem(
                                        'lab',
                                        LucideIcons.flaskConical,
                                        AppPalette.violet500,
                                        'Order Lab Test',
                                      ),
                                      _menuItem(
                                        'rad',
                                        LucideIcons.fileImage,
                                        AppPalette.sky600,
                                        'Order Radiology Scan',
                                      ),
                                      _menuItem(
                                        'med',
                                        LucideIcons.pill,
                                        AppPalette.emerald600,
                                        'Prescribe Medication',
                                      ),
                                      if (encounter.type != ServiceType.er)
                                        _menuItem(
                                          'surgery',
                                          LucideIcons.scissors,
                                          AppPalette.teal600,
                                          'Schedule Surgery',
                                        ),
                                    ],
                                  ),

                                // Generate Document
                                IconButton(
                                  tooltip: 'Generate Document',
                                  icon: const Icon(
                                    LucideIcons.fileText,
                                    size: AppDimensions.iconSm,
                                  ),
                                  color: _documentHue,
                                  style: IconButton.styleFrom(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.xsPlus,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    side: BorderSide(
                                      color: AppColors.tintBorder(_documentHue),
                                    ),
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: AppRadius.badgeAll,
                                    ),
                                  ),
                                  onPressed: () {
                                    GenerateDocumentDialog.show(
                                      context: context,
                                      encounter: encounter,
                                      patient: patient,
                                      entries: PatientScope.sessionOrFocused(
                                        context,
                                      ).selectedEncounterClinicalEntries,
                                    );
                                  },
                                ),
                              ],
                            );

                            if (isNarrow) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  actionsWidget,
                                  const SizedBox(height: AppSpacing.sm),
                                  filterChipsWidget,
                                ],
                              );
                            }

                            return Row(
                              children: [
                                Expanded(child: filterChipsWidget),
                                const SizedBox(width: AppSpacing.smPlus),
                                actionsWidget,
                              ],
                            );
                          },
                        ),

                        const SizedBox(height: AppSpacing.sm),
                        const Divider(height: 1),
                        const SizedBox(height: AppSpacing.smPlus),
                      ],
                    ),
                  ),
                ),

                // TIMELINE CONTENT FEED
                //
                // Built on demand. As a Column it built every event on the
                // chart on every rebuild: fine for a short ER visit, and the
                // reason a long admission crawled.
                if (filteredEvents.isEmpty)
                  const SliverPadding(
                    padding: _feedPadding,
                    sliver: SliverToBoxAdapter(
                      child: AppInset(
                        padding: EdgeInsets.zero,
                        child: AppEmptyState(
                          icon: LucideIcons.clipboard,
                          title: 'No Events Logged in this Category',
                          message:
                              'Use the action buttons above to log clinical notes, order laboratory/radiology tests, or schedule surgeries.',
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: _feedPadding,
                    sliver: SliverList.builder(
                      itemCount: filteredEvents.length,
                      itemBuilder: (context, index) {
                        final item = filteredEvents[index];
                        final isLast = index == filteredEvents.length - 1;
                        return RepaintBoundary(
                          key: ValueKey('tl_${item.id}'),
                          child: _buildUnifiedTimelineItemNode(
                            context,
                            patient,
                            encounter,
                            item,
                            isLast,
                            canEdit,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    });
  }

  /// Around the feed, below the toolbar.
  static const _feedPadding = EdgeInsets.fromLTRB(
    AppSpacing.lgPlus,
    0,
    AppSpacing.lgPlus,
    AppSpacing.lgPlus,
  );

  /// Documents' hue, a category's, on the Generate Document button.
  static const _documentHue = AppPalette.indigo500;

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    Color hue,
    String label,
  ) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: AppDimensions.iconSm, color: hue),
          const SizedBox(width: AppSpacing.sm),
          Flexible(child: Text(label)),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String key, String label, String activeKey) {
    final colors = context.colors;
    final bool isActive = key == activeKey;
    return ChoiceChip(
      label: Text(
        label,
        style: AppTypography.label.copyWith(
          fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
          color: isActive ? colors.onAccent : colors.textSecondary,
        ),
      ),
      selected: isActive,
      color: AppChip.fill(
        context,
        selected: colors.accent,
        unselected: colors.fill,
      ),
      side: BorderSide(color: isActive ? colors.accent : colors.border),
      shape: const StadiumBorder(),
      onSelected: (selected) {
        if (selected) {
          _setFilter(key);
        }
      },
    );
  }

  Widget _buildGenericEventCard(
    BuildContext context,
    EncounterEventItem item,
    IconData icon,
    Color color,
  ) {
    final colors = context.colors;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(item.date);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: AppCard(
        borderColor: AppColors.tintBorder(color),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSectionHeader(
              icon: icon,
              color: color,
              tintTitle: false,
              title: item.title ?? 'Clinical Event',
              subtitle: dateStr,
              trailing: item.statusText != null && item.statusText!.isNotEmpty
                  ? AppBadge(
                      label: item.statusText!.toUpperCase(),
                      color: color,
                    )
                  : null,
            ),
            if (item.subtitle != null && item.subtitle!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.smPlus),
              Text(item.subtitle!, style: context.text.body),
            ],
            if (item.authorName != null && item.authorName!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Icon(
                    LucideIcons.user,
                    size: AppDimensions.iconXs,
                    color: colors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      item.authorName!,
                      style: context.text.bodySmall.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildUnifiedTimelineItemNode(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    EncounterEventItem item,
    bool isLast,
    bool canEdit,
  ) {
    switch (item.type) {
      case TimelineEventType.encounterStarted:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.playCircle,
          const Color(0xFF3B82F6),
        );

      case TimelineEventType.initialAssessment:
        if (item.clinicalEntry != null) {
          return buildEncounterClinicalEntryNode(
            context,
            patient,
            encounter,
            item.clinicalEntry!,
            isLast,
            canEdit,
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.clipboardCheck,
          AppPalette.indigo500,
        );

      case TimelineEventType.vitalSigns:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.activity,
          AppPalette.pink500,
        );

      case TimelineEventType.diagnosis:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.stethoscope,
          AppPalette.red500,
        );

      case TimelineEventType.medicationOrdered:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.pill,
          AppPalette.emerald500,
        );

      case TimelineEventType.medicationAdministered:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.syringe,
          AppPalette.emerald600,
        );

      case TimelineEventType.labOrdered:
      case TimelineEventType.lab:
        if (item.lab != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.flaskConical,
            color: AppPalette.violet500,
            isLast: isLast,
            child: buildEncounterLabTimelineCard(context, item.lab!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.flaskConical,
          AppPalette.violet500,
        );

      case TimelineEventType.labResult:
        if (item.lab != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.checkCheck,
            color: AppPalette.violet600,
            isLast: isLast,
            child: buildEncounterLabTimelineCard(context, item.lab!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.checkCheck,
          AppPalette.violet600,
        );

      case TimelineEventType.imaging:
      case TimelineEventType.radiology:
        if (item.radiology != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.fileImage,
            color: AppPalette.sky600,
            isLast: isLast,
            child: buildEncounterRadiologyTimelineCard(
              context,
              item.radiology!,
            ),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.fileImage,
          AppPalette.sky600,
        );

      case TimelineEventType.consultation:
        if (item.action != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.userCheck,
            color: AppPalette.amber500,
            isLast: isLast,
            child: buildEncounterActionTimelineCard(context, item.action!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.userCheck,
          AppPalette.amber500,
        );

      case TimelineEventType.procedure:
      case TimelineEventType.surgery:
        if (item.surgery != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.scissors,
            color: AppPalette.teal600,
            isLast: isLast,
            child: buildEncounterSurgicalCard(
              context,
              item.surgery!,
              canEdit,
              patient,
              encounter,
            ),
          );
        } else if (item.action != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.scissors,
            color: AppPalette.teal600,
            isLast: isLast,
            child: buildEncounterActionTimelineCard(context, item.action!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.scissors,
          AppPalette.teal600,
        );

      case TimelineEventType.progressNote:
      case TimelineEventType.clinicalEntry:
        if (item.clinicalEntry != null) {
          return buildEncounterClinicalEntryNode(
            context,
            patient,
            encounter,
            item.clinicalEntry!,
            isLast,
            canEdit,
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.fileText,
          AppPalette.slate500,
        );

      case TimelineEventType.plan:
        if (item.plan != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: item.plan!.planType.icon,
            color: item.plan!.planType.color,
            isLast: isLast,
            child: buildEncounterPlanTimelineCard(context, item.plan!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.target,
          AppPalette.orange500,
        );

      case TimelineEventType.discharge:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.doorOpen,
          AppPalette.emerald500,
        );

      case TimelineEventType.action:
        if (item.action != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: item.action!.actionCategory.icon,
            color: item.action!.actionCategory.color,
            isLast: isLast,
            child: buildEncounterActionTimelineCard(context, item.action!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.checkSquare,
          AppPalette.indigo500,
        );
    }
  }
}
