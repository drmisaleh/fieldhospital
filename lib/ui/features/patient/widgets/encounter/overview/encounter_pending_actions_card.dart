import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/clinical_entry.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../surgery/controllers/surgery_controller.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../../controllers/patient_controller.dart';
import '../../../../../../data/models/lab_draw_schedule.dart';

/// What has been ordered and not yet done: labs, imaging, surgery, consults and
/// nursing actions, gathered from the four places they are recorded.
///
/// The de-duplication is the point. The same surgery can arrive as a row in
/// `surgeries` and as a `SurgeryActionOrder`, and a clinician seeing it twice
/// has to work out whether two were ordered.

Widget buildEncounterPendingActionsCard(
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
    // A timed draw not yet due is scheduled, not pending.
    if (l.encounterId == encounter.id &&
        (l.status == 'requested' || l.status == 'pending') &&
        !isScheduledDraw(l, DateTime.now())) {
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
            // Flexible so the heading can be cut when the card is narrow. The
            // count is not inside the Flexible: how many things are outstanding
            // is the one part of this header that must never be the part that
            // gets dropped.
            Flexible(
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.clipboardList,
                    size: 16,
                    color: Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 8),
                  const Flexible(
                    child: Text(
                      'PENDING ACTIONS',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.4,
                      ),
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
