import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/app_permissions.dart';
import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../design_system/design_system.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../../../dashboard/controllers/dashboard_controller.dart';
import '../../../controllers/diagnosis_controller.dart';
import '../../../controllers/patient_controller.dart';
import '../../../views/clinical_plan_form_view.dart';
import '../../discharge_encounter_dialog.dart';
import '../../printable_disposition_dialog.dart';
import '../encounter_detail_shared.dart';
import 'encounter_discharge_card.dart';

/// The disposition section's own hue: its header, and the buttons that
/// order or change a disposition.
const _dispositionHue = Color(0xFF4F46E5);

/// A referral's hue, wherever one is shown.
final _referralHue = EncounterDisposition.referToHospital.color;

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
    final colors = context.colors;

    final allDispOrders = actions.whereType<DispositionActionOrder>().toList();
    final activeDispOrders = allDispOrders.where((d) => d.status != 'cancelled').toList();
    final cancelledDispOrders = allDispOrders.where((d) => d.status == 'cancelled').toList();
    final primaryDispOrder = activeDispOrders.isNotEmpty ? activeDispOrders.first : allDispOrders.firstOrNull;

    final referralOrders = actions.whereType<ReferralActionOrder>().toList();
    final isDischarged = encounter.dischargeDateTime != null;
    final hasReferral = referralOrders.isNotEmpty ||
        (primaryDispOrder?.disposition == EncounterDisposition.referToHospital) ||
        (encounter.disposition == EncounterDisposition.referToHospital);
    final printHue = hasReferral ? _referralHue : colors.success;

    // 1. UNIFIED SECTION HEADER WITH SINGLE CONTEXTUAL ACTION TOOLBAR
    final toolbar = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // Single Print Action: prints Referral Letter if referral, otherwise Discharge Summary
        OutlinedButton.icon(
          icon: Icon(
            hasReferral ? LucideIcons.landmark : LucideIcons.printer,
            size: AppDimensions.iconXs,
          ),
          label: Text(hasReferral ? 'Print Referral Letter' : 'Print Discharge Summary'),
          style: OutlinedButton.styleFrom(
            foregroundColor: printHue,
            side: BorderSide(color: AppColors.tintBorder(printHue)),
          ).merge(AppButtonStyles.dense()),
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
          FilledButton.icon(
            icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconXs),
            label: const Text('Edit Disposition'),
            style: AppButtonStyles.filledIn(_dispositionHue).merge(AppButtonStyles.dense()),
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
            style: TextButton.styleFrom(foregroundColor: colors.danger),
            icon: const Icon(LucideIcons.undo2, size: AppDimensions.iconXs),
            label: const Text('Revert Visit'),
            onPressed: () => confirmEncounterDischargeRevert(context, encounter, patientCtrl),
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The actions sit beside the title while they fit, and under it when
        // the pane is narrow or the text is large.
        LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth / AppDimensions.textFactor(context) <
                AppBreakpoints.compact;
            const title = 'Disposition & Referral';
            if (!stacked) {
              return buildEncounterSectionHeader(
                context,
                title: title,
                icon: LucideIcons.share2,
                color: _dispositionHue,
                trailing: toolbar,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                buildEncounterSectionHeader(
                  context,
                  title: title,
                  icon: LucideIcons.share2,
                  color: _dispositionHue,
                ),
                const SizedBox(height: AppSpacing.sm),
                toolbar,
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.lg),

        // 2. PRIMARY DISPOSITION DISPLAY: EITHER FINALIZED DISCHARGE OR PENDING ORDER
        if (isDischarged) ...[
          // When already discharged:
          if (primaryDispOrder != null)
            buildEncounterFinalizedDischargeCard(
              context,
              activePatient,
              encounter,
              primaryDispOrder,
              canEdit,
              patientCtrl,
              authCtrl,
            )
          else
            buildEncounterDischargeCard(context, encounter, showActions: false),
          const SizedBox(height: AppSpacing.lg),
        ] else ...[
          // When visit is still in progress (pending execution):
          if (primaryDispOrder != null)
            buildEncounterPendingDispositionCard(
              context,
              activePatient,
              encounter,
              primaryDispOrder,
              canEdit,
              patientCtrl,
              authCtrl,
            )
          else if (referralOrders.isEmpty)
            buildEncounterEmptyDispositionBanner(context, encounter, activePatient, canEdit, authCtrl),
          const SizedBox(height: AppSpacing.lg),
        ],

        // 3. ANY STANDALONE REFERRAL ORDERS (if distinct from primary disposition order)
        if (referralOrders.isNotEmpty) ...[
          buildEncounterSectionHeader(
            context,
            title: 'Referral Orders (${referralOrders.length})',
            icon: LucideIcons.landmark,
            color: _referralHue,
          ),
          const SizedBox(height: AppSpacing.md),
          ...referralOrders.map(
            (ref) => buildEncounterReferralActionOrderCard(
              context,
              activePatient,
              encounter,
              ref,
              canEdit,
              patientCtrl,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],

        // 4. CANCELLED DISPOSITION ORDERS (Expandable history so they don't clutter)
        if (cancelledDispOrders.isNotEmpty) ...[
          buildEncounterCancelledDispositionOrdersTile(context, cancelledDispOrders, authCtrl),
          const SizedBox(height: AppSpacing.lg),
        ],

        // 5. DOCUMENTED CLINICAL DISCHARGE NOTES
        buildEncounterDischargeSummaryClinicalNotes(
          context,
          encounter,
          patientCtrl,
        ),
      ],
    );
  }
}

