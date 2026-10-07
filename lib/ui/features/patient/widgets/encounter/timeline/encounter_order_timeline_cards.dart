import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/clinical_action_step.dart';
import '../../../../../../data/models/lab_models.dart';
import '../../../../../design_system/design_system.dart';
import '../../../../common/widgets/app_toast.dart';
import '../../../../../../data/models/user_profile.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../controllers/patient_controller.dart';
import '../encounter_detail_shared.dart';

/// The timeline cards for everything that was ordered: the plan that asked
/// for it, the action it became, and the lab and imaging results that came
/// back.
///
/// Each card states what was ordered, who ordered it, and where it has got
/// to, so the timeline can be read without opening anything.

Widget buildEncounterPlanTimelineCard(BuildContext context, ClinicalPlan plan) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(plan.createdAt);
  final color = plan.planType.color;

  return Container(
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
      boxShadow: [
        BoxShadow(
          color: color.withValues(alpha: 0.08),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: color.withValues(alpha: 0.08),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(plan.planType.icon, color: color, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      plan.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: plan.status.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: plan.status.color.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        plan.status.displayName,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: plan.status.color,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  dateStr,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Created By: ${Get.find<AuthController>().getUserName(plan.createdById)}${Get.find<AuthController>().userById(plan.createdById)?.role.displayName != null ? " (${Get.find<AuthController>().userById(plan.createdById)?.role.displayName})" : ""}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
                if (plan.summary != null && plan.summary!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    plan.summary!,
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Widget buildEncounterActionTimelineCard(BuildContext context, ClinicalAction action) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(action.createdAt);
  final color = action.actionCategory.color;

  return Container(
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        width: 1.0,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: color.withValues(alpha: 0.08),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        action.actionCategory.icon,
                        color: color,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          action.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: action.priority.color.withValues(
                            alpha: 0.15,
                          ),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: action.priority.color.withValues(
                              alpha: 0.4,
                            ),
                          ),
                        ),
                        child: Text(
                          action.priority.displayName,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: action.priority.color,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () async {
                          // Completing a disposition order is the discharge
                          // itself, which this chip cannot record.
                          if (action.actionCategory ==
                              ActionCategory.disposition) {
                            AppToast.snackbar(
                              'Disposition order',
                              'Carry it out from the Disposition tab, where the discharge is recorded with it.',
                              snackPosition: SnackPosition.BOTTOM,
                            );
                            return;
                          }
                          // Nor is a standing order ever done: it runs
                          // until it is discontinued.
                          if (isStandingOrder(action)) {
                            AppToast.snackbar(
                              'Standing order',
                              'It stays in progress until it is discontinued from Orders & Plan.',
                              snackPosition: SnackPosition.BOTTOM,
                            );
                            return;
                          }
                          final newStatus = action.isCompleted
                              ? 'requested'
                              : 'completed';
                          final patientCtrl = Get.find<PatientController>();
                          await patientCtrl.patientRepo.db.updateActionStatus(
                            collectionName:
                                action.actionCategory.collectionName,
                            actionId: action.id,
                            newStatus: newStatus,
                          );
                          AppToast.snackbar(
                            'Status Updated',
                            '${action.actionCategory.displayName} marked as $newStatus',
                            snackPosition: SnackPosition.BOTTOM,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: action.isCompleted
                                ? const Color(
                                    0xFF10B981,
                                  ).withValues(alpha: 0.2)
                                : const Color(
                                    0xFFF59E0B,
                                  ).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: action.isCompleted
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFF59E0B),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                action.isCompleted
                                    ? LucideIcons.checkCircle2
                                    : LucideIcons.clock,
                                size: 11,
                                color: action.isCompleted
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                action.status.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: action.isCompleted
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFF59E0B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  dateStr,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Requested By: ${action.requestedBy}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                ),
                const SizedBox(height: 6),
                _buildActionDetailsBody(context, action),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _buildActionDetailsBody(BuildContext context, ClinicalAction action) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;

  if (action is LabActionOrder) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (action.tests.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: action.tests.map((t) {
              return Chip(
                label: Text(t, style: const TextStyle(fontSize: 11)),
                padding: EdgeInsets.zero,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: const Color(
                  0xFF0284C7,
                ).withValues(alpha: 0.1),
                side: BorderSide(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.3),
                ),
              );
            }).toList(),
          ),
        if (action.specimenSource != null &&
            action.specimenSource!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Specimen: ${action.specimenSource}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
        if (action.testResults.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: action.testResults.entries.map((e) {
                return Wrap(
                  spacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${e.key}:', style: context.text.bodySmall),
                    _labValue(context, action.id, e.key, '${e.value}'),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  } else if (action is RadiologyActionOrder) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Modality: ${action.modality} • Body Site: ${action.bodySite}${action.contrast ? " (Contrast)" : ""}',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
        ),
        if (action.clinicalIndication != null &&
            action.clinicalIndication!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Indication: ${action.clinicalIndication}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
        if (action.reportSummary != null &&
            action.reportSummary!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Report: ${action.reportSummary}',
              style: const TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ],
    );
  } else if (action is SurgeryActionOrder) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Procedure: ${action.procedureName}',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: Color(0xFFDC2626),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Surgeon: ${action.operatingSurgeon ?? "Unassigned"} | Urgency: ${action.urgency} | Anesthesia: ${action.anesthesiaType ?? "TBD"}',
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        if (action.operatingRoomBooking != null)
          Text(
            'Operating Room: ${action.operatingRoomBooking}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
      ],
    );
  } else if (action is MedicationActionOrder) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${action.orderType.toUpperCase()}: ${action.medication} ${action.dose} ${action.route} ${action.frequency}',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: Color(0xFF059669),
          ),
        ),
        if (action.indication != null && action.indication!.isNotEmpty)
          Text(
            'Indication: ${action.indication}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
      ],
    );
  }

  if (action.description != null && action.description!.isNotEmpty) {
    return Text(
      action.description!,
      style: TextStyle(
        fontSize: 12,
        color: isDark ? Colors.white70 : Colors.black87,
      ),
    );
  }

  return const SizedBox.shrink();
}

