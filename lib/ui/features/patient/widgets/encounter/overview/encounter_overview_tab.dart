import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../surgery/controllers/surgery_controller.dart';
import '../../../../../../data/models/clinical_entry.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../../controllers/patient_controller.dart';
import '../../../models/encounter_timeline_models.dart';
import '../encounter_detail_shared.dart';
import '../encounter_vitals_section.dart';
import '../encounter_arrival_info_dialog.dart';
import '../disposition/encounter_discharge_card.dart';
import 'encounter_clinical_status_section.dart';
import 'encounter_specialty_lenses_section.dart';

/// The landing tab: how the patient is now, what this visit is, the last
/// measurements, what happened lately, and what is still outstanding.
///
/// Nothing here is the whole story of anything. Every block is a summary with
/// a way through to the tab that holds the detail, which is why the chart
/// hands it [onGoToTab].
class EncounterOverviewTab extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;
  final AuthController authCtrl;
  final List<EncounterEventItem> timelineEvents;
  final List<ClinicalAction> actions;
  final List<ClinicalPlan> plans;

  /// Moves the chart to another tab. The chart owns the tab controller, so
  /// the summaries here can only ask.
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. CURRENT CLINICAL STATUS (TOP HIGH-VALUE SUMMARY)
        buildEncounterClinicalStatusSection(
          context,
          patient,
          encounter,
          patientCtrl,
          canEdit,
          onGoToTab: onGoToTab,
          actions: actions,
          plans: plans,
        ),
        const SizedBox(height: 16),

        // ACTIVE SPECIALTY CARE MODULES SUMMARY (WARD ROUND QUICK-LENSES)
        buildEncounterSpecialtyLensesSection(
            context, patient, encounter, patientCtrl, onGoToTab),
        const SizedBox(height: 16),

        // 2. COMPACT VISIT METADATA & ARRIVAL STRIP
        _buildCompactVisitMetadataStrip(context, patient, encounter, canEdit),
        const SizedBox(height: 16),

        // 3. VITAL SIGNS SECTION (VALUES HIGH-READABILITY GRID)
        EncounterVitalsAnthropometricsSection(
          patient: patient,
          encounter: encounter,
          canEdit: canEdit,
          patientCtrl: patientCtrl,
        ),
        const SizedBox(height: 20),

        // 4. RECENT ACTIVITY & PENDING ACTIONS ROW
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 850;
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: _buildRecentActivitySection(context, timelineEvents, onGoToTab),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 5,
                    child: _buildPendingActionsSection(
                      context,
                      patient,
                      encounter,
                      patientCtrl,
                      onGoToTab: onGoToTab,
                      actions: actions,
                    ),
                  ),
                ],
              );
            } else {
              return Column(
                children: [
                  _buildRecentActivitySection(context, timelineEvents, onGoToTab),
                  const SizedBox(height: 16),
                  _buildPendingActionsSection(
                    context,
                    patient,
                    encounter,
                    patientCtrl,
                    onGoToTab: onGoToTab,
                    actions: actions,
                  ),
                ],
              );
            }
          },
        ),
        const SizedBox(height: 20),

        // 5. DISCHARGE SUMMARY IF DISCHARGED OR COMPACT END ER VISIT BUTTON IF ER
        if (encounter.dischargeDateTime != null) ...[
          buildEncounterSectionHeader(
            context,
            title: 'Discharge & Disposition Summary',
            icon: LucideIcons.doorOpen,
            color: const Color(0xFF10B981),
          ),
          const SizedBox(height: 12),
          buildEncounterDischargeCard(context, encounter),
          const SizedBox(height: 20),
        ],
      ],
    );
  }
}