/// A full-width card. [AppCard] sizes to its content; these cards span the
/// tab whatever they hold.
Widget _fullWidthCard({
  required Widget child,
  Color? borderColor,
}) =>
    SizedBox(
      width: double.infinity,
      child: AppCard(borderColor: borderColor, child: child),
    );

/// A box in [hue], set into a card: the take-home medicines, the bedside
/// record.
Widget _tintedBox({required Color hue, required Widget child}) => SizedBox(
      width: double.infinity,
      child: AppCard(
        padding: AppInsets.cardDense,
        radius: AppRadius.inset,
        color: AppColors.tint(hue),
        borderColor: AppColors.tintBorder(hue),
        child: child,
      ),
    );

/// A tinted box's heading: an icon and a bold line in its hue.
Widget _tintedBoxHeading(
  BuildContext context, {
  required IconData icon,
  required String text,
  required Color hue,
}) =>
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: AppDimensions.iconXs, color: hue),
        const SizedBox(width: AppSpacing.xsPlus),
        Expanded(
          child: Text(
            text,
            style: context.text.label.copyWith(
              fontWeight: FontWeight.bold,
              color: hue,
            ),
          ),
        ),
      ],
    );

/// The top of an order's card: its icon tile, its title and who ordered it
/// when, and its status. The status moves under the title when both do not
/// fit on one line.
Widget _orderCardHeader(
  BuildContext context, {
  required IconData icon,
  required Color hue,
  required String title,
  required String subtitle,
  required String status,
  required Color statusHue,
}) {
  return Row(
    children: [
      AppIconTile(icon: icon, color: hue),
      const SizedBox(width: AppSpacing.md),
      Expanded(
        child: Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  subtitle,
                  style: context.text.bodySmall.copyWith(
                    color: context.colors.textMuted,
                  ),
                ),
              ],
            ),
            AppBadge(label: status, color: statusHue, outlined: true),
          ],
        ),
      ),
    ],
  );
}

