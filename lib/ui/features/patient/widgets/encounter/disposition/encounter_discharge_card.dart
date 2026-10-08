import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/app_permissions.dart';
import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../design_system/design_system.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../../../dashboard/controllers/dashboard_controller.dart';
import '../../../controllers/diagnosis_controller.dart';
import '../../../views/clinical_plan_form_view.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../controllers/patient_controller.dart';
import '../encounter_detail_shared.dart';
import '../../printable_disposition_dialog.dart';

/// The discharge itself: when the patient left, in what condition, and to
/// where.
///
/// It appears on the overview as well as the disposition tab, because once an
/// encounter is closed the discharge is the first thing anyone opening the
/// chart wants to see.

// --- DISCHARGE REVERT HELPER ---
Future<void> confirmEncounterDischargeRevert(
  BuildContext context,
  ClinicalService encounter,
  PatientController patientCtrl,
) async {
  final reasonCtrl = TextEditingController();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(
            LucideIcons.undo2,
            size: AppDimensions.iconMd,
            color: ctx.colors.danger,
          ),
          const SizedBox(width: AppSpacing.smPlus),
          const Flexible(child: Text('Cancel Visit End')),
        ],
      ),
      // The reason is kept on the reopened order (20261212200000): undoing a
      // discharge deletes the follow-up it booked, and says why.
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This will revert the visit to "In Progress" and delete any follow-up encounters created during the End Visit.',
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: reasonCtrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Reason (required)'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('No'),
        ),
        FilledButton.icon(
          icon: const Icon(LucideIcons.undo2, size: AppDimensions.iconXs),
          style: AppButtonStyles.destructive(ctx),
          onPressed: () {
            if (reasonCtrl.text.trim().isEmpty) return;
            Navigator.pop(ctx, true);
          },
          label: const Text('Yes, Cancel End'),
        ),
      ],
    ),
  );
  final reason = reasonCtrl.text.trim();
  reasonCtrl.dispose();
  if (confirmed != true) return;

  try {
    await patientCtrl.patientRepo.db.revertEncounterDischarge(
      encounter.id,
      reason: reason,
    );
    AppToast.snackbar('Visit End Cancelled', 'The visit is in progress again.');
  } catch (e) {
    AppToast.snackbar('Revert Error', '$e');
  }
}

/// How a finished disposition reads on a discharge card: what it says, its
/// hue and its icon.
typedef EncounterDispositionLook = ({String label, Color color, IconData icon});

/// The one place a discharge card decides how its disposition reads, for
/// the overview's card (from the encounter alone) and the disposition tab's
/// (with the order carried out, [order]).
///
/// The label says more than [EncounterDisposition.displayName] where the
/// chart knows more: the receiving facility, a daycare admission, the ward
/// of a transfer. With no recorded [disposition], it is read from what the
/// discharge left behind: a referral, or the [followUp] it booked.
EncounterDispositionLook encounterDispositionLook(
  BuildContext context, {
  required EncounterDisposition? disposition,
  required ClinicalService encounter,
  ClinicalService? followUp,
  DispositionActionOrder? order,
}) {
  // A daycare list is its own kind of admission; admitted is the blue the
  // admission lists use (test/action_colour_test.dart).
  const daycare = AppPalette.violet500;
  const admitted = Color(0xFF3B82F6);
  final colors = context.colors;

  final dt = disposition;
  if (dt == null) {
    final referred = encounter.referredHospitalName;
    if (referred != null && referred.isNotEmpty) {
      return (
        label: 'Referred to $referred',
        color: EncounterDisposition.referToHospital.color,
        icon: LucideIcons.landmark,
      );
    }
    if (followUp?.type == ServiceType.opd) {
      return (
        label: 'OPD Follow-up Booked',
        color: EncounterDisposition.scheduleOpd.color,
        icon: LucideIcons.clipboardList,
      );
    }
    if (followUp?.type == ServiceType.admission) {
      return followUp?.isDaycare == true
          ? (
              label: 'Daycare Admission',
              color: daycare,
              icon: LucideIcons.scissors,
            )
          : (
              label: 'Admitted to Hospital',
              color: admitted,
              icon: LucideIcons.hotel,
            );
    }
    return (
      label: 'Discharged Home',
      color: EncounterDisposition.dischargeHome.color,
      icon: LucideIcons.home,
    );
  }

  switch (dt) {
    case EncounterDisposition.referToHospital:
      final facility =
          order?.receivingFacility ??
          encounter.referredHospitalName ??
          order?.targetDepartment;
      return (
        label: (facility != null && facility.isNotEmpty)
            ? 'Referred to $facility'
            : dt.displayName,
        color: dt.color,
        icon: dt.icon,
      );
    case EncounterDisposition.scheduleOpd:
      return (label: dt.displayName, color: dt.color, icon: dt.icon);
    case EncounterDisposition.inpatientAdmission:
      if (order?.isDaycare == true || followUp?.isDaycare == true) {
        return (
          label:
              (order?.scheduledDate != null ||
                  followUp?.isAdmissionScheduled == true)
              ? 'Daycare Admission Scheduled'
              : 'Daycare Admission',
          color: daycare,
          icon: LucideIcons.scissors,
        );
      }
      return (label: dt.displayName, color: admitted, icon: dt.icon);
    case EncounterDisposition.internalTransfer:
      return (
        label:
            'Internal Transfer (${order?.targetWardName ?? encounter.wardNumber ?? "Inpatient"})',
        color: AppPalette.indigo500,
        icon: dt.icon,
      );
    case EncounterDisposition.dischargeHome:
      return (label: dt.displayName, color: dt.color, icon: dt.icon);
    case EncounterDisposition.leftAgainstMedicalAdvice:
      return (
        label: dt.displayName,
        color: AppPalette.orange600,
        icon: LucideIcons.alertOctagon,
      );
    case EncounterDisposition.deceased:
      return (
        label: dt.displayName,
        color: colors.textMuted,
        icon: LucideIcons.heartCrack,
      );
  }
}

