import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/app_permissions.dart';
import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../common/widgets/app_toast.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../../../app/routes/app_links.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../../../dashboard/controllers/dashboard_controller.dart';
import '../../../controllers/diagnosis_controller.dart';
import '../../../controllers/patient_controller.dart';
import '../../../views/clinical_plan_form_view.dart';
import '../../discharge_encounter_dialog.dart';
import '../../printable_disposition_dialog.dart';
import '../encounter_detail_shared.dart';
import 'encounter_discharge_card.dart';
import '../../../../../../app/theme/app_theme.dart';

/// Where the patient went, and on whose order.
///
/// The tab only exists once there is something to show, so it reads as a
/// single answer: a finished discharge, an order still waiting to be carried
/// out, or a referral out of the hospital.
class EncounterDispositionTab extends StatelessWidget {
  final Patient activePatient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;
  final AuthController authCtrl;
  final List<ClinicalAction> actions;
  final List<ClinicalPlan> plans;

  const EncounterDispositionTab({
    super.key,
    required this.activePatient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
    required this.authCtrl,
    this.actions = const [],
    this.plans = const [],
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    final allDispOrders = actions.whereType<DispositionActionOrder>().toList();
    final activeDispOrders = allDispOrders.where((d) => d.status != 'cancelled').toList();
    final cancelledDispOrders = allDispOrders.where((d) => d.status == 'cancelled').toList();
    final primaryDispOrder = activeDispOrders.isNotEmpty ? activeDispOrders.first : allDispOrders.firstOrNull;

    final referralOrders = actions.whereType<ReferralActionOrder>().toList();
    final isDischarged = encounter.dischargeDateTime != null;
    final hasReferral = referralOrders.isNotEmpty ||
        (primaryDispOrder?.disposition == EncounterDisposition.referToHospital) ||
        (encounter.disposition == EncounterDisposition.referToHospital);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. UNIFIED SECTION HEADER WITH SINGLE CONTEXTUAL ACTION TOOLBAR
        buildEncounterSectionHeader(
          context,
          title: 'Disposition & Referral',
          icon: LucideIcons.share2,
          color: const Color(0xFF4F46E5),
          trailing: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Single Print Action: prints Referral Letter if referral, otherwise Discharge Summary
              OutlinedButton.icon(
                icon: Icon(hasReferral ? LucideIcons.landmark : LucideIcons.printer, size: 14),
                label: Text(hasReferral ? 'Print Referral Letter' : 'Print Discharge Summary'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: hasReferral ? const Color(0xFFD97706) : const Color(0xFF10B981),
                  side: BorderSide(color: (hasReferral ? const Color(0xFFD97706) : const Color(0xFF10B981)).withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () async {
                  final dxList =
                    await DiagnosisController.activeDiagnosisNamesFor(encounter.id);
                if (!context.mounted) return;
                  if (hasReferral) {
                    if (primaryDispOrder != null && primaryDispOrder.disposition == EncounterDisposition.referToHospital) {
                      PrintableReferralLetterDialog.show(
                        context,
                        patient: activePatient,
                        encounter: encounter,
                        dispositionOrder: primaryDispOrder,
                        activeDiagnoses: dxList,
                        clinicianName: primaryDispOrder.requestedById != null
                            ? authCtrl.getUserName(primaryDispOrder.requestedById!)
                            : primaryDispOrder.requestedBy,
                      );
                    } else if (referralOrders.isNotEmpty) {
                      PrintableReferralLetterDialog.show(
                        context,
                        patient: activePatient,
                        encounter: encounter,
                        referralOrder: referralOrders.first,
                        activeDiagnoses: dxList,
                        clinicianName: authCtrl.getUserName(referralOrders.first.requestedById),
                      );
                    } else {
                      PrintableReferralLetterDialog.show(
                        context,
                        patient: activePatient,
                        encounter: encounter,
                        activeDiagnoses: dxList,
                        clinicianName: authCtrl.user.value?.name ?? 'Attending Clinician',
                      );
                    }
                  } else {
                    PrintableDischargeSummaryDialog.show(
                      context,
                      patient: activePatient,
                      encounter: encounter,
                      dispositionOrder: primaryDispOrder,
                      activeDiagnoses: dxList,
                      clinicianName: authCtrl.user.value?.name ?? 'Attending Clinician',
                    );
                  }
                },
              ),

              // Single Edit / Update Disposition Action
              if (canEdit && authCtrl.can(AppPermissions.createClinicalPlan))
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.pencil, size: 14),
                  label: const Text('Edit Disposition'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () {
                    ClinicalPlanFormView.open(
                      context,
                      encounterId: encounter.id,
                      patient: activePatient,
                      encounter: encounter,
                      section: ActionCategory.disposition,
                      type: PlanType.dispositionPlan,
                    );
                  },
                ),

              // Revert, for whoever the server lets do it: close_encounter.
              if (isDischarged && authCtrl.can(AppPermissions.closeEncounter))
                TextButton.icon(
                  icon: const Icon(LucideIcons.undo2, size: 14, color: Color(0xFFEF4444)),
                  label: const Text(
                    'Revert Visit',
                    style: TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
                  ),
                  onPressed: () => confirmEncounterDischargeRevert(context, encounter, patientCtrl),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. PRIMARY DISPOSITION DISPLAY: EITHER FINALIZED DISCHARGE OR PENDING ORDER
        if (isDischarged) ...[
          // When already discharged:
          if (primaryDispOrder != null)
            buildEncounterFinalizedDischargeCard(
              context,
              activePatient,
              encounter,
              primaryDispOrder,
              isDark,
              theme,
              canEdit,
              patientCtrl,
              authCtrl,
            )
          else
            buildEncounterDischargeCard(context, encounter, showActions: false),
          const SizedBox(height: 16),
        ] else ...[
          // When visit is still in progress (pending execution):
          if (primaryDispOrder != null)
            buildEncounterPendingDispositionCard(
              context,
              activePatient,
              encounter,
              primaryDispOrder,
              isDark,
              theme,
              canEdit,
              patientCtrl,
              authCtrl,
            )
          else if (referralOrders.isEmpty)
            buildEncounterEmptyDispositionBanner(context, encounter, activePatient, canEdit, authCtrl),
          const SizedBox(height: 16),
        ],

        // 3. ANY STANDALONE REFERRAL ORDERS (if distinct from primary disposition order)
        if (referralOrders.isNotEmpty) ...[
          buildEncounterSectionHeader(
            context,
            title: 'Referral Orders (${referralOrders.length})',
            icon: LucideIcons.landmark,
            color: const Color(0xFFD97706),
          ),
          const SizedBox(height: 12),
          ...referralOrders.map(
            (ref) => buildEncounterReferralActionOrderCard(
              context,
              activePatient,
              encounter,
              ref,
              isDark,
              theme,
              canEdit,
              patientCtrl,
            ),
          ),
          const SizedBox(height: 16),
        ],

        // 4. CANCELLED DISPOSITION ORDERS (Expandable history so they don't clutter)
        if (cancelledDispOrders.isNotEmpty) ...[
          buildEncounterCancelledDispositionOrdersTile(context, cancelledDispOrders, isDark, authCtrl),
          const SizedBox(height: 16),
        ],

        // 5. DOCUMENTED CLINICAL DISCHARGE NOTES
        buildEncounterDischargeSummaryClinicalNotes(
          context,
          encounter,
          patientCtrl,
          isDark,
        ),
      ],
    );
  }
}

/// Single unified card shown when an encounter has been discharged with an executed disposition order.
Widget buildEncounterFinalizedDischargeCard(
  BuildContext context,
  Patient activePatient,
  ClinicalService encounter,
  DispositionActionOrder order,
  bool isDark,
  ThemeData theme,
  bool canEdit,
  PatientController patientCtrl,
  AuthController authCtrl,
) {
  final isReferral = order.disposition == EncounterDisposition.referToHospital;

  // Calculate exact Disposition status & icon
  String disposition;
  Color dispColor;
  IconData dispIcon;

  final dashCtrl = Get.find<DashboardController>();
  final followUp = dashCtrl.allEncounters.firstWhereOrNull(
    (e) => e.parentEncounterId == encounter.id,
  );
  final dt = encounter.disposition ?? order.disposition;

  switch (dt) {
    case EncounterDisposition.referToHospital:
      final facility = order.receivingFacility ?? encounter.referredHospitalName ?? order.targetDepartment;
      disposition = (facility != null && facility.isNotEmpty)
          ? 'Referred to $facility'
          : dt.displayName;
      dispColor = const Color(0xFFD97706);
      dispIcon = LucideIcons.landmark;
    case EncounterDisposition.scheduleOpd:
      disposition = dt.displayName;
      dispColor = const Color(0xFF0D9488);
      dispIcon = LucideIcons.clipboardList;
    case EncounterDisposition.inpatientAdmission:
      if (order.isDaycare == true || followUp?.isDaycare == true) {
        disposition = (order.scheduledDate != null || followUp?.isAdmissionScheduled == true)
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
      disposition = 'Internal Transfer (${order.targetWardName ?? encounter.wardNumber ?? "Inpatient"})';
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

  final dischargeTime = encounter.dischargeDateTime ?? order.executedAt ?? DateTime.now();
  final executorId = order.executedById ?? encounter.dischargedById;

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
        // ── Disposition Header Badge & Timestamps ──
        Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                color: const Color(0xFF10B981).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.checkCheck, size: 12, color: Color(0xFF10B981)),
                  SizedBox(width: 4),
                  Text(
                    'Discharged & Finalized',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Divider(height: 1),
        const SizedBox(height: 14),

        // Date / Time / Executor
        buildEncounterDetailRow(
          context,
          LucideIcons.clock,
          'Discharge Finalized',
          '${DateFormat("MMMM dd, yyyy • HH:mm").format(dischargeTime)}${executorId != null ? " • Carried out by ${authCtrl.getUserName(executorId)}" : ""}',
        ),

        // Linked Follow-up Encounter if any
        if (followUp != null) ...[
          const SizedBox(height: 10),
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
                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Linked Follow-up',
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 13,
                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              ActionChip(
                avatar: Icon(
                  followUp.type == ServiceType.opd
                      ? LucideIcons.clipboardList
                      : (followUp.isDaycare == true ? LucideIcons.scissors : LucideIcons.hotel),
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
                side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3)),
                onPressed: () => context.push(AppLinks.encounter(followUp.id)),
              ),
            ],
          ),
        ],

        const SizedBox(height: 14),
        const Divider(height: 1),
        const SizedBox(height: 14),

        // Doctor's Order Details
        if (order.conditionAtDisposition != null && order.conditionAtDisposition!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.activity, 'Condition at Disposition', order.conditionAtDisposition!),
          const SizedBox(height: 8),
        ],
        if (order.receivingFacility != null && order.receivingFacility!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.landmark, 'Receiving Facility', order.receivingFacility!),
          const SizedBox(height: 8),
        ],
        if (order.targetDepartment != null && order.targetDepartment!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.building2, 'Target Department', order.targetDepartment!),
          const SizedBox(height: 8),
        ],
        if (isReferral && order.transferReason != null && order.transferReason!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.helpCircle, 'Referral Reason', order.transferReason!),
          const SizedBox(height: 8),
        ],
        if (isReferral && (order.transportMode != null || order.escortPersonnel != null)) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.ambulance,
            'Transport & Escort',
            [
              ?order.transportMode,
              if (order.escortPersonnel != null) 'Escort: ${order.escortPersonnel}',
            ].join(' • '),
          ),
          const SizedBox(height: 8),
        ],
        if (isReferral &&
            (order.receivingPhysician?.isNotEmpty == true || order.receivingContact?.isNotEmpty == true)) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.userCheck,
            'Receiving Contact',
            [order.receivingPhysician, order.receivingContact].where((s) => s != null && s.isNotEmpty).join(' • '),
          ),
          const SizedBox(height: 8),
        ],
        if (isReferral && order.enRouteSupport?.isNotEmpty == true) ...[
          buildEncounterDetailRow(context, LucideIcons.activity, 'En-route Support', order.enRouteSupport!),
          const SizedBox(height: 8),
        ],
        if (order.targetWardName != null && order.targetWardName!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.hotel, 'Target Ward', '${order.targetWardName}${order.bedNumber != null ? " • Bed ${order.bedNumber}" : ""}'),
          const SizedBox(height: 8),
        ],
        if (order.targetClinicName != null && order.targetClinicName!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.clipboardList, 'Outpatient Clinic', order.targetClinicName!),
          const SizedBox(height: 8),
        ],
        if (order.followUpDate != null) ...[
          buildEncounterDetailRow(context, LucideIcons.calendarClock, 'Scheduled Date', DateFormat('MMMM dd, yyyy • HH:mm').format(order.followUpDate!)),
          const SizedBox(height: 8),
        ],

        // Take-Home Medications Box
        if (order.takeHomeMedications != null && order.takeHomeMedications!.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(LucideIcons.pill, size: 14, color: Color(0xFF10B981)),
                    SizedBox(width: 6),
                    Text(
                      'Prescribed Take-Home Medications',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF10B981)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ...order.takeHomeMedications!.map((m) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('• $m', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                )),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        if (order.instructions != null && order.instructions!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.fileText, 'Doctor Instructions', order.instructions!),
          const SizedBox(height: 8),
        ],
        if (order.dischargeSummary != null && order.dischargeSummary!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.clipboardCheck, 'Discharge Summary', order.dischargeSummary!),
          const SizedBox(height: 8),
        ],

        // Bedside Execution Verification Record (What was confirmed at bedside)
        if (order.execution != null) ...[
          const SizedBox(height: 6),
          buildEncounterDispositionExecutionBox(context, order),
        ],
      ],
    ),
  );
}

