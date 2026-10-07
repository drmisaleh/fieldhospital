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
import '../../../../common/widgets/app_toast.dart';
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
      title: const Row(
        children: [
          Icon(
            LucideIcons.undo2,
            size: 18,
            color: Color(0xFFEF4444),
          ),
          SizedBox(width: 10),
          Text('Cancel Visit End'),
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
          const SizedBox(height: 12),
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
        ElevatedButton.icon(
          icon: const Icon(LucideIcons.undo2, size: 14),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFEF4444),
            foregroundColor: Colors.white,
          ),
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
    AppToast.snackbar(
      'Visit End Cancelled',
      'The visit is in progress again.',
    );
  } catch (e) {
    AppToast.snackbar('Revert Error', '$e');
  }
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
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;

  final authCtrl = Get.find<AuthController>();
  final canEdit = authCtrl.can(AppPermissions.closeEncounter);

  // Calculate exact Disposition status & icon
  String disposition;
  Color dispColor;
  IconData dispIcon;

  final dashCtrl = Get.find<DashboardController>();
  final followUp = dashCtrl.allEncounters.firstWhereOrNull(
    (e) => e.parentEncounterId == encounter.id,
  );
  final dt = encounter.disposition;

  if (dt != null) {
    switch (dt) {
      case EncounterDisposition.referToHospital:
        disposition =
            (encounter.referredHospitalName != null &&
                encounter.referredHospitalName!.isNotEmpty)
            ? 'Referred to ${encounter.referredHospitalName}'
            : dt.displayName;
        dispColor = const Color(0xFFD97706);
        dispIcon = LucideIcons.landmark;
      case EncounterDisposition.scheduleOpd:
        disposition = dt.displayName;
        dispColor = const Color(0xFF0D9488);
        dispIcon = LucideIcons.clipboardList;
      case EncounterDisposition.inpatientAdmission:
        if (followUp?.isDaycare == true) {
          disposition = followUp?.isAdmissionScheduled == true
              ? 'Daycare Admission Scheduled'
              : 'Daycare Admission';
          dispColor = const Color(0xFF8B5CF6);
          dispIcon = LucideIcons.scissors;
        } else {
          disposition = dt.displayName;
          dispColor = const Color(0xFF3B82F6);
          dispIcon = LucideIcons.hotel;
        }
      case EncounterDisposition.internalTransfer:
        disposition = 'Internal Transfer (${encounter.wardNumber ?? "Inpatient"})';
        dispColor = const Color(0xFF6366F1);
        dispIcon = LucideIcons.arrowRightLeft;
      case EncounterDisposition.dischargeHome:
        disposition = dt.displayName;
        dispColor = const Color(0xFF10B981);
        dispIcon = LucideIcons.home;
      case EncounterDisposition.leftAgainstMedicalAdvice:
        disposition = dt.displayName;
        dispColor = const Color(0xFFEA580C);
        dispIcon = LucideIcons.alertOctagon;
      case EncounterDisposition.deceased:
        disposition = dt.displayName;
        dispColor = const Color(0xFF64748B);
        dispIcon = LucideIcons.heartCrack;
    }
  } else {
    if (encounter.referredHospitalName != null &&
        encounter.referredHospitalName!.isNotEmpty) {
      disposition = 'Referred to ${encounter.referredHospitalName}';
      dispColor = const Color(0xFFD97706);
      dispIcon = LucideIcons.landmark;
    } else if (followUp?.type == ServiceType.opd) {
      disposition = 'OPD Follow-up Booked';
      dispColor = const Color(0xFF0D9488);
      dispIcon = LucideIcons.clipboardList;
    } else if (followUp?.type == ServiceType.admission) {
      if (followUp?.isDaycare == true) {
        disposition = 'Daycare Admission';
        dispColor = const Color(0xFF8B5CF6);
        dispIcon = LucideIcons.scissors;
      } else {
        disposition = 'Admitted to Hospital';
        dispColor = const Color(0xFF3B82F6);
        dispIcon = LucideIcons.hotel;
      }
    } else {
      disposition = 'Discharged Home';
      dispColor = const Color(0xFF10B981);
      dispIcon = LucideIcons.home;
    }
  }

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: dispColor.withValues(alpha: 0.3)),
      boxShadow: [
        BoxShadow(
          color: dispColor.withValues(alpha: isDark ? 0.15 : 0.04),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Disposition Header Badge ──
        Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: dispColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: dispColor.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(dispIcon, size: 16, color: dispColor),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      disposition,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: dispColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white10
                    : Colors.black.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Discharged Case',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Divider(height: 1),
        const SizedBox(height: 16),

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
          const SizedBox(height: 12),
          buildEncounterDetailRow(
            context,
            LucideIcons.landmark,
            'Referred Facility',
            encounter.referredHospitalName!,
          ),
        ],
        if (followUp != null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.link,
                    size: 16,
                    color: isDark
                        ? Colors.grey[400]
                        : const Color(0xFF64748B),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Linked Follow-up',
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 13,
                      color: isDark
                          ? Colors.grey[400]
                          : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              ActionChip(
                avatar: Icon(
                  followUp.type == ServiceType.opd
                      ? LucideIcons.clipboardList
                      : (followUp.isDaycare == true
                            ? LucideIcons.scissors
                            : LucideIcons.hotel),
                  size: 14,
                  color: theme.primaryColor,
                ),
                label: Text(
                  '${followUp.type.displayName} #${followUp.id.substring(0, followUp.id.length.clamp(0, 6))}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: theme.primaryColor,
                  ),
                ),
                backgroundColor: theme.primaryColor.withValues(alpha: 0.1),
                side: BorderSide(
                  color: theme.primaryColor.withValues(alpha: 0.3),
                ),
                onPressed: () => context.push(AppLinks.encounter(followUp.id)),
              ),
            ],
          ),
        ],

        if (showActions &&
            (canEdit || authCtrl.can(AppPermissions.closeEncounter))) ...[
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Whoever the server lets revert it: close_encounter.
              if (authCtrl.can(AppPermissions.closeEncounter))
                TextButton.icon(
                  icon: const Icon(
                    LucideIcons.undo2,
                    size: 14,
                    color: Color(0xFFEF4444),
                  ),
                  label: const Text(
                    'Revert Visit to Active',
                    style: TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
                  ),
                  onPressed: () {
                    final patientCtrl = Get.find<PatientController>();
                    confirmEncounterDischargeRevert(context, encounter, patientCtrl);
                  },
                ),
              if (canEdit) ...[
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.printer, size: 14),
                  label: const Text('Print Official Summary'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: dispColor,
                    side: BorderSide(color: dispColor.withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () async {
                    final activePatient = PatientScope.sessionOrFocused(context).selectedPatient.value;
                    if (activePatient != null) {
                      final dxList =
                    await DiagnosisController.activeDiagnosisNamesFor(encounter.id);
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
                if (authCtrl.can(AppPermissions.createClinicalPlan))
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.pencil, size: 14),
                  label: const Text('Edit Disposition Details'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: dispColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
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
  );
}
