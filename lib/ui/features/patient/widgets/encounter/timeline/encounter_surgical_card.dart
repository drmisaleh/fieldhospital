import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/app_permissions.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../surgery/controllers/surgery_controller.dart';
import '../../../controllers/patient_controller.dart';
import '../encounter_detail_shared.dart';
import '../encounter_order_dialogs.dart';

/// A surgery on the timeline, from the request through to the operative note.
///
/// The card is the same at every stage; what changes is how much of it has
/// been filled in and which buttons it offers, because a scheduled case and a
/// completed one are the same record seen at different times.

// --- SURGICAL CARD ---
Widget buildEncounterSurgicalCard(
  BuildContext context,
  SurgeryActionOrder surgery,
  bool canEdit,
  Patient patient,
  ClinicalService encounter,
) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final surgeryCtrl = Get.find<SurgeryController>();
  final patientCtrl = Get.find<PatientController>();
  final authCtrl = Get.find<AuthController>();

  Color statusColor = const Color(0xFF3B82F6);
  switch (SurgeryStatus.fromString(surgery.status)) {
    case SurgeryStatus.pending:
      statusColor = const Color(0xFFF59E0B);
      break;
    case SurgeryStatus.called:
      statusColor = const Color(0xFF8B5CF6);
      break;
    case SurgeryStatus.scheduled:
      statusColor = const Color(0xFF3B82F6);
      break;
    case SurgeryStatus.preOpCheckedIn:
      statusColor = const Color(0xFF0891B2);
      break;
    case SurgeryStatus.inProgress:
      statusColor = const Color(0xFF06B6D4);
      break;
    case SurgeryStatus.postOpRecovery:
      statusColor = const Color(0xFF8B5CF6);
      break;
    case SurgeryStatus.completed:
      statusColor = const Color(0xFF10B981);
      break;
    case SurgeryStatus.cancelled:
      statusColor = const Color(0xFFEF4444);
      break;
    case SurgeryStatus.postponed:
      statusColor = const Color(0xFF6B7280);
      break;
  }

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
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Status & Header Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: isDark ? 0.12 : 0.06),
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
                    color: statusColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    LucideIcons.scissors,
                    size: 14,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'SURGICAL PROCEDURE',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: statusColor,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(width: 8),
                if (surgery.sequence > 0) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFF3B82F6).withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      '#${surgery.sequence}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 10,
                        color: Color(0xFF3B82F6),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: surgery.urgencyColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: surgery.urgencyColor.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    surgery.urgencyDisplay.toUpperCase(),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 10,
                      color: surgery.urgencyColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.mapPin,
                        size: 11,
                        color: isDark
                            ? Colors.grey[400]
                            : const Color(0xFF64748B),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        encounterRoomDisplayName(surgery.operatingRoom),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? Colors.grey[300]
                              : const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    SurgeryStatus.fromString(
                      surgery.status,
                    ).displayName.toUpperCase(),
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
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
                      DateFormat(
                        'MMM dd, yyyy • HH:mm',
                      ).format(surgery.scheduledDateTime),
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
                Text(
                  surgery.operationName ?? 'Unspecified Surgical Procedure',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                if (surgery.preOpDiagnosis != null &&
                    surgery.preOpDiagnosis!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        LucideIcons.stethoscope,
                        size: 13,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Pre-Op Diagnosis: ${surgery.preOpDiagnosis}',
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? const Color(0xFFCBD5E1)
                                : const Color(0xFF475569),
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),

                buildEncounterDetailRow(
                  context,
                  LucideIcons.scissors,
                  'Surgeon Name',
                  surgery.surgeonName,
                ),
                const SizedBox(height: 12),
                buildEncounterDetailRow(
                  context,
                  LucideIcons.clock,
                  'Scheduled Date & Time',
                  DateFormat(
                    'MMMM dd, yyyy • HH:mm',
                  ).format(surgery.scheduledDateTime),
                ),

                if (SurgeryStatus.fromString(surgery.status) ==
                    SurgeryStatus.postponed) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF64748B).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(
                          0xFF64748B,
                        ).withValues(alpha: 0.25),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              LucideIcons.calendarClock,
                              size: 15,
                              color: Color(0xFF64748B),
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Postponed Surgery Details',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Reason: ${surgery.postponementReason ?? 'N/A'}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        if (surgery.preferredDate != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Rescheduled To: ${DateFormat('MMMM dd, yyyy • HH:mm').format(surgery.preferredDate!)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                if (SurgeryStatus.fromString(surgery.status) ==
                    SurgeryStatus.cancelled) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(
                          0xFFEF4444,
                        ).withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.xCircle,
                          size: 15,
                          color: Color(0xFFEF4444),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Cancelled: ${surgery.cancelReason ?? 'N/A'}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFEF4444),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                if (SurgeryStatus.fromString(surgery.status) ==
                    SurgeryStatus.completed) ...[
                  const Divider(height: 32),
                  Text(
                    'Intraoperative & Post-Operative Report',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  buildEncounterDetailRow(
                    context,
                    LucideIcons.user,
                    'Patient Position',
                    surgery.patientPosition ?? 'N/A',
                  ),
                  const Divider(height: 24),
                  buildEncounterDetailRow(
                    context,
                    LucideIcons.activity,
                    'Anesthesia Type',
                    surgery.anesthesiaType ?? 'N/A',
                  ),
                  const Divider(height: 24),
                  buildEncounterDetailRow(
                    context,
                    LucideIcons.userCheck,
                    'Anesthesia Doctor',
                    surgery.effectiveAnesthesiaDoctor.isEmpty
                        ? 'N/A'
                        : surgery.effectiveAnesthesiaDoctor,
                  ),
                  if (surgery.assistantSurgeon != null &&
                      surgery.assistantSurgeon!.isNotEmpty) ...[
                    const Divider(height: 24),
                    buildEncounterDetailRow(
                      context,
                      LucideIcons.userPlus,
                      'Assistant Surgeon',
                      surgery.assistantSurgeon!,
                    ),
                  ],
                  if (surgery.scrubNurse != null &&
                      surgery.scrubNurse!.isNotEmpty) ...[
                    const Divider(height: 24),
                    buildEncounterDetailRow(
                      context,
                      LucideIcons.users,
                      'Scrub Nurse',
                      surgery.scrubNurse!,
                    ),
                  ],
                  if (surgery.circulatingNurse != null &&
                      surgery.circulatingNurse!.isNotEmpty) ...[
                    const Divider(height: 24),
                    buildEncounterDetailRow(
                      context,
                      LucideIcons.userCheck,
                      'Circulating Nurse',
                      surgery.circulatingNurse!,
                    ),
                  ],
                  if (surgery.anesthesiaTechnician != null &&
                      surgery.anesthesiaTechnician!.isNotEmpty) ...[
                    const Divider(height: 24),
                    buildEncounterDetailRow(
                      context,
                      LucideIcons.wrench,
                      'Anesthesia Tech',
                      surgery.anesthesiaTechnician!,
                    ),
                  ],
                  if (surgery.findings != null &&
                      surgery.findings!.isNotEmpty) ...[
                    const Divider(height: 24),
                    buildEncounterTextSection(
                      context,
                      'Intraoperative Findings',
                      surgery.findings!,
                    ),
                  ],
                  const Divider(height: 24),
                  buildEncounterTextSection(
                    context,
                    'Procedure Description',
                    surgery.procedureDescription ?? 'N/A',
                  ),
                  if (surgery.postOpPlan != null &&
                      surgery.postOpPlan!.isNotEmpty) ...[
                    const Divider(height: 24),
                    buildEncounterTextSection(
                      context,
                      'Post-Op Plan',
                      surgery.postOpPlan!,
                    ),
                  ],
                  if (surgery.postOpDiagnosis != null &&
                      surgery.postOpDiagnosis!.isNotEmpty) ...[
                    const Divider(height: 24),
                    buildEncounterTextSection(
                      context,
                      'Post-Op Diagnosis',
                      surgery.postOpDiagnosis!,
                    ),
                  ],
                ],

                const Divider(height: 24),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (canEdit && authCtrl.can(AppPermissions.createClinicalPlan))
                    ElevatedButton.icon(
                      onPressed: () {
                        showEncounterClinicalPlanDialog(
                          context,
                          patientCtrl,
                          encounter,
                          initialCategory: ActionCategory.surgery,
                        );
                      },
                      icon: const Icon(LucideIcons.plusCircle, size: 14),
                      label: const Text('Book Second Operation'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                        foregroundColor: Colors.white,
                      ),
                    ),

                    if (canEdit &&
                        SurgeryStatus.fromString(surgery.status) !=
                            SurgeryStatus.completed &&
                        SurgeryStatus.fromString(surgery.status) !=
                            SurgeryStatus.cancelled &&
                        SurgeryStatus.fromString(surgery.status) !=
                            SurgeryStatus.postponed) ...[
                      if (SurgeryStatus.fromString(surgery.status) ==
                          SurgeryStatus.pending)
                        ElevatedButton.icon(
                          onPressed: () => _confirmSurgeryStep(
                            context,
                            title: 'Mark called to theatre?',
                            message:
                                '${surgery.procedureName}: the theatre is told the patient has been called.',
                            confirm: 'Mark Called',
                            onConfirm: () => surgeryCtrl.updateSurgeryStatus(
                              surgery,
                              SurgeryStatus.called,
                            ),
                          ),
                          icon: const Icon(LucideIcons.bell, size: 14),
                          label: const Text('Mark Called'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF8B5CF6),
                          ),
                        ),

                      if (SurgeryStatus.fromString(surgery.status) ==
                              SurgeryStatus.called ||
                          SurgeryStatus.fromString(surgery.status) ==
                              SurgeryStatus.scheduled)
                        ElevatedButton.icon(
                          onPressed: () => _confirmSurgeryStep(
                            context,
                            title: 'Start surgery?',
                            message:
                                '${surgery.procedureName} is recorded as in progress from now.',
                            confirm: 'Start Surgery',
                            onConfirm: () => surgeryCtrl.updateSurgeryStatus(
                              surgery,
                              SurgeryStatus.inProgress,
                            ),
                          ),
                          icon: const Icon(LucideIcons.play, size: 14),
                          label: const Text('Start Surgery'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                          ),
                        ),

                      OutlinedButton.icon(
                        onPressed: () => showEncounterPostponeSurgeryDialog(
                          context,
                          surgery,
                          authCtrl.user.value?.name ?? 'Clinician',
                        ),
                        icon: const Icon(LucideIcons.calendarClock, size: 14),
                        label: const Text('Postpone'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.orange,
                        ),
                      ),

                      OutlinedButton.icon(
                        onPressed: () => showEncounterCancelSurgeryDialog(context, surgery),
                        icon: const Icon(LucideIcons.xCircle, size: 14),
                        label: const Text('Cancel'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                        ),
                      ),

                      ElevatedButton.icon(
                        onPressed: () =>
                            showEncounterSurgeryCompletionDialog(context, surgery),
                        icon: const Icon(LucideIcons.checkCircle2, size: 14),
                        label: const Text('Complete Surgery'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}


/// Asks before a surgery moves on: a status change is a record of what
/// happened in theatre, and one stray tap used to make it.
Future<void> _confirmSurgeryStep(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  required Future<void> Function() onConfirm,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Not Yet'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await onConfirm();
  } catch (e) {
    AppToast.error('Surgery not updated', '$e'.replaceFirst('Bad state: ', ''));
  }
}