/// Card shown when a disposition has been ordered by a doctor and is awaiting bedside execution by a nurse.
Widget buildEncounterPendingDispositionCard(
  BuildContext context,
  Patient activePatient,
  ClinicalService encounter,
  DispositionActionOrder order,
  bool isDark,
  ThemeData theme,
  bool canEdit,
  PatientController patientCtrl,
  AuthController authCtrl,
) {
  Color statusColor;
  switch (order.status.toLowerCase()) {
    case 'dispatched':
    case 'in_transit':
    case 'intransit':
    case 'in_progress':
    case 'inprogress':
      statusColor = const Color(0xFF3B82F6);
      break;
    default:
      statusColor = const Color(0xFFD97706);
  }

  final isReferral = order.disposition == EncounterDisposition.referToHospital;

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: (isReferral ? const Color(0xFFD97706) : const Color(0xFF475569)).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                isReferral ? LucideIcons.landmark : LucideIcons.share2,
                size: 18,
                color: isReferral ? const Color(0xFFD97706) : const Color(0xFF475569),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.title,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ordered by ${order.requestedById != null ? authCtrl.getUserName(order.requestedById!) : order.requestedBy} • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.createdAt)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: statusColor.withValues(alpha: 0.3)),
              ),
              child: Text(
                order.status == 'ordered' ? 'AWAITING EXECUTION' : order.status.replaceAll('_', ' ').toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Divider(height: 1),
        const SizedBox(height: 12),
        if (order.conditionAtDisposition != null && order.conditionAtDisposition!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.activity, 'Condition at Disposition', order.conditionAtDisposition!),
          const SizedBox(height: 8),
        ],
        if (order.receivingFacility != null && order.receivingFacility!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.landmark, 'Receiving Facility', order.receivingFacility!),
          const SizedBox(height: 8),
        ],
        if (order.targetDepartment != null && order.targetDepartment!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.building2, 'Target Department', order.targetDepartment!),
          const SizedBox(height: 8),
        ],
        if (isReferral && order.transferReason != null && order.transferReason!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.helpCircle, 'Referral Reason', order.transferReason!),
          const SizedBox(height: 8),
        ],
        if (isReferral && (order.transportMode != null || order.escortPersonnel != null)) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.ambulance,
            'Transport & Escort',
            [
              ?order.transportMode,
              if (order.escortPersonnel != null) 'Escort: ${order.escortPersonnel}',
            ].join(' • '),
          ),
          const SizedBox(height: 8),
        ],
        if (isReferral &&
            (order.receivingPhysician?.isNotEmpty == true ||
                order.receivingContact?.isNotEmpty == true)) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.userCheck,
            'Receiving Contact',
            [order.receivingPhysician, order.receivingContact]
                .where((s) => s != null && s.isNotEmpty)
                .join(' • '),
          ),
          const SizedBox(height: 8),
        ],
        if (isReferral && order.enRouteSupport?.isNotEmpty == true) ...[
          buildEncounterDetailRow(context, LucideIcons.activity, 'En-route Support', order.enRouteSupport!),
          const SizedBox(height: 8),
        ],
        if (order.targetWardName != null && order.targetWardName!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.hotel, 'Target Inpatient Ward', '${order.targetWardName}${order.bedNumber != null ? " • Bed ${order.bedNumber}" : ""}'),
          const SizedBox(height: 8),
        ],
        if (order.targetClinicName != null && order.targetClinicName!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.clipboardList, 'Outpatient Clinic', order.targetClinicName!),
          const SizedBox(height: 8),
        ],
        if (order.followUpDate != null) ...[
          buildEncounterDetailRow(context, LucideIcons.calendarClock, 'Target / Scheduled Date', DateFormat('MMMM dd, yyyy • HH:mm').format(order.followUpDate!)),
          const SizedBox(height: 8),
        ],

        // Take-Home Medications Box
        if (order.takeHomeMedications != null && order.takeHomeMedications!.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(LucideIcons.pill, size: 14, color: Color(0xFF10B981)),
                    SizedBox(width: 6),
                    Text(
                      'Prescribed Take-Home Medications',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF10B981)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ...order.takeHomeMedications!.map((m) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('• $m', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                )),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        // Pre-Discharge Safety Checklist Badges
        if (order.checklistItems != null && order.checklistItems!.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: order.checklistItems!.map((chk) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.actionBright.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppTheme.actionBright.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.check, size: 12, color: AppTheme.actionBright),
                    const SizedBox(width: 4),
                    Text(chk, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.actionBright)),
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
        ],

        if (order.instructions != null && order.instructions!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.fileText, 'Instructions & Handover Notes', order.instructions!),
          const SizedBox(height: 8),
        ],
        if (order.dischargeSummary != null && order.dischargeSummary!.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.clipboardCheck, 'Discharge Summary', order.dischargeSummary!),
          const SizedBox(height: 8),
        ],

        // Bedside Execution Action Row (NO duplicate print button here)
        if (canEdit && order.isOpen) ...[
          const SizedBox(height: 6),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (isReferral && order.status == 'ordered')
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.ambulance, size: 14),
                  label: const Text('Mark Dispatched'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.actionBright,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  onPressed: () async {
                    try {
                      await patientCtrl.patientRepo.db
                          .dispatchDispositionOrder(order.id);
                      AppToast.snackbar('Referral', 'Referral marked dispatched');
                    } catch (e) {
                      AppToast.snackbar('Dispatch Error', '$e');
                    }
                  },
                ),
              if (isReferral &&
                  (order.status == 'dispatched' || order.status == 'in_transit'))
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.checkCheck, size: 14),
                  label: const Text('Confirm Handover Complete'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  onPressed: () => DischargeEncounterDialog.show(
                    context,
                    encounter: encounter,
                    patientId: activePatient.id,
                    pendingDispositionOrder: order,
                  ),
                ),
              if (!isReferral && order.status != 'completed' && order.status != 'executed') ...[
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.clipboardCheck, size: 14),
                  // A transfer moves the patient and leaves the encounter
                  // open; it is not a discharge.
                  label: Text(
                    order.disposition == EncounterDisposition.internalTransfer
                        ? 'Carry Out Transfer'
                        : 'Execute & Finalize Discharge',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  onPressed: () {
                    DischargeEncounterDialog.show(
                      context,
                      encounter: encounter,
                      patientId: activePatient.id,
                      pendingDispositionOrder: order,
                    );
                  },
                ),
              ],
              if (authCtrl.can(AppPermissions.createClinicalPlan))
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.x, size: 14),
                  label: const Text('Cancel Order'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: const BorderSide(color: Color(0xFFEF4444)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: () =>
                      confirmEncounterCancelDispositionOrder(context, order, patientCtrl),
                ),
            ],
          ),
        ],
      ],
    ),
  );
}

