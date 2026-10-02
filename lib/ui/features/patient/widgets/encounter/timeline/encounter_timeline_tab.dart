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
    final isDark = Theme.of(context).brightness == Brightness.dark;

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

      return Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: CustomScrollView(
          // The chart's own, so that changing the filter - which rebuilds
          // everything below - does not drop the clinician back to the top.
          controller: _feedScrollController,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // UNIFIED CLINICAL TIMELINE TOOLBAR
                    LayoutBuilder(
                      builder: (context, toolbarConstraints) {
                        final isNarrow = toolbarConstraints.maxWidth < 800;

                        final filterChipsWidget = SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _buildFilterChip(
                                'all',
                                'All (${events.length})',
                                filter,
                                isDark,
                              ),
                              const SizedBox(width: 6),
                              _buildFilterChip(
                                'notes',
                                'Notes ($clinicalNotesCount)',
                                filter,
                                isDark,
                              ),
                              const SizedBox(width: 6),
                              _buildFilterChip(
                                'diagnosis',
                                'Diagnoses ($diagnosisCount)',
                                filter,
                                isDark,
                              ),
                              const SizedBox(width: 6),
                              _buildFilterChip(
                                'plan',
                                'Plans ($planCount)',
                                filter,
                                isDark,
                              ),
                              const SizedBox(width: 6),
                              _buildFilterChip(
                                'medications',
                                'Meds ($medsCount)',
                                filter,
                                isDark,
                              ),
                              const SizedBox(width: 6),
                              _buildFilterChip(
                                'labs',
                                'Labs ($labsCount)',
                                filter,
                                isDark,
                              ),
                              const SizedBox(width: 6),
                              _buildFilterChip(
                                'radiology',
                                'Radiology ($radiologyCount)',
                                filter,
                                isDark,
                              ),
                              const SizedBox(width: 6),
                              _buildFilterChip(
                                'surgeries',
                                'Surgeries ($surgeriesCount)',
                                filter,
                                isDark,
                              ),
                              const SizedBox(width: 6),
                              _buildFilterChip(
                                'vitals',
                                'Vitals ($vitalsCount)',
                                filter,
                                isDark,
                              ),
                            ],
                          ),
                        );

                        final actionsWidget = Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Dedicated Notes Tab Shortcut
                            if (widget.onGoToTab != null)
                              OutlinedButton.icon(
                                onPressed: () =>
                                    widget.onGoToTab!(EncounterTab.notes),
                                icon: const Icon(
                                  LucideIcons.fileText,
                                  size: 13,
                                ),
                                label: const Text(
                                  'Notes Workspace',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF0D9488),
                                  side: const BorderSide(
                                    color: Color(0xFF0D9488),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                            const SizedBox(width: 6),

                            // Order & Procedure Menu. Every item opens the plan form.
                            if (authCtrl.can(AppPermissions.createClinicalPlan))
                              PopupMenuButton<String>(
                                tooltip: 'Order / Procedure',
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0D9488),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.plus,
                                        size: 13,
                                        color: Colors.white,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Order / Procedure',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      SizedBox(width: 2),
                                      Icon(
                                        LucideIcons.chevronDown,
                                        size: 12,
                                        color: Colors.white,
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
                                  const PopupMenuItem(
                                    value: 'plan',
                                    child: Row(
                                      children: [
                                        Icon(
                                          LucideIcons.clipboardCheck,
                                          size: 16,
                                          color: AppTheme.action,
                                        ),
                                        SizedBox(width: 8),
                                        Text('Clinical Plan & Orders'),
                                      ],
                                    ),
                                  ),
                                  const PopupMenuItem(
                                    value: 'lab',
                                    child: Row(
                                      children: [
                                        Icon(
                                          LucideIcons.flaskConical,
                                          size: 16,
                                          color: Color(0xFF8B5CF6),
                                        ),
                                        SizedBox(width: 8),
                                        Text('Order Lab Test'),
                                      ],
                                    ),
                                  ),
                                  const PopupMenuItem(
                                    value: 'rad',
                                    child: Row(
                                      children: [
                                        Icon(
                                          LucideIcons.fileImage,
                                          size: 16,
                                          color: Color(0xFF0284C7),
                                        ),
                                        SizedBox(width: 8),
                                        Text('Order Radiology Scan'),
                                      ],
                                    ),
                                  ),
                                  const PopupMenuItem(
                                    value: 'med',
                                    child: Row(
                                      children: [
                                        Icon(
                                          LucideIcons.pill,
                                          size: 16,
                                          color: Color(0xFF059669),
                                        ),
                                        SizedBox(width: 8),
                                        Text('Prescribe Medication'),
                                      ],
                                    ),
                                  ),
                                  if (encounter.type != ServiceType.er)
                                    const PopupMenuItem(
                                      value: 'surgery',
                                      child: Row(
                                        children: [
                                          Icon(
                                            LucideIcons.scissors,
                                            size: 16,
                                            color: Color(0xFF0D9488),
                                          ),
                                          SizedBox(width: 8),
                                          Text('Schedule Surgery'),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            const SizedBox(width: 6),

                            // Generate Document
                            IconButton(
                              tooltip: 'Generate Document',
                              icon: const Icon(LucideIcons.fileText, size: 15),
                              color: const Color(0xFF6366F1),
                              style: IconButton.styleFrom(
                                padding: const EdgeInsets.all(6),
                                visualDensity: VisualDensity.compact,
                                side: BorderSide(
                                  color: const Color(
                                    0xFF6366F1,
                                  ).withValues(alpha: 0.4),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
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
                              const SizedBox(height: 8),
                              filterChipsWidget,
                            ],
                          );
                        }

                        return Row(
                          children: [
                            Expanded(child: filterChipsWidget),
                            const SizedBox(width: 10),
                            actionsWidget,
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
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
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                sliver: SliverToBoxAdapter(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          LucideIcons.clipboard,
                          size: 40,
                          color: Colors.grey[400],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No Events Logged in this Category',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Use the action buttons above to log clinical notes, order laboratory/radiology tests, or schedule surgeries.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                sliver: SliverList.builder(
                  itemCount: filteredEvents.length,
                  itemBuilder: (context, index) {
                    final item = filteredEvents[index];
                    final isLast = index == filteredEvents.length - 1;
                    return RepaintBoundary(
                      key: ValueKey('tl_${item.id}_$index'),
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
      );
    });
  }

  Widget _buildFilterChip(
    String key,
    String label,
    String activeKey,
    bool isDark,
  ) {
    final bool isActive = key == activeKey;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
          color: isActive
              ? Colors.white
              : (isDark ? Colors.grey[300] : const Color(0xFF475569)),
        ),
      ),
      selected: isActive,
      color: AppChip.fill(context, selected: const Color(0xFF6366F1), unselected: isDark
          ? const Color(0xFF0F172A)
          : const Color(0xFFF1F5F9)),
      side: BorderSide(
        color: isActive
            ? const Color(0xFF6366F1)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(item.date);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title ?? 'Clinical Event',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dateStr,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark
                            ? Colors.grey[400]
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              if (item.statusText != null && item.statusText!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    item.statusText!.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
            ],
          ),
          if (item.subtitle != null && item.subtitle!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              item.subtitle!,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[300] : const Color(0xFF334155),
              ),
            ),
          ],
          if (item.authorName != null && item.authorName!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  LucideIcons.user,
                  size: 13,
                  color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                ),
                const SizedBox(width: 4),
                Text(
                  item.authorName!,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ],
        ],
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
          const Color(0xFF6366F1),
        );

      case TimelineEventType.vitalSigns:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.activity,
          const Color(0xFFEC4899),
        );

      case TimelineEventType.diagnosis:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.stethoscope,
          const Color(0xFFEF4444),
        );

      case TimelineEventType.medicationOrdered:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.pill,
          const Color(0xFF10B981),
        );

      case TimelineEventType.medicationAdministered:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.syringe,
          const Color(0xFF059669),
        );

      case TimelineEventType.labOrdered:
      case TimelineEventType.lab:
        if (item.lab != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.flaskConical,
            color: const Color(0xFF8B5CF6),
            isLast: isLast,
            child: buildEncounterLabTimelineCard(context, item.lab!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.flaskConical,
          const Color(0xFF8B5CF6),
        );

      case TimelineEventType.labResult:
        if (item.lab != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.checkCheck,
            color: const Color(0xFF7C3AED),
            isLast: isLast,
            child: buildEncounterLabTimelineCard(context, item.lab!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.checkCheck,
          const Color(0xFF7C3AED),
        );

      case TimelineEventType.imaging:
      case TimelineEventType.radiology:
        if (item.radiology != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.fileImage,
            color: const Color(0xFF0284C7),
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
          const Color(0xFF0284C7),
        );

      case TimelineEventType.consultation:
        if (item.action != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.userCheck,
            color: const Color(0xFFF59E0B),
            isLast: isLast,
            child: buildEncounterActionTimelineCard(context, item.action!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.userCheck,
          const Color(0xFFF59E0B),
        );

      case TimelineEventType.procedure:
      case TimelineEventType.surgery:
        if (item.surgery != null) {
          return buildEncounterTimelineWrapperNode(
            context: context,
            icon: LucideIcons.scissors,
            color: const Color(0xFF0D9488),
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
            color: const Color(0xFF0D9488),
            isLast: isLast,
            child: buildEncounterActionTimelineCard(context, item.action!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.scissors,
          const Color(0xFF0D9488),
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
          const Color(0xFF64748B),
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
          const Color(0xFFF97316),
        );

      case TimelineEventType.discharge:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.doorOpen,
          const Color(0xFF10B981),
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
          const Color(0xFF6366F1),
        );
    }
  }
}
