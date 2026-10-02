import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/prescription.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/medication_controller.dart';
import '../controllers/patient_controller.dart';
import 'unified_medication_form_dialog.dart';
import '../../../../data/models/prescription_sheet.dart';
import 'prescription_print.dart';
import '../../common/widgets/app_tab_bar.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/theme/app_theme.dart';

/// The visit's prescriptions: medicines taken at home, from an OPD visit or
/// to take away at discharge ([MedicationOrderKind.prescription]). They sit
/// beside the MAR rather than on it: nobody charts their doses, and each is
/// supplied once by the pharmacy, or filled by the patient elsewhere.
class PrescriptionListWidget extends StatelessWidget {
  final String patientId;
  final String encounterId;
  final bool canPrescribe;
  final bool isErEncounter;

  const PrescriptionListWidget({
    super.key,
    required this.patientId,
    required this.encounterId,
    this.canPrescribe = false,
    this.isErEncounter = false,
  });

  static final _date = DateFormat('d MMM');

  @override
  Widget build(BuildContext context) {
    final medCtrl = PatientScope.medicationsOf(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Obx(() {
        // Current ones first, then the newest.
        final prescriptions = medCtrl.orders
            .where((o) => o.encounterId == encounterId && o.isPrescription)
            .toList()
          ..sort((a, b) {
            if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
            return b.createdAt.compareTo(a.createdAt);
          });
        final products = Get.isRegistered<PatientController>()
            ? Get.find<PatientController>().drugProducts.toList()
            : const <DrugProduct>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The title and its note on the left, the buttons on the right;
            // on a phone or at a large text size the buttons go under it.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(LucideIcons.fileText, size: 18, color: AppTheme.action),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'Prescriptions',
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              TextSpan(
                                text: '  taken at home, not charted',
                                style: context.text.caption,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      if (prescriptions.any((o) => o.isLive))
                        TextButton.icon(
                          key: const Key('print-prescriptions'),
                          icon: const Icon(LucideIcons.printer, size: 16),
                          label: const Text('Print'),
                          onPressed: () => _print(prescriptions.where((o) => o.isLive)),
                        ),
                      if (canPrescribe)
                        FilledButton.icon(
                          key: const Key('new-prescription'),
                          icon: const Icon(LucideIcons.plus, size: 16),
                          label: const Text('New prescription'),
                          onPressed: () => _prescribe(context, medCtrl),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (prescriptions.isEmpty)
              Text(
                'No prescriptions for this visit.',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
              )
            else
              for (final o in prescriptions) _row(context, medCtrl, o, DrugFormulary.byId(o.drugProductId, products)),
          ],
        );
      }),
    );
  }

  Widget _row(BuildContext context, MedicationController medCtrl, MedicationOrder o, DrugProduct? product) {
    final ends = o.prescriptionEndsAt;
    final estimate = o.supplySource == PrescriptionSupply.pharmacy ? PrescriptionQuantity.estimate(o, product) : null;
    final details = [
      ['${o.dose} ${o.unit}'.trim(), o.route, o.frequency].where((s) => s.trim().isNotEmpty).join(' · '),
      if (o.duration != null) ends == null ? o.duration! : '${o.duration} (until ${_date.format(ends)})',
      (o.supplySource ?? PrescriptionSupply.pharmacy).label,
      if (estimate != null) estimate.label,
    ].join('  ·  ');
    final (statusText, statusColor) = switch (o.status) {
      MedicationOrderStatus.completed => ('Course finished', const Color(0xFF64748B)),
      MedicationOrderStatus.discontinued || MedicationOrderStatus.cancelled => ('Stopped', const Color(0xFFDC2626)),
      _ => ('Current', const Color(0xFF059669)),
    };
    return Padding(
      key: ValueKey('prescription-${o.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      o.medicationName,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: o.isLive ? null : Colors.grey,
                        decoration: o.isLive ? null : TextDecoration.lineThrough,
                      ),
                    ),
                    if (o.formulation != null)
                      Text(o.formulation!, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
                    Text(statusText, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusColor)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(details, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                if (o.instructions != null && o.instructions!.trim().isNotEmpty)
                  Text(o.instructions!, style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
              ],
            ),
          ),
          if (canPrescribe && o.isLive)
            TextButton(onPressed: () => _stop(context, medCtrl, o), child: const Text('Stop')),
        ],
      ),
    );
  }

  /// The patient's sheet of [prescriptions], to print and give them.
  Future<void> _print(Iterable<MedicationOrder> prescriptions) {
    final patientCtrl = Get.isRegistered<PatientController>() ? Get.find<PatientController>() : null;
    final patient = patientCtrl?.patients.firstWhereOrNull((p) => p.id == patientId);
    final encounter = patientCtrl?.allEncounters.firstWhereOrNull((e) => e.id == encounterId);
    final user = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    return printPrescriptionSheet(PrescriptionSheet.build(
      patientName: patient?.name ?? 'Patient',
      patientDetails: patient == null ? '' : 'Age ${patient.ageString}',
      visit: encounter?.type.displayName ?? '',
      printedBy: user?.name,
      prescriptions: prescriptions,
      printedAt: DateTime.now(),
    ));
  }

  void _prescribe(BuildContext context, MedicationController medCtrl) {
    showDialog(
      context: context,
      builder: (_) => UnifiedMedicationFormDialog(
        patientId: patientId,
        encounterId: encounterId,
        planId: medCtrl.sessionPlanId ?? '',
        isErEncounter: isErEncounter,
        initialOrderKind: MedicationOrderKind.prescription,
        // Saved at once: a prescription has no doses to stage on the MAR.
        onSubmit: (order, {changes, adjustmentReason}) => medCtrl.prescribeMedication(order),
      ),
    );
  }

  Future<void> _stop(BuildContext context, MedicationController medCtrl, MedicationOrder o) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Stop ${o.medicationName}?'),
        content: TextField(
          controller: reasonCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Reason *', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final r = reasonCtrl.text.trim();
              if (r.isNotEmpty) Navigator.of(ctx).pop(r);
            },
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    reasonCtrl.dispose();
    if (reason == null) return;
    final user = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    await medCtrl.discontinueMedicationOrder(
      orderId: o.id,
      clinicianName: user?.name ?? 'Clinician',
      clinicianId: user?.uid,
      reason: reason,
    );
  }
}