/// Empty state banner when no disposition order has been placed.
Widget buildEncounterEmptyDispositionBanner(
  BuildContext context,
  ClinicalService encounter,
  Patient activePatient,
  bool canEdit,
  AuthController authCtrl,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Column(
      children: [
        Icon(
          LucideIcons.clipboardList,
          size: 36,
          color: isDark ? Colors.grey[500] : const Color(0xFF94A3B8),
        ),
        const SizedBox(height: 12),
        const Text(
          'No Active Disposition Order',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 4),
        Text(
          'A clinician can create a discharge, transfer, or referral plan for this encounter.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
          ),
        ),
        if (canEdit && authCtrl.can(AppPermissions.createClinicalPlan)) ...[
          const SizedBox(height: 16),
          ElevatedButton.icon(
            icon: const Icon(LucideIcons.plus, size: 14),
            label: const Text('Create Disposition Plan'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            onPressed: () {
              ClinicalPlanFormView.open(
                context,
                encounterId: encounter.id,
                patient: activePatient,
                encounter: encounter,
                section: ActionCategory.disposition,
                type: PlanType.dispositionPlan,
              );
            },
          ),
        ],
      ],
    ),
  );
}

/// Subtle expandable tile showing past cancelled disposition orders for audit history.
Widget buildEncounterCancelledDispositionOrdersTile(
  BuildContext context,
  List<DispositionActionOrder> cancelledOrders,
  bool isDark,
  AuthController authCtrl,
) {
  return Container(
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: const Icon(LucideIcons.history, size: 18, color: Color(0xFF94A3B8)),
        title: Text(
          'Cancelled Disposition Orders (${cancelledOrders.length})',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
          ),
        ),
        children: cancelledOrders.map((order) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(LucideIcons.xCircle, size: 14, color: Color(0xFFEF4444)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${order.title} • Ordered by ${order.requestedById != null ? authCtrl.getUserName(order.requestedById!) : order.requestedBy} • ${DateFormat("MMM dd, yyyy").format(order.createdAt)}',
                    style: TextStyle(
                      fontSize: 12,
                      decoration: TextDecoration.lineThrough,
                      color: isDark ? Colors.grey[500] : const Color(0xFF94A3B8),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'CANCELLED',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    ),
  );
}

Future<void> confirmEncounterCancelDispositionOrder(
  BuildContext context,
  DispositionActionOrder order,
  PatientController patientCtrl,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Cancel disposition order?'),
      content: Text(
        '${order.title} will be cancelled, and a new disposition can then be ordered.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep Order'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Cancel Order'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  try {
    await patientCtrl.patientRepo.db.updateActionStatus(
      collectionName: order.actionCategory.collectionName,
      actionId: order.id,
      newStatus: 'cancelled',
    );
    AppToast.snackbar('Disposition', 'Order cancelled');
  } catch (e) {
    AppToast.snackbar('Cancel Error', '$e');
  }
}

/// The bedside record kept when a disposition order was carried out.
Widget buildEncounterDispositionExecutionBox(
  BuildContext context,
  DispositionActionOrder order,
) {
  final done = order.execution!;
  final authCtrl = Get.find<AuthController>();
  const green = Color(0xFF10B981);
  final heading = StringBuffer('Carried out');
  if (order.executedById != null) {
    heading.write(' by ${authCtrl.getUserName(order.executedById!)}');
  }
  if (order.executedAt != null) {
    heading.write(' • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.executedAt!)}');
  }
  final verified = done.verifiedChecklist ?? const <String>[];

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: green.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: green.withValues(alpha: 0.3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.clipboardCheck, size: 14, color: green),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                heading.toString(),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: green),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (done.conditionAtDischarge != null) ...[
          buildEncounterDetailRow(context, LucideIcons.activity, 'Condition at Discharge', done.conditionAtDischarge!),
          const SizedBox(height: 6),
        ],
        if (done.receivingFacility != null) ...[
          buildEncounterDetailRow(context, LucideIcons.landmark, 'Handed Over To', done.receivingFacility!),
          const SizedBox(height: 6),
        ],
        if (done.transportMode != null || done.escortPersonnel != null) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.ambulance,
            'Transport & Escort',
            [
              ?done.transportMode,
              if (done.escortPersonnel != null) 'Escort: ${done.escortPersonnel}',
              if (done.enRouteSupport != null) done.enRouteSupport!,
            ].join(' • '),
          ),
          const SizedBox(height: 6),
        ],
        if (done.receivingPhysician != null || done.receivingContact != null) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.userCheck,
            'Received By',
            [?done.receivingPhysician, ?done.receivingContact].join(' • '),
          ),
          const SizedBox(height: 6),
        ],
        if (done.takeHomeMedications?.isNotEmpty == true) ...[
          buildEncounterDetailRow(context, LucideIcons.pill, 'Take-Home Medications Given', done.takeHomeMedications!.join(', ')),
          const SizedBox(height: 6),
        ],
        if (done.instructions != null) ...[
          buildEncounterDetailRow(context, LucideIcons.fileText, 'Instructions Given', done.instructions!),
          const SizedBox(height: 6),
        ],
        buildEncounterDetailRow(
          context,
          LucideIcons.listChecks,
          'Bedside Checklist',
          verified.isEmpty ? 'Not verified' : verified.join(', '),
        ),
        if (done.checklistExceptions != null) ...[
          const SizedBox(height: 6),
          buildEncounterDetailRow(context, LucideIcons.alertTriangle, 'Checklist Exceptions', done.checklistExceptions!),
        ],
      ],
    ),
  );
}

