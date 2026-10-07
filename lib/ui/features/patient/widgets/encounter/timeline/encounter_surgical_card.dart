import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/app_permissions.dart';
import '../../../../../design_system/design_system.dart';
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

/// A box in [hue], for a surgery's postponement or cancellation.
Widget _tintedBox(Color hue, Widget child) {
  return Container(
    padding: AppInsets.cardDense,
    decoration: BoxDecoration(
      color: AppColors.tint(hue),
      borderRadius: AppRadius.insetAll,
      border: Border.all(color: AppColors.tintBorder(hue)),
    ),
    child: child,
  );
}

// --- SURGICAL CARD ---
Widget buildEncounterSurgicalCard(
  BuildContext context,
  SurgeryActionOrder surgery,
  bool canEdit,
  Patient patient,
  ClinicalService encounter,
) {
  final colors = context.colors;
  final surgeryCtrl = Get.find<SurgeryController>();
  final patientCtrl = Get.find<PatientController>();
  final authCtrl = Get.find<AuthController>();

  // Each stage's hue says where the case is.
  final Color statusColor = switch (SurgeryStatus.fromString(surgery.status)) {
    SurgeryStatus.pending => AppPalette.amber500,
    SurgeryStatus.called => AppPalette.violet500,
    SurgeryStatus.scheduled => const Color(0xFF3B82F6),
    SurgeryStatus.preOpCheckedIn => AppPalette.cyan600,
    SurgeryStatus.inProgress => const Color(0xFF06B6D4),
    SurgeryStatus.postOpRecovery => AppPalette.violet500,
    SurgeryStatus.completed => AppPalette.emerald500,
    SurgeryStatus.cancelled => AppPalette.red500,
    SurgeryStatus.postponed => const Color(0xFF6B7280),
  };
  const postponedHue = AppPalette.slate500;

  return EncounterTimelineCard(
    icon: LucideIcons.scissors,
    color: statusColor,
    title: 'SURGICAL PROCEDURE',
    date: surgery.scheduledDateTime,
    badges: [
      if (surgery.sequence > 0)
        AppBadge(
          label: '#${surgery.sequence}',
          color: const Color(0xFF3B82F6),
          outlined: true,
        ),
      AppBadge(
        label: surgery.urgencyDisplay.toUpperCase(),
        color: surgery.urgencyColor,
        outlined: true,
      ),
      AppBadge.neutral(
        context,
        encounterRoomDisplayName(surgery.operatingRoom),
        icon: LucideIcons.mapPin,
      ),
      AppBadge(
        label: SurgeryStatus.fromString(
          surgery.status,
        ).displayName.toUpperCase(),
        color: statusColor,
        outlined: true,
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          surgery.operationName ?? 'Unspecified Surgical Procedure',
          style: context.text.sectionTitle.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        if (surgery.preOpDiagnosis != null &&
            surgery.preOpDiagnosis!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xsPlus),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                LucideIcons.stethoscope,
                size: AppDimensions.iconXs,
                color: colors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xsPlus),
              Expanded(
                child: Text(
                  'Pre-Op Diagnosis: ${surgery.preOpDiagnosis}',
                  style: context.text.body.copyWith(
                    color: colors.textSecondary,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
          ),
        ],

        const SizedBox(height: AppSpacing.lg),
        const Divider(height: 1),
        const SizedBox(height: AppSpacing.lg),

        buildEncounterDetailRow(
          context,
          LucideIcons.scissors,
          'Surgeon Name',
          surgery.surgeonName,
        ),
        const SizedBox(height: AppSpacing.md),
        buildEncounterDetailRow(
          context,
          LucideIcons.clock,
          'Scheduled Date & Time',
          DateFormat('MMMM dd, yyyy • HH:mm').format(surgery.scheduledDateTime),
        ),

        if (SurgeryStatus.fromString(surgery.status) ==
            SurgeryStatus.postponed) ...[
          const SizedBox(height: AppSpacing.mdPlus),
          _tintedBox(
            postponedHue,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      LucideIcons.calendarClock,
                      size: AppDimensions.iconSm,
                      color: postponedHue,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'Postponed Surgery Details',
                        style: context.text.cardTitle.copyWith(
                          color: postponedHue,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xsPlus),
                Text(
                  'Reason: ${surgery.postponementReason ?? 'N/A'}',
                  style: context.text.bodySmall.copyWith(
                    color: colors.textBody,
                  ),
                ),
                if (surgery.preferredDate != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Rescheduled To: ${DateFormat('MMMM dd, yyyy • HH:mm').format(surgery.preferredDate!)}',
                    style: context.text.label.copyWith(color: colors.textBody),
                  ),
                ],
              ],
            ),
          ),
        ],

        if (SurgeryStatus.fromString(surgery.status) ==
            SurgeryStatus.cancelled) ...[
          const SizedBox(height: AppSpacing.mdPlus),
          _tintedBox(
            colors.danger,
            Row(
              children: [
                Icon(
                  LucideIcons.xCircle,
                  size: AppDimensions.iconSm,
                  color: colors.danger,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Cancelled: ${surgery.cancelReason ?? 'N/A'}',
                    style: context.text.label.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.danger,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (SurgeryStatus.fromString(surgery.status) ==
            SurgeryStatus.completed) ...[
          const Divider(height: AppSpacing.xxl),
          Text(
            'Intraoperative & Post-Operative Report',
            style: context.text.cardTitle.copyWith(color: statusColor),
          ),
          const SizedBox(height: AppSpacing.md),
          buildEncounterDetailRow(
            context,
            LucideIcons.user,
            'Patient Position',
            surgery.patientPosition ?? 'N/A',
          ),
          const Divider(height: AppSpacing.xl),
          buildEncounterDetailRow(
            context,
            LucideIcons.activity,
            'Anesthesia Type',
            surgery.anesthesiaType ?? 'N/A',
          ),
          const Divider(height: AppSpacing.xl),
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
            const Divider(height: AppSpacing.xl),
            buildEncounterDetailRow(
              context,
              LucideIcons.userPlus,
              'Assistant Surgeon',
              surgery.assistantSurgeon!,
            ),
          ],
          if (surgery.scrubNurse != null && surgery.scrubNurse!.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            buildEncounterDetailRow(
              context,
              LucideIcons.users,
              'Scrub Nurse',
              surgery.scrubNurse!,
            ),
          ],
          if (surgery.circulatingNurse != null &&
              surgery.circulatingNurse!.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            buildEncounterDetailRow(
              context,
              LucideIcons.userCheck,
              'Circulating Nurse',
              surgery.circulatingNurse!,
            ),
          ],
          if (surgery.anesthesiaTechnician != null &&
              surgery.anesthesiaTechnician!.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            buildEncounterDetailRow(
              context,
              LucideIcons.wrench,
              'Anesthesia Tech',
              surgery.anesthesiaTechnician!,
            ),
          ],
          if (surgery.findings != null && surgery.findings!.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            buildEncounterTextSection(
              context,
              'Intraoperative Findings',
              surgery.findings!,
            ),
          ],
          const Divider(height: AppSpacing.xl),
          buildEncounterTextSection(
            context,
            'Procedure Description',
            surgery.procedureDescription ?? 'N/A',
          ),
          if (surgery.postOpPlan != null && surgery.postOpPlan!.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            buildEncounterTextSection(
              context,
              'Post-Op Plan',
              surgery.postOpPlan!,
            ),
          ],
          if (surgery.postOpDiagnosis != null &&
              surgery.postOpDiagnosis!.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            buildEncounterTextSection(
              context,
              'Post-Op Diagnosis',
              surgery.postOpDiagnosis!,
            ),
          ],
        ],

        const Divider(height: AppSpacing.xl),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (canEdit && authCtrl.can(AppPermissions.createClinicalPlan))
              FilledButton.icon(
                onPressed: () {
                  showEncounterClinicalPlanDialog(
                    context,
                    patientCtrl,
                    encounter,
                    initialCategory: ActionCategory.surgery,
                  );
                },
                icon: const Icon(
                  LucideIcons.plusCircle,
                  size: AppDimensions.iconXs,
                ),
                label: const Text('Book Second Operation'),
                style: AppButtonStyles.filledIn(AppPalette.violet600),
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
                FilledButton.icon(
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
                  icon: const Icon(
                    LucideIcons.bell,
                    size: AppDimensions.iconXs,
                  ),
                  label: const Text('Mark Called'),
                  style: AppButtonStyles.filledIn(AppPalette.violet500),
                ),

              if (SurgeryStatus.fromString(surgery.status) ==
                      SurgeryStatus.called ||
                  SurgeryStatus.fromString(surgery.status) ==
                      SurgeryStatus.scheduled)
                FilledButton.icon(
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
                  icon: const Icon(
                    LucideIcons.play,
                    size: AppDimensions.iconXs,
                  ),
                  label: const Text('Start Surgery'),
                  style: AppButtonStyles.filledIn(colors.accent),
                ),

              OutlinedButton.icon(
                onPressed: () => showEncounterPostponeSurgeryDialog(
                  context,
                  surgery,
                  authCtrl.user.value?.name ?? 'Clinician',
                ),
                icon: const Icon(
                  LucideIcons.calendarClock,
                  size: AppDimensions.iconXs,
                ),
                label: const Text('Postpone'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.warningStrong,
                ),
              ),

              OutlinedButton.icon(
                onPressed: () =>
                    showEncounterCancelSurgeryDialog(context, surgery),
                icon: const Icon(
                  LucideIcons.xCircle,
                  size: AppDimensions.iconXs,
                ),
                label: const Text('Cancel'),
                style: OutlinedButton.styleFrom(foregroundColor: colors.danger),
              ),

              FilledButton.icon(
                onPressed: () =>
                    showEncounterSurgeryCompletionDialog(context, surgery),
                icon: const Icon(
                  LucideIcons.checkCircle2,
                  size: AppDimensions.iconXs,
                ),
                label: const Text('Complete Surgery'),
                style: AppButtonStyles.filledIn(colors.success),
              ),
            ],
          ],
        ),
      ],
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