Widget _buildCompactVisitMetadataStrip(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  bool canEdit,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final accentColor = encounterAccentColor(encounter);

  final arrivalSummary = [
    if (encounter.referralSource != null &&
        encounter.referralSource!.isNotEmpty)
      encounter.referralSource,
    if (encounter.arrivalMode != null && encounter.arrivalMode!.isNotEmpty)
      encounter.arrivalMode,
    if (encounter.arrivalMobility != null &&
        encounter.arrivalMobility!.isNotEmpty)
      encounter.arrivalMobility,
    if (encounter.accompaniedBy != null &&
        encounter.accompaniedBy!.isNotEmpty)
      encounter.accompaniedBy,
  ].join(' • ');

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Row(
      children: [
        Icon(LucideIcons.info, size: 16, color: accentColor),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Visit: ${DateFormat('MMM dd, yyyy • HH:mm').format(encounter.admissionDateTime ?? encounter.timestamp)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                '•',
                style: TextStyle(
                  color: isDark ? Colors.grey[600] : Colors.grey[400],
                ),
              ),
              Text(
                'Allergies: ${patient.allergiesDisplay}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: patient.hasKnownAllergies
                      ? FontWeight.bold
                      : FontWeight.normal,
                  color: patient.hasKnownAllergies
                      ? const Color(0xFFEF4444)
                      : (isDark ? Colors.grey[300] : Colors.grey[700]),
                ),
              ),
              if (arrivalSummary.isNotEmpty) ...[
                Text(
                  '•',
                  style: TextStyle(
                    color: isDark ? Colors.grey[600] : Colors.grey[400],
                  ),
                ),
                Text(
                  'Arrival: $arrivalSummary',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[300] : Colors.grey[700],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (canEdit && encounter.type == ServiceType.er)
          IconButton(
            icon: const Icon(LucideIcons.pencil, size: 14),
            tooltip: 'Edit Arrival Information',
            onPressed: () => showEncounterEditArrivalInfoDialog(context, encounter),
          ),
      ],
    ),
  );
}

Widget _buildRecentActivitySection(
  BuildContext context,
  List<EncounterEventItem> timelineEvents,
  void Function(EncounterTab) onGoToTab,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final recent = timelineEvents.take(4).toList();

  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: const [
                Icon(LucideIcons.history, size: 16, color: Color(0xFF3B82F6)),
                SizedBox(width: 8),
                Text(
                  'RECENT ACTIVITY',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: () => onGoToTab(EncounterTab.timeline),
              child: const Text(
                'View Timeline →',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const Divider(height: 16),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No activity logged yet',
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: Colors.grey[500],
              ),
            ),
          )
        else
          Column(
            children: recent.map((item) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat('HH:mm').format(item.date),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title ?? item.type.name,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (item.subtitle != null &&
                              item.subtitle!.isNotEmpty)
                            Text(
                              item.subtitle!,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? Colors.grey[400]
                                    : Colors.grey[600],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
      ],
    ),
  );
}