Widget buildEncounterReferralActionOrderCard(
  BuildContext context,
  Patient activePatient,
  ClinicalService encounter,
  ReferralActionOrder order,
  bool isDark,
  ThemeData theme,
  bool canEdit,
  PatientController patientCtrl,
) {
  final authCtrl = Get.find<AuthController>();
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFD97706).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(LucideIcons.landmark, size: 18, color: Color(0xFFD97706)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Referral to ${order.targetFacility} (${order.targetDepartment})',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ordered by ${authCtrl.getUserName(order.requestedById)} • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.createdAt)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFD97706).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.3)),
              ),
              child: Text(
                order.status.toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFD97706),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Divider(height: 1),
        const SizedBox(height: 12),
        if (order.reason.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.helpCircle, 'Referral Reason', order.reason),
          const SizedBox(height: 8),
        ],
        if ((order.receivingPhysician != null && order.receivingPhysician!.isNotEmpty) ||
            (order.receivingContact != null && order.receivingContact!.isNotEmpty)) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.userCheck,
            'Receiving Contact',
            '${order.receivingPhysician ?? ""}${order.receivingContact?.isNotEmpty == true ? " (${order.receivingContact})" : ""}',
          ),
          const SizedBox(height: 8),
        ],
        if ((order.transportMode != null && order.transportMode!.isNotEmpty) ||
            (order.escortPersonnel != null && order.escortPersonnel!.isNotEmpty)) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.ambulance,
            'Transport & Escort',
            '${order.transportMode ?? ""}${order.escortPersonnel?.isNotEmpty == true ? " • Escort: ${order.escortPersonnel}" : ""}',
          ),
          const SizedBox(height: 8),
        ],
        if (order.clinicalSummary.isNotEmpty) ...[
          buildEncounterDetailRow(context, LucideIcons.fileText, 'Clinical Summary & Handover', order.clinicalSummary),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 6),
        const Divider(height: 1),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(LucideIcons.printer, size: 14),
          label: const Text('Print Referral Handover Letter'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFD97706),
            side: BorderSide(color: const Color(0xFFD97706).withValues(alpha: 0.5)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          ),
          onPressed: () async {
            final dxList =
                    await DiagnosisController.activeDiagnosisNamesFor(encounter.id);
                if (!context.mounted) return;
            PrintableReferralLetterDialog.show(
              context,
              patient: activePatient,
              encounter: encounter,
              referralOrder: order,
              activeDiagnoses: dxList,
              clinicianName: authCtrl.getUserName(order.requestedById),
            );
          },
        ),
      ],
    ),
  );
}

