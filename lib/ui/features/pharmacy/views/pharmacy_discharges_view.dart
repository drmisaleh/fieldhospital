import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/pharmacy_discharges.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/prescription_sheet.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/prescription_print.dart';
import '../controllers/pharmacy_controller.dart';
import '../widgets/dispensing_label.dart';
import '../widgets/pharmacy_check_actions.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// The pharmacy portal's Discharges view (docs/pharmacy-portal-design.md
/// §5, phase 5): patients ordered out of hospital, and those who left in
/// the last three days, with the prescriber's take-home list beside their
/// prescriptions, a take-home supply for each, and the list, the labels and
/// the sheet for the patient.
class PharmacyDischargesView extends StatelessWidget {
  /// Whether this user may supply medicines (dispense_medication).
  final bool canDispense;

  /// Supplies [order] to take home: the portal's dispense dialog.
  final Future<void> Function(MedicationOrder order, DrugProduct? product) onTakeHome;

  /// Whether this user may verify and query; a supply waits for the check.
  final bool canVerify;
  final void Function(MedicationOrder order)? onVerify;
  final void Function(MedicationOrder order)? onQuery;

  /// The time to judge "recent" by; now when null.
  final DateTime? now;

  const PharmacyDischargesView({
    super.key,
    required this.canDispense,
    required this.onTakeHome,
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
      final failed = ctrl.dischargesError ?? ctrl.error.value;
      if (failed != null) {
        return AppErrorState(title: 'The patients going home could not be loaded', message: failed);
      }
      if (!ctrl.loaded.value || !ctrl.dispositionsLoaded.value) return const AppLoadingState();
      final at = now ?? DateTime.now();
      final discharges = PharmacyDischarge.build(
        dispositions: ctrl.dispositions,
        orders: ctrl.takeHomeOrders,
        events: ctrl.recentEvents,
        patientNames: {for (final p in patients.patients) p.id: p.name},
        encounters: patients.allEncounters,
        products: patients.drugProducts,
        now: at,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Patients with an order to leave hospital, and those who left in the last three days. '
            'Supply what they take with them, label it, and give them the list.',
            style: context.text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.lg),
          if (discharges.isEmpty)
            const AppEmptyState(icon: LucideIcons.userCheck, title: 'Nobody is due to go home')
          else
            for (final d in discharges) _card(context, d, at),
        ],
      );
    });
  }

  /// The patient going home, for the record number on what is printed.
  Patient? _patient(String id) =>
      Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == id);

  Widget _card(BuildContext context, PharmacyDischarge d, DateTime at) {
    final colors = context.colors;
    final o = d.disposition;
    final when = d.isOpen
        ? (o.scheduledDate != null
            ? 'due ${DateFormat('d MMM HH:mm').format(o.scheduledDate!)}'
            : 'ordered ${DateFormat('d MMM HH:mm').format(o.createdAt)}')
        : 'left ${DateFormat('d MMM HH:mm').format(d.leftAt!)}';
    final allSupplied = d.lines.isNotEmpty && d.suppliedCount == d.lines.length;
    final supplied = [for (final l in d.lines) if (l.hasSupply) l];
    return Padding(
      key: ValueKey('discharge-${o.id}'),
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        borderColor: d.isOpen ? colors.warning : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(d.patientName, style: context.text.cardTitle),
                AppBadge(
                  label: d.isOpen ? 'Going home' : 'Left',
                  color: d.isOpen ? colors.warningStrong : colors.textMuted,
                  uppercase: true,
                ),
                AppBadge(label: o.disposition.displayName, color: colors.textMuted, uppercase: true),
                AppBadge(
                  label: '${d.suppliedCount} of ${d.lines.length} supplied',
                  color: allSupplied ? colors.successStrong : colors.warningStrong,
                  uppercase: true,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text([if (d.location.isNotEmpty) d.location, when].join('  ·  '), style: context.text.caption),
            if (d.prescribed.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.smPlus),
              AppInset(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('On the discharge order', style: context.text.label),
                    const SizedBox(height: AppSpacing.xs),
                    for (final m in d.prescribed) Text('- $m', style: context.text.body),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.smPlus),
            if (d.lines.isEmpty)
              Text('No active prescriptions for this visit.', style: context.text.caption)
            else
              for (final line in d.lines) _line(context, line),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (supplied.isNotEmpty)
                  TextButton.icon(
                    key: ValueKey('discharge-labels-${o.id}'),
                    style: AppButtonStyles.dense(),
                    icon: const Icon(LucideIcons.tag, size: AppDimensions.iconSm),
                    label: const Text('Print labels'),
                    onPressed: () => printDispensingLabels([
                      for (final l in supplied) DispensingLabel.of(l, patientName: d.patientName, mrn: _patient(o.patientId)?.mrn),
                    ]),
                  ),
                TextButton.icon(
                  key: ValueKey('discharge-print-${o.id}'),
                  style: AppButtonStyles.dense(),
                  icon: const Icon(LucideIcons.printer, size: AppDimensions.iconSm),
                  label: const Text('Print for patient'),
                  onPressed: () => printPrescriptionSheet(PrescriptionSheet.build(
                    patientName: d.patientName,
                    patientDetails: PrescriptionSheet.patientDetailsOf(_patient(o.patientId)),
                    visit: [o.disposition.displayName, if (d.location.isNotEmpty) d.location].join(' · '),
                    prescriptions: [for (final l in d.lines) l.order],
                    supplied: {for (final l in d.lines) if (l.hasSupply) l.order.id: '${stockQty(l.quantity)} ${l.unit}'},
                    printedAt: DateTime.now(),
                  )),
                ),
                TextButton.icon(
                  key: ValueKey('discharge-copy-${o.id}'),
                  style: AppButtonStyles.dense(),
                  icon: const Icon(LucideIcons.copy, size: AppDimensions.iconSm),
                  label: const Text('Copy take-home list'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: d.takeHomeText(printedAt: at)));
                    AppToast.success('Copied', 'Take-home list copied to clipboard');
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, TakeHomeLine line) {
    final colors = context.colors;
    final o = line.order;
    final hue = line.isSupplied ? colors.successStrong : (line.isPartlySupplied ? colors.warningStrong : null);
    return Padding(
      key: ValueKey('takehome-line-${o.id}'),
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
                  '${line.suppliedLabel}${line.counselled ? ', counselled' : ''}',
                  key: ValueKey('takehome-status-${o.id}'),
                  style: context.text.bodySmall.copyWith(color: hue),
                ),
              ],
            ),
            PharmacyCheckActions(
              order: o,
              canVerify: canVerify && onVerify != null,
              canDispense: canDispense,
              supplied: line.hasSupply,
              supplyKey: ValueKey('takehome-${o.id}'),
              onVerify: () => onVerify?.call(o),
              onQuery: () => onQuery?.call(o),
              onSupply: () => onTakeHome(o, line.product),
            ),
          ],
        ),
      ),
    );
  }
}