/// The follow-up encounter a discharge booked, as a link to it.
Widget buildEncounterLinkedFollowUpRow(
  BuildContext context,
  ClinicalService followUp,
) {
  final accent = context.colors.accent;
  return AppDetailRow.custom(
    icon: LucideIcons.link,
    label: 'Linked Follow-up',
    valueWidget: ActionChip(
      avatar: Icon(
        followUp.type == ServiceType.opd
            ? LucideIcons.clipboardList
            : (followUp.isDaycare == true
                  ? LucideIcons.scissors
                  : LucideIcons.hotel),
        size: AppDimensions.iconXs,
        color: accent,
      ),
      label: Text(
        '${followUp.type.displayName} #${followUp.id.substring(0, followUp.id.length.clamp(0, 6))}',
        style: context.text.label.copyWith(
          fontWeight: FontWeight.bold,
          color: accent,
        ),
      ),
      color: AppChip.fill(context, unselected: AppColors.tint(accent)),
      side: BorderSide(color: AppColors.tintBorder(accent)),
      onPressed: () => context.push(AppLinks.encounter(followUp.id)),
    ),
  );
}

// --- DISCHARGE CARD ---
///
/// [showActions] adds Revert, Print and Edit; off on the Disposition tab,
/// whose header already has them.
Widget buildEncounterDischargeCard(
  BuildContext context,
  ClinicalService encounter, {
  bool showActions = true,
}) {
  final colors = context.colors;

  final authCtrl = Get.find<AuthController>();
  final canEdit = authCtrl.can(AppPermissions.closeEncounter);

  final dashCtrl = Get.find<DashboardController>();
  final followUp = dashCtrl.allEncounters.firstWhereOrNull(
    (e) => e.parentEncounterId == encounter.id,
  );
  final look = encounterDispositionLook(
    context,
    disposition: encounter.disposition,
    encounter: encounter,
    followUp: followUp,
  );
  final dispColor = look.color;

  return SizedBox(
    width: double.infinity,
    child: AppCard(
      borderColor: AppColors.tintBorder(dispColor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Disposition Header Badge ──
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppBadge(
                label: look.label,
                color: dispColor,
                icon: look.icon,
                outlined: true,
              ),
              AppBadge.neutral(context, 'Discharged Case'),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: AppSpacing.lg),

          buildEncounterDetailRow(
            context,
            LucideIcons.clock,
            'Discharge Date & Time',
            DateFormat(
              'MMMM dd, yyyy • HH:mm',
            ).format(encounter.dischargeDateTime!),
          ),
          if (encounter.referredHospitalName != null &&
              encounter.referredHospitalName!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            buildEncounterDetailRow(
              context,
              LucideIcons.landmark,
              'Referred Facility',
              encounter.referredHospitalName!,
            ),
          ],
          if (followUp != null) ...[
            const SizedBox(height: AppSpacing.md),
            buildEncounterLinkedFollowUpRow(context, followUp),
          ],

          if (showActions &&
              (canEdit || authCtrl.can(AppPermissions.closeEncounter))) ...[
            const SizedBox(height: AppSpacing.lg),
            Divider(height: 1, color: colors.divider),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // Whoever the server lets revert it: close_encounter.
                if (authCtrl.can(AppPermissions.closeEncounter))
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: colors.danger),
                    icon: const Icon(
                      LucideIcons.undo2,
                      size: AppDimensions.iconXs,
                    ),
                    label: const Text('Revert Visit to Active'),
                    onPressed: () {
                      final patientCtrl = Get.find<PatientController>();
                      confirmEncounterDischargeRevert(
                        context,
                        encounter,
                        patientCtrl,
                      );
                    },
                  ),
                if (canEdit) ...[
                  OutlinedButton.icon(
                    icon: const Icon(
                      LucideIcons.printer,
                      size: AppDimensions.iconXs,
                    ),
                    label: const Text('Print Official Summary'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: dispColor,
                      side: BorderSide(color: AppColors.tintBorder(dispColor)),
                    ),
                    onPressed: () async {
                      final activePatient = PatientScope.sessionOrFocused(
                        context,
                      ).selectedPatient.value;
                      if (activePatient != null) {
                        final dxList =
                            await DiagnosisController.activeDiagnosisNamesFor(
                              encounter.id,
                            );
                        if (!context.mounted) return;
                        PrintableDischargeSummaryDialog.show(
                          context,
                          patient: activePatient,
                          encounter: encounter,
                          activeDiagnoses: dxList,
                        );
                      }
                    },
                  ),
                  // A closed visit's disposition is changed by reverting
                  // the discharge, above, not edited in place.
                  if (!encounter.isClosed &&
                      authCtrl.can(AppPermissions.createClinicalPlan))
                    FilledButton.icon(
                      icon: const Icon(
                        LucideIcons.pencil,
                        size: AppDimensions.iconXs,
                      ),
                      label: const Text('Edit Disposition Details'),
                      style: AppButtonStyles.filledIn(dispColor),
                      onPressed: () {
                        ClinicalPlanFormView.open(
                          context,
                          encounterId: encounter.id,
                          encounter: encounter,
                          section: ActionCategory.disposition,
                          type: PlanType.dispositionPlan,
                        );
                      },
                    ),
                ],
              ],
            ),
          ],
        ],
      ),
    ),
  );
}