Widget buildEncounterDischargeSummaryClinicalNotes(
  BuildContext context,
  ClinicalService encounter,
  PatientController patientCtrl,
  bool isDark,
) {
  final entries = PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries
      .where(
        (e) =>
            e.entryTitle.toLowerCase().contains('discharge') ||
            e.entryTitle.toLowerCase().contains('disposition') ||
            (e.genericNote != null &&
                e.genericNote!.title.toLowerCase().contains('discharge')),
      )
      .toList();

  if (entries.isEmpty) return const SizedBox.shrink();

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      buildEncounterSectionHeader(
        context,
        title: 'Documented Discharge Notes (${entries.length})',
        icon: LucideIcons.fileText,
        color: const Color(0xFF10B981),
      ),
      const SizedBox(height: 12),
      ...entries.map((entry) {
        final noteContent = entry.genericNote?.content ??
            entry.clinicalProgress?.plan ??
            entry.clinicalProgress?.subjective ??
            entry.initialAssessment?.chiefComplaint ??
            '';

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    entry.entryTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Color(0xFF10B981),
                    ),
                  ),
                  Text(
                    DateFormat('MMM dd, yyyy • HH:mm').format(entry.createdAt),
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              if (noteContent.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  noteContent,
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
              ],
              if (entry.authorName.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Author: ${entry.authorName} (${entry.authorRole})',
                  style: TextStyle(
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                  ),
                ),
              ],
            ],
          ),
        );
      }),
    ],
  );
}

// --- GENERAL HELPER WIDGETS ---