Widget _buildPendingActionsSection(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  PatientController patientCtrl, {
  required void Function(EncounterTab) onGoToTab,
  List<ClinicalAction> actions = const [],
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final surgeryCtrl = Get.find<SurgeryController>();

  final List<Map<String, String>> pendingItems = [];
  final Set<String> seenPending = {};

  for (final l in patientCtrl.allLabRequests) {
    if (l.encounterId == encounter.id &&
        (l.status == 'requested' || l.status == 'pending')) {
      final key = 'lab_${l.title.trim().toLowerCase()}';
      if (seenPending.add(key)) {
        pendingItems.add({
          'title': l.title,
          'category': 'Lab',
          'priority': l.priority.displayName,
        });
      }
    }
  }

  for (final r in patientCtrl.allRadiologyRequests) {
    if (r.encounterId == encounter.id &&
        (r.status == 'requested' || r.status == 'pending')) {
      final key = 'rad_${r.title.trim().toLowerCase()}';
      if (seenPending.add(key)) {
        pendingItems.add({
          'title': r.title,
          'category': 'Radiology',
          'priority': r.priority.displayName,
        });
      }
    }
  }

  final Set<String> seenSurgeryIds = {};
  final Set<String> seenSurgeryNames = {};

  for (final s in surgeryCtrl.surgeries) {
    if (s.encounterId == encounter.id &&
        !s.isCompleted &&
        s.status.toLowerCase() != 'cancelled') {
      seenSurgeryIds.add(s.id);
      final normName = s.procedureName
          .replaceFirst(
            RegExp(
              r'^(surgery|surgical procedure|procedure):\s*',
              caseSensitive: false,
            ),
            '',
          )
          .trim()
          .toLowerCase();
      seenSurgeryNames.add(normName);
      final key = 'surgery_$normName';
      if (seenPending.add(key)) {
        pendingItems.add({
          'title': s.procedureName,
          'category': 'Surgery',
          'priority': s.priority.displayName,
        });
      }
    }
  }

  for (final a in actions) {
    if (a.encounterId == encounter.id &&
        !a.isCompleted &&
        a.status.toLowerCase() != 'cancelled') {
      if (a.actionCategory == ActionCategory.surgery ||
          a is SurgeryActionOrder) {
        final rawTitle =
            a is SurgeryActionOrder ? a.procedureName : a.title;
        final normName = rawTitle
            .replaceFirst(
              RegExp(
                r'^(surgery|surgical procedure|procedure):\s*',
                caseSensitive: false,
              ),
              '',
            )
            .trim()
            .toLowerCase();
        if (seenSurgeryIds.contains(a.id) ||
            seenSurgeryNames.contains(normName)) {
          continue;
        }
        seenSurgeryIds.add(a.id);
        seenSurgeryNames.add(normName);
        final key = 'surgery_$normName';
        if (seenPending.add(key)) {
          pendingItems.add({
            'title': rawTitle,
            'category': 'Surgery',
            'priority': a.priority.displayName,
          });
        }
        continue;
      }

      if (a.actionCategory == ActionCategory.laboratory) {
        final normName = a.title.trim().toLowerCase();
        if (patientCtrl.allLabRequests.any((l) =>
            l.id == a.id || l.title.trim().toLowerCase() == normName)) {
          continue;
        }
      }

      if (a.actionCategory == ActionCategory.radiology) {
        final normName = a.title.trim().toLowerCase();
        if (patientCtrl.allRadiologyRequests.any((r) =>
            r.id == a.id || r.title.trim().toLowerCase() == normName)) {
          continue;
        }
      }

      String category;
      switch (a.actionCategory) {
        case ActionCategory.laboratory:
          category = 'Lab';
          break;
        case ActionCategory.radiology:
          category = 'Radiology';
          break;
        case ActionCategory.procedure:
          category = 'Procedure';
          break;
        case ActionCategory.consultation:
          category = 'Consult';
          break;
        case ActionCategory.nursingInstruction:
        case ActionCategory.monitoring:
        case ActionCategory.bedsideIntervention:
          category = 'Care';
          break;
        default:
          category = 'Action';
      }
      final key = '${category.toLowerCase()}_${a.title.trim().toLowerCase()}';
      if (seenPending.add(key)) {
        pendingItems.add({
          'title': a.title,
          'category': category,
          'priority': a.priority.displayName,
        });
      }
    }
  }

  for (final e in PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries) {
    if (e.type == ClinicalEntryType.consultation && e.consultation != null) {
      final c = e.consultation!;
      if (c.status == ConsultationStatus.requested) {
        final key = 'consult_${c.specialty.trim().toLowerCase()}';
        if (seenPending.add(key)) {
          pendingItems.add({
            'title': c.specialty,
            'category': 'Consult',
            'priority': 'Routine',
          });
        }
      }
    }
  }

  final totalPending = pendingItems.length;

  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(
                  LucideIcons.clipboardList,
                  size: 16,
                  color: Color(0xFFF59E0B),
                ),
                const SizedBox(width: 8),
                const Text(
                  'PENDING ACTIONS',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                  ),
                ),
                if (totalPending > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$totalPending',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFD97706),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            TextButton(
              onPressed: () => onGoToTab(EncounterTab.orders),
              child: const Text(
                'Open Orders →',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const Divider(height: 16),
        if (totalPending == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No pending clinical actions',
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: Colors.grey[500],
              ),
            ),
          )
        else
          Column(
            children: pendingItems
                .take(6)
                .map(
                  (item) => _buildPendingItemRow(
                    context,
                    title: item['title']!,
                    category: item['category']!,
                    priority: item['priority']!,
                  ),
                )
                .toList(),
          ),
      ],
    ),
  );
}

Widget _buildPendingItemRow(
  BuildContext context, {
  required String title,
  required String category,
  required String priority,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            category,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            'Pending',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Color(0xFFD97706),
            ),
          ),
        ),
      ],
    ),
  );
}