/// What a disposition order says, as label/value rows: where, why, how, and
/// what the patient takes home. Shared by the finalized and the pending
/// card, which name a few rows differently; [beforeInstructions] is what the
/// pending card adds above the instructions (its checklist).
List<Widget> _dispositionOrderDetails(
  BuildContext context,
  DispositionActionOrder order, {
  required String wardLabel,
  required String dateLabel,
  required String instructionsLabel,
  List<Widget> beforeInstructions = const [],
}) {
  final isReferral = order.disposition == EncounterDisposition.referToHospital;
  List<Widget> row(IconData icon, String label, String value) => [
        buildEncounterDetailRow(context, icon, label, value),
        const SizedBox(height: AppSpacing.sm),
      ];
  return [
    if (order.conditionAtDisposition != null && order.conditionAtDisposition!.isNotEmpty)
      ...row(LucideIcons.activity, 'Condition at Disposition', order.conditionAtDisposition!),
    if (order.receivingFacility != null && order.receivingFacility!.isNotEmpty)
      ...row(LucideIcons.landmark, 'Receiving Facility', order.receivingFacility!),
    if (order.targetDepartment != null && order.targetDepartment!.isNotEmpty)
      ...row(LucideIcons.building2, 'Target Department', order.targetDepartment!),
    if (isReferral && order.transferReason != null && order.transferReason!.isNotEmpty)
      ...row(LucideIcons.helpCircle, 'Referral Reason', order.transferReason!),
    if (isReferral && (order.transportMode != null || order.escortPersonnel != null))
      ...row(
        LucideIcons.ambulance,
        'Transport & Escort',
        [
          ?order.transportMode,
          if (order.escortPersonnel != null) 'Escort: ${order.escortPersonnel}',
        ].join(' • '),
      ),
    if (isReferral &&
        (order.receivingPhysician?.isNotEmpty == true || order.receivingContact?.isNotEmpty == true))
      ...row(
        LucideIcons.userCheck,
        'Receiving Contact',
        [order.receivingPhysician, order.receivingContact].where((s) => s != null && s.isNotEmpty).join(' • '),
      ),
    if (isReferral && order.enRouteSupport?.isNotEmpty == true)
      ...row(LucideIcons.activity, 'En-route Support', order.enRouteSupport!),
    if (order.targetWardName != null && order.targetWardName!.isNotEmpty)
      ...row(
        LucideIcons.hotel,
        wardLabel,
        '${order.targetWardName}${order.bedNumber != null ? " • Bed ${order.bedNumber}" : ""}',
      ),
    if (order.targetClinicName != null && order.targetClinicName!.isNotEmpty)
      ...row(LucideIcons.clipboardList, 'Outpatient Clinic', order.targetClinicName!),
    if (order.followUpDate != null)
      ...row(LucideIcons.calendarClock, dateLabel, DateFormat('MMMM dd, yyyy • HH:mm').format(order.followUpDate!)),

    // Take-Home Medications Box
    if (order.takeHomeMedications != null && order.takeHomeMedications!.isNotEmpty) ...[
      _takeHomeMedicationsBox(context, order.takeHomeMedications!),
      const SizedBox(height: AppSpacing.sm),
    ],

    ...beforeInstructions,

    if (order.instructions != null && order.instructions!.isNotEmpty)
      ...row(LucideIcons.fileText, instructionsLabel, order.instructions!),
    if (order.dischargeSummary != null && order.dischargeSummary!.isNotEmpty)
      ...row(LucideIcons.clipboardCheck, 'Discharge Summary', order.dischargeSummary!),
  ];
}

/// The medicines the order sends home with the patient.
Widget _takeHomeMedicationsBox(BuildContext context, List<String> medications) {
  final green = context.colors.success;
  return _tintedBox(
    hue: green,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tintedBoxHeading(
          context,
          icon: LucideIcons.pill,
          text: 'Prescribed Take-Home Medications',
          hue: green,
        ),
        const SizedBox(height: AppSpacing.xsPlus),
        ...medications.map((m) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: Text(
                '• $m',
                style: context.text.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: context.colors.textPrimary,
                ),
              ),
            )),
      ],
    ),
  );
}

