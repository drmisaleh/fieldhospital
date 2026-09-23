import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/app_permissions.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/clinical_entry.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../generate_document_dialog.dart';
import '../../clinical_entry_form_dialog.dart';
import '../../../controllers/patient_controller.dart';
import '../../../models/encounter_timeline_models.dart';
import '../encounter_detail_shared.dart';
import '../encounter_order_dialogs.dart';
import 'encounter_clinical_entry_card.dart';
import 'encounter_order_timeline_cards.dart';
import 'encounter_surgical_card.dart';
import '../../clinical_note_composer_sheet.dart';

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

  const EncounterTimelineTab({
    super.key,
    required this.patient,
    required this.encounter,
    required this.events,
    required this.canEdit,
    required this.patientCtrl,
    required this.authCtrl,
  });

  @override
  State<EncounterTimelineTab> createState() => _EncounterTimelineTabState();
}

class _EncounterTimelineTabState extends State<EncounterTimelineTab> {
  /// Which kind of event the column is showing. It lives here rather than in
  /// the chart so that moving to another tab and back leaves the filter where
  /// the clinician set it.
  final RxString selectedTimelineFilter = 'all'.obs;

  /// The feed scrolls itself now, so the position is ours to hold.
  ///
  /// Changing the filter rebuilds the scroll view; without a controller of
  /// our own that would hand the clinician back to the top of the timeline
  /// every time they narrowed it.
  final ScrollController _feedScrollController = ScrollController();

  @override
  void dispose() {
    _feedScrollController.dispose();
    super.dispose();
  }

  Patient get patient => widget.patient;
  ClinicalService get encounter => widget.encounter;
  List<EncounterEventItem> get events => widget.events;
  bool get canEdit => widget.canEdit;
  PatientController get patientCtrl => widget.patientCtrl;
  AuthController get authCtrl => widget.authCtrl;

