import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/pharmacy_discharges.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import '../widgets/pharmacy_check_actions.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

const _green = Color(0xFF16A34A);
const _amber = Color(0xFFD97706);
const _grey = Color(0xFF64748B);

/// The pharmacy portal's Discharges view (docs/pharmacy-portal-design.md
/// §5, phase 5): patients ordered out of hospital, and those who left in
/// the last three days, with the prescriber's take-home list beside their
/// prescriptions, a take-home supply for each, and the list for the patient.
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
      final failed = ctrl.dischargesError;
      if (failed != null) {
        return AppErrorState(title: 'The patients going home could not be loaded', message: failed);
      }
      final at = now ?? DateTime.now();
      final discharges = PharmacyDischarge.build(
        dispositions: ctrl.dispositions,
        orders: ctrl.activeOrders,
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
            'Supply what they take with them, and give them the list.',
            style: TextStyle(
              fontSize: 13,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 16),
          if (discharges.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Column(
                  children: [
                    Icon(LucideIcons.userCheck, size: 38, color: Colors.grey.withAlpha(120)),
                    const SizedBox(height: 12),
                    const Text('Nobody is due to go home.', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            )
          else
            for (final d in discharges) _card(context, d, at, isDark, border),
        ],
      );
    });
  }

  Widget _card(BuildContext context, PharmacyDischarge d, DateTime at, bool isDark, Color border) {
    final o = d.disposition;
    final muted = TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.grey.shade600);
    final when = d.isOpen
        ? (o.scheduledDate != null
            ? 'due ${DateFormat('d MMM HH:mm').format(o.scheduledDate!)}'
            : 'ordered ${DateFormat('d MMM HH:mm').format(o.createdAt)}')
        : 'left ${DateFormat('d MMM HH:mm').format(d.leftAt!)}';
    final allSupplied = d.lines.isNotEmpty && d.suppliedCount == d.lines.length;
    return Container(
      key: ValueKey('discharge-${o.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: d.isOpen ? const Color(0xFFF59E0B) : border,
          width: d.isOpen ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 60 : 10),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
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
              Text(d.patientName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
              _badge(d.isOpen ? 'GOING HOME' : 'LEFT', d.isOpen ? _amber : _grey),
              _badge(o.disposition.displayName.toUpperCase(), _grey),
              _badge('${d.suppliedCount} OF ${d.lines.length} SUPPLIED', allSupplied ? _green : _amber),
            ],
          ),
          const SizedBox(height: 4),
          Text([if (d.location.isNotEmpty) d.location, when].join('  ·  '), style: muted),
          if (d.prescribed.isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A).withAlpha(160) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('On the discharge order', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  for (final m in d.prescribed) Text('- $m', style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (d.lines.isEmpty)
            Text('No active prescriptions for this visit.', style: muted)
          else
            for (final line in d.lines)
              Container(
                key: ValueKey('takehome-line-${line.order.id}'),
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
                          Text(line.order.medicationName,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          if (line.order.formulation != null) Text(line.order.formulation!, style: muted),
                          const SizedBox(height: 2),
                          Text(
                            '${line.regimen}  ·  ${line.suppliedLabel}',
                            style: muted.copyWith(color: line.isSupplied ? _green : null),
                          ),
                        ],
                      ),
                    ),
                    PharmacyCheckActions(
                      order: line.order,
                      canVerify: canVerify && onVerify != null,
                      canDispense: canDispense,
                      supplied: line.isSupplied,
                      supplyKey: ValueKey('takehome-${line.order.id}'),
                      onVerify: () => onVerify?.call(line.order),
                      onQuery: () => onQuery?.call(line.order),
                      onSupply: () => onTakeHome(line.order, line.product),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: ValueKey('discharge-copy-${o.id}'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(LucideIcons.copy, size: 15),
              label: const Text('Copy take-home list'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: d.takeHomeText(printedAt: at)));
                AppToast.success('Copied', 'Take-home list copied to clipboard');
              },
            ),
          ),
        ],
      ),
    );
  }
}