/// Single unified card shown when an encounter has been discharged with an executed disposition order.
Widget buildEncounterFinalizedDischargeCard(
  BuildContext context,
  Patient activePatient,
  ClinicalService encounter,
  DispositionActionOrder order,
  bool canEdit,
  PatientController patientCtrl,
  AuthController authCtrl,
) {
  final colors = context.colors;
  final dashCtrl = Get.find<DashboardController>();
  final followUp = dashCtrl.allEncounters.firstWhereOrNull(
    (e) => e.parentEncounterId == encounter.id,
  );
  final look = encounterDispositionLook(
    context,
    disposition: encounter.disposition ?? order.disposition,
    encounter: encounter,
    followUp: followUp,
    order: order,
  );

  final dischargeTime = encounter.dischargeDateTime ?? order.executedAt ?? DateTime.now();
  final executorId = order.executedById ?? encounter.dischargedById;

  return _fullWidthCard(
    borderColor: AppColors.tintBorder(look.color),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Disposition Header Badge & Timestamps ──
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppBadge(
              label: look.label,
              color: look.color,
              icon: look.icon,
              outlined: true,
            ),
            AppBadge(
              label: 'Discharged & Finalized',
              color: colors.success,
              icon: LucideIcons.checkCheck,
              outlined: true,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.mdPlus),
        Divider(height: 1, color: colors.divider),
        const SizedBox(height: AppSpacing.mdPlus),

        // Date / Time / Executor
        buildEncounterDetailRow(
          context,
          LucideIcons.clock,
          'Discharge Finalized',
          '${DateFormat("MMMM dd, yyyy • HH:mm").format(dischargeTime)}${executorId != null ? " • Carried out by ${authCtrl.getUserName(executorId)}" : ""}',
        ),

        // Linked Follow-up Encounter if any
        if (followUp != null) ...[
          const SizedBox(height: AppSpacing.smPlus),
          buildEncounterLinkedFollowUpRow(context, followUp),
        ],

        const SizedBox(height: AppSpacing.mdPlus),
        Divider(height: 1, color: colors.divider),
        const SizedBox(height: AppSpacing.mdPlus),

        // Doctor's Order Details
        ..._dispositionOrderDetails(
          context,
          order,
          wardLabel: 'Target Ward',
          dateLabel: 'Scheduled Date',
          instructionsLabel: 'Doctor Instructions',
        ),

        // Bedside Execution Verification Record (What was confirmed at bedside)
        if (order.execution != null) ...[
          const SizedBox(height: AppSpacing.xsPlus),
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
  bool canEdit,
  PatientController patientCtrl,
  AuthController authCtrl,
) {
  final colors = context.colors;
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
      statusColor = colors.warningStrong;
  }

  final isReferral = order.disposition == EncounterDisposition.referToHospital;

  return _fullWidthCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _orderCardHeader(
          context,
          icon: isReferral ? LucideIcons.landmark : LucideIcons.share2,
          hue: isReferral ? _referralHue : colors.textSecondary,
          title: order.title,
          subtitle:
              'Ordered by ${order.requestedById != null ? authCtrl.getUserName(order.requestedById!) : order.requestedBy} • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.createdAt)}',
          status: order.status == 'ordered' ? 'AWAITING EXECUTION' : order.status.replaceAll('_', ' ').toUpperCase(),
          statusHue: statusColor,
        ),
        const SizedBox(height: AppSpacing.md),
        Divider(height: 1, color: colors.divider),
        const SizedBox(height: AppSpacing.md),
        ..._dispositionOrderDetails(
          context,
          order,
          wardLabel: 'Target Inpatient Ward',
          dateLabel: 'Target / Scheduled Date',
          instructionsLabel: 'Instructions & Handover Notes',
          beforeInstructions: [
            // Pre-Discharge Safety Checklist Badges
            if (order.checklistItems != null && order.checklistItems!.isNotEmpty) ...[
              Wrap(
                spacing: AppSpacing.xsPlus,
                runSpacing: AppSpacing.xs,
                children: order.checklistItems!
                    .map((chk) => AppBadge(
                          label: chk,
                          color: colors.accent,
                          icon: LucideIcons.check,
                          outlined: true,
                        ))
                    .toList(),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        ),

        // Bedside Execution Action Row (NO duplicate print button here)
        if (canEdit && order.isOpen) ...[
          const SizedBox(height: AppSpacing.xsPlus),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: AppSpacing.smPlus),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xsPlus,
            children: [
              if (isReferral && order.status == 'ordered')
                FilledButton.icon(
                  icon: const Icon(LucideIcons.ambulance, size: AppDimensions.iconXs),
                  label: const Text('Mark Dispatched'),
                  style: AppButtonStyles.dense(),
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
                FilledButton.icon(
                  icon: const Icon(LucideIcons.checkCheck, size: AppDimensions.iconXs),
                  label: const Text('Confirm Handover Complete'),
                  style: AppButtonStyles.filledIn(colors.success).merge(AppButtonStyles.dense()),
                  onPressed: () => DischargeEncounterDialog.show(
                    context,
                    encounter: encounter,
                    patientId: activePatient.id,
                    pendingDispositionOrder: order,
                  ),
                ),
              if (!isReferral && order.status != 'completed' && order.status != 'executed') ...[
                FilledButton.icon(
                  icon: const Icon(LucideIcons.clipboardCheck, size: AppDimensions.iconXs),
                  // A transfer moves the patient and leaves the encounter
                  // open; it is not a discharge.
                  label: Text(
                    order.disposition == EncounterDisposition.internalTransfer
                        ? 'Carry Out Transfer'
                        : 'Execute & Finalize Discharge',
                  ),
                  style: AppButtonStyles.dense(),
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
                  icon: const Icon(LucideIcons.x, size: AppDimensions.iconXs),
                  label: const Text('Cancel Order'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.danger,
                    side: BorderSide(color: colors.danger),
                  ).merge(AppButtonStyles.dense()),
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
  return AppEmptyState.card(
    icon: LucideIcons.clipboardList,
    title: 'No Active Disposition Order',
    message: 'A clinician can create a discharge, transfer, or referral plan for this encounter.',
    action: canEdit && authCtrl.can(AppPermissions.createClinicalPlan)
        ? FilledButton.icon(
            icon: const Icon(LucideIcons.plus, size: AppDimensions.iconXs),
            label: const Text('Create Disposition Plan'),
            style: AppButtonStyles.filledIn(_dispositionHue),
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
          )
        : null,
  );
}

/// Subtle expandable tile showing past cancelled disposition orders for audit history.
Widget buildEncounterCancelledDispositionOrdersTile(
  BuildContext context,
  List<DispositionActionOrder> cancelledOrders,
  AuthController authCtrl,
) {
  final colors = context.colors;
  return AppCard(
    padding: EdgeInsets.zero,
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: Icon(LucideIcons.history, size: AppDimensions.iconMd, color: colors.textFaint),
        title: Text(
          'Cancelled Disposition Orders (${cancelledOrders.length})',
          style: context.text.tableCell.copyWith(
            fontWeight: FontWeight.w600,
            color: colors.textMuted,
          ),
        ),
        children: cancelledOrders.map((order) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
            child: Row(
              children: [
                Icon(LucideIcons.xCircle, size: AppDimensions.iconXs, color: colors.danger),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    '${order.title} • Ordered by ${order.requestedById != null ? authCtrl.getUserName(order.requestedById!) : order.requestedBy} • ${DateFormat("MMM dd, yyyy").format(order.createdAt)}',
                    style: context.text.bodySmall.copyWith(
                      decoration: TextDecoration.lineThrough,
                      color: colors.textFaint,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                AppBadge(label: 'CANCELLED', color: colors.danger),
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
  final green = context.colors.success;
  final heading = StringBuffer('Carried out');
  if (order.executedById != null) {
    heading.write(' by ${authCtrl.getUserName(order.executedById!)}');
  }
  if (order.executedAt != null) {
    heading.write(' • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.executedAt!)}');
  }
  final verified = done.verifiedChecklist ?? const <String>[];

  return _tintedBox(
    hue: green,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tintedBoxHeading(
          context,
          icon: LucideIcons.clipboardCheck,
          text: heading.toString(),
          hue: green,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (done.conditionAtDischarge != null) ...[
          buildEncounterDetailRow(context, LucideIcons.activity, 'Condition at Discharge', done.conditionAtDischarge!),
          const SizedBox(height: AppSpacing.xsPlus),
        ],
        if (done.receivingFacility != null) ...[
          buildEncounterDetailRow(context, LucideIcons.landmark, 'Handed Over To', done.receivingFacility!),
          const SizedBox(height: AppSpacing.xsPlus),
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
          const SizedBox(height: AppSpacing.xsPlus),
        ],
        if (done.receivingPhysician != null || done.receivingContact != null) ...[
          buildEncounterDetailRow(
            context,
            LucideIcons.userCheck,
            'Received By',
            [?done.receivingPhysician, ?done.receivingContact].join(' • '),
          ),
          const SizedBox(height: AppSpacing.xsPlus),
        ],
        if (done.takeHomeMedications?.isNotEmpty == true) ...[
          buildEncounterDetailRow(context, LucideIcons.pill, 'Take-Home Medications Given', done.takeHomeMedications!.join(', ')),
          const SizedBox(height: AppSpacing.xsPlus),
        ],
        if (done.instructions != null) ...[
          buildEncounterDetailRow(context, LucideIcons.fileText, 'Instructions Given', done.instructions!),
          const SizedBox(height: AppSpacing.xsPlus),
        ],
        buildEncounterDetailRow(
          context,
          LucideIcons.listChecks,
          'Bedside Checklist',
          verified.isEmpty ? 'Not verified' : verified.join(', '),
        ),
        if (done.checklistExceptions != null) ...[
          const SizedBox(height: AppSpacing.xsPlus),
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
  bool canEdit,
  PatientController patientCtrl,
) {
  final authCtrl = Get.find<AuthController>();
  final colors = context.colors;
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: _fullWidthCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _orderCardHeader(
            context,
            icon: LucideIcons.landmark,
            hue: _referralHue,
            title: 'Referral to ${order.targetFacility} (${order.targetDepartment})',
            subtitle:
                'Ordered by ${authCtrl.getUserName(order.requestedById)} • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.createdAt)}',
            status: order.status.toUpperCase(),
            statusHue: _referralHue,
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: AppSpacing.md),
          if (order.reason.isNotEmpty) ...[
            buildEncounterDetailRow(context, LucideIcons.helpCircle, 'Referral Reason', order.reason),
            const SizedBox(height: AppSpacing.sm),
          ],
          if ((order.receivingPhysician != null && order.receivingPhysician!.isNotEmpty) ||
              (order.receivingContact != null && order.receivingContact!.isNotEmpty)) ...[
            buildEncounterDetailRow(
              context,
              LucideIcons.userCheck,
              'Receiving Contact',
              '${order.receivingPhysician ?? ""}${order.receivingContact?.isNotEmpty == true ? " (${order.receivingContact})" : ""}',
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if ((order.transportMode != null && order.transportMode!.isNotEmpty) ||
              (order.escortPersonnel != null && order.escortPersonnel!.isNotEmpty)) ...[
            buildEncounterDetailRow(
              context,
              LucideIcons.ambulance,
              'Transport & Escort',
              '${order.transportMode ?? ""}${order.escortPersonnel?.isNotEmpty == true ? " • Escort: ${order.escortPersonnel}" : ""}',
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (order.clinicalSummary.isNotEmpty) ...[
            buildEncounterDetailRow(context, LucideIcons.fileText, 'Clinical Summary & Handover', order.clinicalSummary),
            const SizedBox(height: AppSpacing.sm),
          ],
          const SizedBox(height: AppSpacing.xsPlus),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: AppSpacing.smPlus),
          OutlinedButton.icon(
            icon: const Icon(LucideIcons.printer, size: AppDimensions.iconXs),
            label: const Text('Print Referral Handover Letter'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _referralHue,
              side: BorderSide(color: AppColors.tintBorder(_referralHue)),
            ).merge(AppButtonStyles.dense()),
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
    ),
  );
}

Widget buildEncounterDischargeSummaryClinicalNotes(
  BuildContext context,
  ClinicalService encounter,
  PatientController patientCtrl,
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

  final colors = context.colors;
  final green = colors.success;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      buildEncounterSectionHeader(
        context,
        title: 'Documented Discharge Notes (${entries.length})',
        icon: LucideIcons.fileText,
        color: green,
      ),
      const SizedBox(height: AppSpacing.md),
      ...entries.map((entry) {
        final noteContent = entry.genericNote?.content ??
            entry.clinicalProgress?.plan ??
            entry.clinicalProgress?.subjective ??
            entry.initialAssessment?.chiefComplaint ??
            '';

        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: _fullWidthCard(
            borderColor: AppColors.tintBorder(green),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.xxs,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      entry.entryTitle,
                      style: context.text.cardTitle.copyWith(color: green),
                    ),
                    Text(
                      DateFormat('MMM dd, yyyy • HH:mm').format(entry.createdAt),
                      style: context.text.bodySmall.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
                if (noteContent.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    noteContent,
                    style: context.text.body.copyWith(height: 1.4),
                  ),
                ],
                if (entry.authorName.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Author: ${entry.authorName} (${entry.authorRole})',
                    style: context.text.caption.copyWith(fontStyle: FontStyle.italic),
                  ),
                ],
              ],
            ),
          ),
        );
      }),
    ],
  );
}
