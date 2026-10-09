import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/pharmacy_discharges.dart';
import '../../../../data/models/pharmacy_prescriptions.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/prescription.dart';
import '../../../../data/models/prescription_sheet.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/prescription_print.dart';
import '../controllers/pharmacy_controller.dart';
import '../widgets/dispensing_label.dart';
import '../widgets/pharmacy_check_actions.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// The pharmacy portal's Prescriptions view: medicines prescribed to take
/// home that the pharmacy supplies, from OPD visits and discharges alike,
/// the ones still waiting first, with how much each course needs. Those
/// the patient fills outside never come here. Each is checked before it is
/// supplied (20261220200003), and goes home labelled in words the patient
/// can follow.
class PharmacyPrescriptionsView extends StatelessWidget {
  /// Whether this user may supply medicines (dispense_medication).
  final bool canDispense;

  /// Supplies [order] to take home: the portal's dispense dialog.
  final Future<void> Function(MedicationOrder order, DrugProduct? product) onSupply;

  /// Whether this user may verify and query (verify_medication_order); a
  /// prescription is checked before it is supplied.
  final bool canVerify;

  /// The pharmacist's check of [order], and a query to its prescriber.
  final void Function(MedicationOrder order)? onVerify;
  final void Function(MedicationOrder order)? onQuery;

  /// The time to judge "recent" by; now when null.
  final DateTime? now;

  const PharmacyPrescriptionsView({
    super.key,
    required this.canDispense,
    required this.onSupply,
    this.canVerify = false,
    this.onVerify,
    this.onQuery,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PharmacyController>();
    final patients = Get.find<PatientController>();

    return Obx(() {
      // A feed that failed, or has not arrived, is said so rather than
      // read as "nothing to supply".
      final failed = ctrl.error.value ?? ctrl.dischargesError;
      if (failed != null) return AppErrorState(title: 'Prescriptions could not be loaded', message: failed);
      if (!ctrl.loaded.value) return const AppLoadingState();
      final visits = PharmacyPrescriptionVisit.build(
        orders: ctrl.takeHomeOrders,
        events: ctrl.recentEvents,
        patientNames: {for (final p in patients.patients) p.id: p.name},
        encounters: patients.allEncounters,
        products: patients.drugProducts,
        now: now ?? DateTime.now(),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Medicines prescribed to take home, from OPD visits and discharges. '
            'Check each, supply the whole course, and label it; those filled outside are not listed.',
            style: context.text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.lg),
          if (visits.isEmpty)
            const AppEmptyState(icon: LucideIcons.fileText, title: 'No prescriptions to supply')
          else
            for (final v in visits) _card(context, v),
        ],
      );
    });
  }

  /// The visit's patient, for the record number on what is printed.
  Patient? _patient(String? id) =>
      Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == id);

  Widget _card(BuildContext context, PharmacyPrescriptionVisit v) {
    final colors = context.colors;
    final allSupplied = v.suppliedCount == v.lines.length;
    final supplied = [for (final l in v.lines) if (l.hasSupply) l];
    return Padding(
      key: ValueKey('rx-visit-${v.encounterId}'),
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        borderColor: v.isWaiting ? colors.warning : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(v.patientName, style: context.text.cardTitle),
                if (v.encounter != null)
                  AppBadge(label: v.encounter!.type.displayName, color: colors.textMuted, uppercase: true),
                AppBadge(
                  label: '${v.suppliedCount} of ${v.lines.length} supplied',
                  color: allSupplied ? colors.successStrong : colors.warningStrong,
                  uppercase: true,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              [if (v.location.isNotEmpty) v.location, 'prescribed ${DateFormat('d MMM HH:mm').format(v.prescribedAt)}']
                  .join('  ·  '),
              style: context.text.caption,
            ),
            const SizedBox(height: AppSpacing.smPlus),
            for (final line in v.lines) _line(context, line, v.patientName),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (supplied.isNotEmpty)
                  TextButton.icon(
                    key: ValueKey('rx-labels-${v.encounterId}'),
                    style: AppButtonStyles.dense(),
                    icon: const Icon(LucideIcons.tag, size: AppDimensions.iconSm),
                    label: const Text('Print labels'),
                    onPressed: () => printDispensingLabels([
                      for (final l in supplied) DispensingLabel.of(l, patientName: v.patientName, mrn: _patient(v.encounter?.patientId)?.mrn),
                    ]),
                  ),
                TextButton.icon(
                  key: ValueKey('rx-print-${v.encounterId}'),
                  style: AppButtonStyles.dense(),
                  icon: const Icon(LucideIcons.printer, size: AppDimensions.iconSm),
                  label: const Text('Print for patient'),
                  onPressed: () => printPrescriptionSheet(PrescriptionSheet.build(
                    patientName: v.patientName,
                    patientDetails: PrescriptionSheet.patientDetailsOf(_patient(v.encounter?.patientId)),
                    visit: [if (v.encounter != null) v.encounter!.type.displayName, if (v.location.isNotEmpty) v.location]
                        .join(' · '),
                    prescriptions: [for (final l in v.lines) l.order],
                    supplied: {for (final l in v.lines) if (l.hasSupply) l.order.id: '${stockQty(l.quantity)} ${l.unit}'},
                    printedAt: DateTime.now(),
                  )),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, TakeHomeLine line, String patientName) {
    final colors = context.colors;
    final o = line.order;
    final estimate = PrescriptionQuantity.estimate(o, line.product);
    final status = line.hasSupply
        ? '${line.suppliedLabel}${line.counselled ? ', counselled' : ''}'
        : PharmacyCheckActions.awaitsCheck(o)
            ? (o.verificationStatus == VerificationStatus.queried
                ? 'Queried${o.verificationNote == null ? '' : ': ${o.verificationNote}'}'
                : 'Needs verification')
            : (estimate != null ? 'Needs ${estimate.label}' : 'Not supplied');
    final hue = line.isSupplied ? colors.successStrong : (line.isPartlySupplied ? colors.warningStrong : null);
    return Padding(
      key: ValueKey('rx-line-${o.id}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: AppInset(
        child: Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(o.medicationName, style: context.text.cardTitle),
                if (o.formulation != null) Text(o.formulation!, style: context.text.caption),
                const SizedBox(height: AppSpacing.xxs),
                Text(PrescriptionSheet.howToTake(o), style: context.text.clinicalValue),
                Text(
                  [if (o.duration != null) o.duration!, status].join('  ·  '),
                  key: ValueKey('rx-status-${o.id}'),
                  style: context.text.bodySmall.copyWith(color: hue),
                ),
              ],
            ),
            PharmacyCheckActions(
              order: o,
              canVerify: canVerify && onVerify != null,
              canDispense: canDispense,
              supplied: line.hasSupply,
              onVerify: () => onVerify?.call(o),
              onQuery: () => onQuery?.call(o),
              onSupply: () => onSupply(o, line.product),
            ),
          ],
        ),
      ),
    );
  }
}
