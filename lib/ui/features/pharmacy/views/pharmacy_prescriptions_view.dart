import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/pharmacy_discharges.dart';
import '../../../../data/models/pharmacy_prescriptions.dart';
import '../../../../data/models/prescription.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import '../../../../data/models/prescription_sheet.dart';
import '../../patient/widgets/prescription_print.dart';
import '../widgets/pharmacy_check_actions.dart';

String _qty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

const _green = Color(0xFF16A34A);
const _amber = Color(0xFFD97706);
const _grey = Color(0xFF64748B);

/// The pharmacy portal's Prescriptions view: medicines prescribed to take
/// home that the pharmacy supplies, from OPD visits and discharges alike,
/// the ones still waiting first, with how much each course needs. Those
/// the patient fills outside never come here.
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

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: color.withAlpha(28),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: color.withAlpha(70), width: 0.8),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: color),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PharmacyController>();
    final patients = Get.find<PatientController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Obx(() {
      final visits = PharmacyPrescriptionVisit.build(
        orders: ctrl.activeOrders,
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
            'Supply the whole course; those filled outside are not listed.',
            style: TextStyle(
              fontSize: 13,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 16),
          if (visits.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Column(
                  children: [
                    Icon(LucideIcons.fileText, size: 38, color: Colors.grey.withAlpha(120)),
                    const SizedBox(height: 12),
                    const Text('No prescriptions to supply.', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            )
          else
            for (final v in visits) _card(v, isDark, border),
        ],
      );
    });
  }

  Widget _card(PharmacyPrescriptionVisit v, bool isDark, Color border) {
    final muted = TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.grey.shade600);
    final allSupplied = v.suppliedCount == v.lines.length;
    return Container(
      key: ValueKey('rx-visit-${v.encounterId}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: v.isWaiting ? const Color(0xFFF59E0B) : border, width: v.isWaiting ? 1.5 : 1),
        boxShadow: [
          BoxShadow(color: Colors.black.withAlpha(isDark ? 60 : 10), blurRadius: 4, offset: const Offset(0, 1)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(v.patientName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
              if (v.encounter != null) _badge(v.encounter!.type.displayName.toUpperCase(), _grey),
              _badge('${v.suppliedCount} OF ${v.lines.length} SUPPLIED', allSupplied ? _green : _amber),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [if (v.location.isNotEmpty) v.location, 'prescribed ${DateFormat('d MMM HH:mm').format(v.prescribedAt)}']
                .join('  ·  '),
            style: muted,
          ),
          const SizedBox(height: 10),
          for (final line in v.lines) _line(line, isDark, border, muted),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: ValueKey('rx-print-${v.encounterId}'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(LucideIcons.printer, size: 15),
              label: const Text('Print for patient'),
              onPressed: () => printPrescriptionSheet(PrescriptionSheet.build(
                patientName: v.patientName,
                visit: [if (v.encounter != null) v.encounter!.type.displayName, if (v.location.isNotEmpty) v.location]
                    .join(' · '),
                prescriptions: [for (final l in v.lines) l.order],
                supplied: {for (final l in v.lines) if (l.isSupplied) l.order.id: '${_qty(l.quantity)} ${l.unit}'},
                printedAt: DateTime.now(),
              )),
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(TakeHomeLine line, bool isDark, Color border, TextStyle muted) {
    final o = line.order;
    final estimate = PrescriptionQuantity.estimate(o, line.product);
    final status = line.isSupplied
        ? line.suppliedLabel
        : PharmacyCheckActions.awaitsCheck(o)
            ? (o.verificationStatus == VerificationStatus.queried
                ? 'Queried${o.verificationNote == null ? '' : ': ${o.verificationNote}'}'
                : 'Needs verification')
            : (estimate != null ? 'Needs ${estimate.label}' : 'Not supplied');
    return Container(
      key: ValueKey('rx-line-${o.id}'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A).withAlpha(100) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.medicationName, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                if (o.formulation != null) Text(o.formulation!, style: muted),
                const SizedBox(height: 2),
                Text(
                  [line.regimen, if (o.duration != null) o.duration!, status].join('  ·  '),
                  style: muted.copyWith(color: line.isSupplied ? _green : null),
                ),
              ],
            ),
          ),
          PharmacyCheckActions(
            order: o,
            canVerify: canVerify && onVerify != null,
            canDispense: canDispense,
            supplied: line.isSupplied,
            onVerify: () => onVerify?.call(o),
            onQuery: () => onQuery?.call(o),
            onSupply: () => onSupply(o, line.product),
          ),
        ],
      ),
    );
  }
}