  void _openNewSmartNote(BuildContext context) {
    final user = authCtrl.user.value;
    final draft = ClinicalEntry(
      id: '',
      encounterId: encounter.id,
      patientId: patient.id,
      type: ClinicalEntryType.genericNote,
      authorId: user?.uid ?? 'clinician',
      authorName: user?.displayName ?? 'Clinician',
      authorRole: user?.role ?? 'doctor',
      status: ClinicalNoteStatus.draft,
      createdAt: DateTime.now(),
      genericNote: GenericNoteData(
        title: 'Clinical Progress Note',
        content: '',
      ),
    );
    ClinicalNoteComposerSheet.show(
      context: context,
      note: draft,
    );
  }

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
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // TITLE & ACTION TOOLBAR
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                LucideIcons.history,
                                color: Color(0xFF6366F1),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Clinical Timeline',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                                Text(
                                  'Integrated chronological record of clinical entries, orders & procedures',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? Colors.grey[400]
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),

                        // ACTION BUTTONS
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            // Compose Free-text Note with SmartTools
                            FilledButton.icon(
                              key: const Key('btn-compose-smart-note'),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0D9488), // Medical Teal
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              icon: const Icon(LucideIcons.penLine, size: 15),
                              label: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Compose Note',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  SizedBox(width: 4),
                                  Icon(LucideIcons.sparkles, size: 13),
                                ],
                              ),
                              onPressed: () {
                                if (!canEdit) {
                                  showEncounterPermissionDenied();
                                  return;
                                }
                                _openNewSmartNote(context);
                              },
                            ),

                            // Clinical Note Entry Menu
                            PopupMenuButton<ClinicalEntryType>(
                              icon: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF6366F1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.stethoscope,
                                      size: 15,
                                      color: Colors.white,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      '+ Clinical Entry',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    SizedBox(width: 4),
                                    Icon(
                                      LucideIcons.chevronDown,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ],
                                ),
                              ),
                              onSelected: (entryType) {
                                if (!canEdit) {
                                  showEncounterPermissionDenied();
                                  return;
                                }
                                ClinicalEntryFormDialog.show(
                                  context: context,
                                  encounter: encounter,
                                  patient: patient,
                                  entryType: entryType,
                                );
                              },
                              itemBuilder: (context) => [
                                const PopupMenuItem(
                                  value: ClinicalEntryType.initialAssessment,
                                  child: Row(
                                    children: [
                                      Icon(
                                        LucideIcons.stethoscope,
                                        size: 16,
                                        color: Color(0xFF6366F1),
                                      ),
                                      SizedBox(width: 8),
                                      Text('Initial Assessment'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: ClinicalEntryType.fullHxEx,
                                  child: Row(
                                    children: [
                                      Icon(
                                        LucideIcons.clipboardCheck,
                                        size: 16,
                                        color: Color(0xFF2563EB),
                                      ),
                                      SizedBox(width: 8),
                                      Text('Full Hx & Ex'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: ClinicalEntryType.diagnosis,
                                  child: Row(
                                    children: [
                                      Icon(
                                        LucideIcons.activity,
                                        size: 16,
                                        color: Color(0xFF8B5CF6),
                                      ),
                                      SizedBox(width: 8),
                                      Text('Diagnosis'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: ClinicalEntryType.consultation,
                                  child: Row(
                                    children: [
                                      Icon(
                                        LucideIcons.userCheck,
                                        size: 16,
                                        color: Color(0xFF0284C7),
                                      ),
                                      SizedBox(width: 8),
                                      Text('Consultation'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: ClinicalEntryType.clinicalProgress,
                                  child: Row(
                                    children: [
                                      Icon(
                                        LucideIcons.trendingUp,
                                        size: 16,
                                        color: Color(0xFF3B82F6),
                                      ),
                                      SizedBox(width: 8),
                                      Text('Clinical Progress Note'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: ClinicalEntryType.nurseProgress,
                                  child: Row(
                                    children: [
                                      Icon(
                                        LucideIcons.heartPulse,
                                        size: 16,
                                        color: Color(0xFFEC4899),
                                      ),
                                      SizedBox(width: 8),
                                      Text('Nurse Progress Note'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: ClinicalEntryType.genericNote,
                                  child: Row(
                                    children: [
                                      Icon(
                                        LucideIcons.fileText,
                                        size: 16,
                                        color: Color(0xFFF59E0B),
                                      ),
                                      SizedBox(width: 8),
                                      Text('Generic Note'),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            // Order & Procedure Menu. Every item opens the plan form.
                            if (authCtrl.can(AppPermissions.createClinicalPlan))
                            PopupMenuButton<String>(
                              icon: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0D9488),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(LucideIcons.plus, size: 15, color: Colors.white),
                                    SizedBox(width: 6),
                                    Text(
                                      '+ Order / Procedure',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    SizedBox(width: 4),
                                    Icon(
                                      LucideIcons.chevronDown,
                                      size: 14,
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
                                  showEncounterRequestLabDialog(context, patientCtrl, encounter);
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
                                  showEncounterAddSurgeryDialog(context, patient, encounter);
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
                                        color: Color(0xFF2563EB),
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

                            // Generate Document
                            OutlinedButton.icon(
                              onPressed: () {
                                GenerateDocumentDialog.show(
                                  context: context,
                                  encounter: encounter,
                                  patient: patient,
                                  entries: PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries,
                                );
                              },
                              icon: const Icon(LucideIcons.fileText, size: 16),
                              label: const Text('Generate Document'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF6366F1),
                                side: const BorderSide(color: Color(0xFF6366F1)),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),


                    const SizedBox(height: 16),

                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterChip(
                            'all',
                            'All (${events.length})',
                            filter,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'notes',
                            'Clinical Notes ($clinicalNotesCount)',
                            filter,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'diagnosis',
                            'Diagnoses ($diagnosisCount)',
                            filter,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'plan',
                            'Action Plans ($planCount)',
                            filter,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'medications',
                            'Medications ($medsCount)',
                            filter,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip('labs', 'Labs ($labsCount)', filter, isDark),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'radiology',
                            'Radiology ($radiologyCount)',
                            filter,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'surgeries',
                            'Surgeries ($surgeriesCount)',
                            filter,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'vitals',
                            'Vital Signs ($vitalsCount)',
                            filter,
                            isDark,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),
                    const Divider(height: 1),
                    const SizedBox(height: 20),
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
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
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
      selectedColor: const Color(0xFF6366F1),
      backgroundColor: isDark
          ? const Color(0xFF0F172A)
          : const Color(0xFFF1F5F9),
      side: BorderSide(
        color: isActive
            ? const Color(0xFF6366F1)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onSelected: (selected) {
        if (selected) {
          selectedTimelineFilter.value = key;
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
            child: buildEncounterRadiologyTimelineCard(context, item.radiology!),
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
