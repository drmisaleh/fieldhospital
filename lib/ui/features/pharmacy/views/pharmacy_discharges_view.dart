import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/pharmacy_discharges.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';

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

  /// The time to judge "recent" by; now when null.
  final DateTime? now;

  const PharmacyDischargesView({super.key, required this.canDispense, required this.onTakeHome, this.now});

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(4)),
        child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
      );

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PharmacyController>();
    final patients = Get.find<PatientController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Obx(() {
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
          const Text(
            'Patients with an order to leave hospital, and those who left in the last three days. '
            'Supply what they take with them, and give them the list.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 16),
          if (discharges.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: Text('Nobody is due to go home.', style: TextStyle(color: Colors.grey))),
            )
          else
            for (final d in discharges) _card(context, d, at, isDark, border),
        ],
      );
    });
  }

  Widget _card(BuildContext context, PharmacyDischarge d, DateTime at, bool isDark, Color border) {
    final o = d.disposition;
    final muted = TextStyle(fontSize: 12, color: isDark ? Colors.white54 : Colors.grey.shade600);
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
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(d.patientName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              _badge(d.isOpen ? 'GOING HOME' : 'LEFT', d.isOpen ? _amber : _grey),
              _badge(o.disposition.displayName.toUpperCase(), _grey),
              _badge('${d.suppliedCount} OF ${d.lines.length} SUPPLIED', allSupplied ? _green : _amber),
            ],
          ),
          const SizedBox(height: 4),
          Text([if (d.location.isNotEmpty) d.location, when].join('  ·  '), style: muted),
          if (d.prescribed.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('On the discharge order', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            for (final m in d.prescribed) Text('- $m', style: const TextStyle(fontSize: 13)),
          ],
          const SizedBox(height: 10),
          if (d.lines.isEmpty)
            Text('No active prescriptions for this visit.', style: muted)
          else
            for (final line in d.lines)
              Padding(
                key: ValueKey('takehome-line-${line.order.id}'),
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(line.order.medicationName,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          Text(
                            '${line.regimen}  ·  ${line.suppliedLabel}',
                            style: muted.copyWith(color: line.isSupplied ? _green : null),
                          ),
                        ],
                      ),
                    ),
                    if (canDispense && line.order.isLive)
                      OutlinedButton.icon(
                        key: ValueKey('takehome-${line.order.id}'),
                        icon: const Icon(LucideIcons.package, size: 16),
                        label: Text(line.isSupplied ? 'Supply more' : 'Supply'),
                        onPressed: () => onTakeHome(line.order, line.product),
                      ),
                  ],
                ),
              ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: ValueKey('discharge-copy-${o.id}'),
              icon: const Icon(LucideIcons.copy, size: 16),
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
