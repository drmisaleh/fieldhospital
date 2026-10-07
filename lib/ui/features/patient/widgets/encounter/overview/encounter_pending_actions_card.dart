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
import '../../../../../design_system/design_system.dart';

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
  final colors = context.colors;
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

  return AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The title wraps when the card is narrow. The count is not part of
        // the title: how many things are outstanding is the one part of this
        // header that must never be the part that gets dropped.
        // The count and link have at most half the row; the link wraps
        // inside it at a large text size, the count never does.
        LayoutBuilder(
          builder: (context, constraints) => AppSectionHeader(
            icon: LucideIcons.clipboardList,
            title: 'PENDING ACTIONS',
            color: colors.warning,
            tintTitle: false,
            trailing: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (totalPending > 0)
                    AppBadge(
                      label: '$totalPending',
                      color: colors.warningStrong,
                    ),
                  Flexible(
                    child: TextButton(
                      onPressed: () => onGoToTab(EncounterTab.orders),
                      child: const Text(
                        'Open Orders →',
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const Divider(height: AppSpacing.lg),
        if (totalPending == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Text(
              'No pending clinical actions',
              style: context.text.bodySmall.copyWith(
                fontStyle: FontStyle.italic,
                color: colors.textMuted,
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
  final colors = context.colors;
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Row(
      children: [
        AppBadge.neutral(context, category),
        const SizedBox(width: AppSpacing.sm),
        // What was ordered: wrapped, never cut.
        Expanded(
          child: Text(
            title,
            style: AppTypography.label.copyWith(color: colors.textPrimary),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppBadge(label: 'Pending', color: colors.warningStrong),
      ],
    ),
  );
}