// --- DETAILED LAB TIMELINE CARD ---
Widget buildEncounterLabTimelineCard(BuildContext context, LabActionOrder lab) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  const accentColor = Color(0xFF8B5CF6);

  return Container(
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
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
        // Header strip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: isDark ? 0.12 : 0.06),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(16),
            ),
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFF1F5F9),
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.flaskConical,
                  size: 14,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'LABORATORY REQUEST',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: accentColor,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: lab.isCompleted
                      ? const Color(0xFF10B981).withValues(alpha: 0.15)
                      : const Color(0xFFF59E0B).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: lab.isCompleted
                        ? const Color(0xFF10B981).withValues(alpha: 0.4)
                        : const Color(0xFFF59E0B).withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  lab.isCompleted ? 'COMPLETED' : 'PENDING LAB',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: lab.isCompleted
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B),
                  ),
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Icon(
                    LucideIcons.clock,
                    size: 13,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                  const SizedBox(width: 4),
                  Text(
                    DateFormat('MMM dd, yyyy • HH:mm').format(lab.timestamp),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? Colors.grey[300]
                          : const Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Requested Tests Chips
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: lab.tests.map((t) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: accentColor.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Text(
                      t,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accentColor,
                      ),
                    ),
                  );
                }).toList(),
              ),

              // Detailed Test Results (If available)
              if (lab.testResults.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'Laboratory Results:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Column(
                    children: lab.testResults.entries.map<Widget>((entry) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              entry.key,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Flexible(
                              child: _labValue(
                                context,
                                lab.id,
                                entry.key,
                                entry.value.toString(),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],

              if (lab.result != null &&
                  lab.result!.isNotEmpty &&
                  lab.testResults.isEmpty) ...[
                const SizedBox(height: 12),
                buildEncounterTextSection(context, 'Result Summary', lab.result!),
              ],

              if (lab.technicianNotes != null &&
                  lab.technicianNotes!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Tech Notes: ${lab.technicianNotes}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: Colors.grey,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

// --- DETAILED RADIOLOGY TIMELINE CARD ---
Widget buildEncounterRadiologyTimelineCard(
  BuildContext context,
  RadiologyActionOrder rad,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  const accentColor = Color(0xFF0284C7);

  return Container(
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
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
        // Header strip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: isDark ? 0.12 : 0.06),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(16),
            ),
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFF1F5F9),
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.fileImage,
                  size: 14,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'RADIOLOGY IMAGING REQUEST',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: accentColor,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: rad.isCompleted
                      ? const Color(0xFF10B981).withValues(alpha: 0.15)
                      : const Color(0xFF3B82F6).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: rad.isCompleted
                        ? const Color(0xFF10B981).withValues(alpha: 0.4)
                        : const Color(0xFF3B82F6).withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  rad.isCompleted ? 'COMPLETED' : 'PENDING SCAN',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: rad.isCompleted
                        ? const Color(0xFF10B981)
                        : const Color(0xFF3B82F6),
                  ),
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Icon(
                    LucideIcons.clock,
                    size: 13,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                  const SizedBox(width: 4),
                  Text(
                    DateFormat('MMM dd, yyyy • HH:mm').format(rad.timestamp),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? Colors.grey[300]
                          : const Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Requested Imaging Modalities
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: rad.tests.map((t) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: accentColor.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Text(
                      t,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accentColor,
                      ),
                    ),
                  );
                }).toList(),
              ),

              if (rad.result != null && rad.result!.isNotEmpty) ...[
                const SizedBox(height: 12),
                buildEncounterTextSection(
                  context,
                  'Radiologist Report / Findings',
                  rad.result!,
                ),
              ],

              if (rad.technicianNotes != null &&
                  rad.technicianNotes!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Tech Notes: ${rad.technicianNotes}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: Colors.grey,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

// --- SURGICAL CARD ---


/// The encounter's structured lab results, for the timeline's lab cards to
/// flag each value. Provided once above the timeline; a card without it
/// shows values unflagged, never as normal.
class EncounterLabResults extends InheritedWidget {
  final List<LabResult> results;

  const EncounterLabResults({
    super.key,
    required this.results,
    required super.child,
  });

  static List<LabResult> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EncounterLabResults>()?.results ??
      const [];

  /// The result reported for [component] on order [actionId], matched by
  /// name or code; null when none is on record.
  static LabResult? find(BuildContext context, String actionId, String component) {
    final name = component.trim().toLowerCase();
    for (final r in of(context)) {
      if (r.actionId != actionId) continue;
      if (r.componentName.trim().toLowerCase() == name ||
          r.componentCode.trim().toLowerCase() == name) {
        return r;
      }
    }
    return null;
  }

  @override
  bool updateShouldNotify(EncounterLabResults oldWidget) =>
      !identical(results, oldWidget.results);
}

/// One reported value with its flag: in the flag's hue with its label when
/// it is out of range, plain otherwise. Values used to be painted green
/// whatever they were, which read as "normal".
Widget _labValue(BuildContext context, String actionId, String name, String value) {
  final result = EncounterLabResults.find(context, actionId, name);
  final abnormal = result != null && result.isAbnormal;
  return Wrap(
    spacing: AppSpacing.xs,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        value,
        style: context.text.clinicalValue.copyWith(
          color: abnormal ? result.flag.color : null,
        ),
      ),
      if (abnormal)
        AppBadge(
          label: result.flag.label,
          color: result.flag.color,
          icon: result.isCritical ? LucideIcons.triangleAlert : null,
        ),
    ],
  );
}