/// Medicines to take home at discharge: the visit's prescriptions, and the
/// medicines given here that can carry on at home as one.
class TakeHomePrescriptionsPanel extends StatelessWidget {
  final String patientId;
  final String encounterId;
  final bool isErEncounter;

  const TakeHomePrescriptionsPanel({
    super.key,
    required this.patientId,
    required this.encounterId,
    this.isErEncounter = false,
  });

  @override
  Widget build(BuildContext context) {
    final medCtrl = PatientScope.medicationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PrescriptionListWidget(
          patientId: patientId,
          encounterId: encounterId,
          canPrescribe: true,
          isErEncounter: isErEncounter,
        ),
        Obx(() {
          final visit = medCtrl.orders.where((o) => o.encounterId == encounterId).toList();
          // Already going home: a live prescription of the same product, or
          // by name for a drug prescribed by name.
          bool continued(MedicationOrder given) => visit.any((o) =>
              o.isPrescription &&
              o.isLive &&
              (given.drugProductId != null
                  ? o.drugProductId == given.drugProductId
                  : o.medicationName.trim().toLowerCase() == given.medicationName.trim().toLowerCase()));
          final continuable = visit.where((o) => Prescriptions.canContinueAtHome(o) && !continued(o)).toList();
          if (continuable.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Continue at home:', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                for (final o in continuable)
                  ActionChip(
                    key: ValueKey('continue-${o.id}'),
                    avatar: const Icon(LucideIcons.plus, size: 12),
                    label: Text(
                      '${o.medicationName} ${o.dose} ${o.unit} ${o.route} ${o.frequency}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onPressed: () => _continue(context, medCtrl, o),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }

  /// Asks how many days, and who supplies it, then prescribes [given] to
  /// carry on at home.
  Future<void> _continue(BuildContext context, MedicationController medCtrl, MedicationOrder given) async {
    final daysCtrl = TextEditingController(text: '5');
    var supply = PrescriptionSupply.pharmacy;
    final days = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('Continue ${given.medicationName} at home'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${given.dose} ${given.unit} ${given.route} ${given.frequency}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('continue-days'),
                controller: daysCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Days *', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 12),
              AppTabBar<PrescriptionSupply>(
                selectedValue: supply,
                items: [for (final s in PrescriptionSupply.values) AppTabItem(value: s, label: s.label)],
                onSelected: (selection) => setState(() => supply = selection),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final d = int.tryParse(daysCtrl.text.trim());
                if (d != null && d > 0) Navigator.of(ctx).pop(d);
              },
              child: const Text('Prescribe'),
            ),
          ],
        ),
      ),
    );
    daysCtrl.dispose();
    if (days == null) return;
    await medCtrl.prescribeMedication(Prescriptions.continueAtHome(given, days: days, supply: supply));
  }
}
