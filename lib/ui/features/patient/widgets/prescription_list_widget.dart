import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/prescription.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/medication_controller.dart';
import '../controllers/patient_controller.dart';
import 'prescription_form_dialog.dart';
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

  /// Put where the title would be: the Medication tab's switch between the
  /// medicines given here and the ones taken home.
  final Widget? leading;

  const PrescriptionListWidget({
    super.key,
    required this.patientId,
    required this.encounterId,
    this.canPrescribe = false,
    this.leading,
  });

  static final _date = DateFormat('d MMM');

  @override
  Widget build(BuildContext context) {
    final medCtrl = PatientScope.medicationsOf(context);
    final colors = context.colors;
    // With the tab's switch on it, the header is a bar like the drug
    // chart's, so the switch stays put when the panes change.
    final paneStyle = leading != null;
    return Container(
      key: const Key('prescriptions-panel'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: colors.border),
      ),
      child: Obx(() {
        // Current ones first, then the newest.
        final prescriptions =
            medCtrl.orders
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The title and its note on the left, the buttons on the right;
            // on a phone or at a large text size the buttons go under it.
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: paneStyle ? AppSpacing.md : AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              decoration: paneStyle
                  ? BoxDecoration(
                      color: colors.inset,
                      border: Border(bottom: BorderSide(color: colors.border)),
                    )
                  : null,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  leading ??
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.fileText,
                            size: AppDimensions.iconMd,
                            color: AppTheme.action,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'Prescriptions',
                                    style: context.text.cardTitle,
                                  ),
                                  TextSpan(
                                    text: '  ${_summary(prescriptions)}',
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
                        OutlinedButton.icon(
                          key: const Key('print-prescriptions'),
                          icon: const Icon(
                            LucideIcons.printer,
                            size: AppDimensions.iconSm,
                          ),
                          label: const Text('Print'),
                          onPressed: () =>
                              _print(prescriptions.where((o) => o.isLive)),
                        ),
                      if (canPrescribe)
                        FilledButton.icon(
                          key: const Key('new-prescription'),
                          icon: const Icon(
                            LucideIcons.plus,
                            size: AppDimensions.iconSm,
                          ),
                          label: const Text('New prescription'),
                          onPressed: () => _prescribe(context, medCtrl),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xs,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (prescriptions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: Text(
                        'No prescriptions for this visit. Medicines taken at home are written here, not charted.',
                        style: context.text.bodySmall.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    )
                  else
                    for (final o in prescriptions)
                      _row(
                        context,
                        medCtrl,
                        o,
                        DrugFormulary.byId(o.drugProductId, products),
                      ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  /// "3 current, 1 stopped", or what they are when there are none.
  static String _summary(List<MedicationOrder> prescriptions) {
    if (prescriptions.isEmpty) return 'taken at home, not charted';
    final current = prescriptions.where((o) => o.isLive).length;
    final ended = prescriptions.length - current;
    return [
      if (current > 0) '$current current',
      if (ended > 0) '$ended ended',
    ].join(', ');
  }

  Widget _row(
    BuildContext context,
    MedicationController medCtrl,
    MedicationOrder o,
    DrugProduct? product,
  ) {
    final ends = o.prescriptionEndsAt;
    final estimate = o.supplySource == PrescriptionSupply.pharmacy
        ? PrescriptionQuantity.estimate(o, product)
        : null;
    final details = [
      [
        '${o.dose} ${o.unit}'.trim(),
        o.route,
        o.frequency,
      ].where((s) => s.trim().isNotEmpty).join(' · '),
      if (o.duration != null)
        ends == null
            ? o.duration!
            : '${o.duration} (until ${_date.format(ends)})',
      (o.supplySource ?? PrescriptionSupply.pharmacy).label,
      if (estimate != null) estimate.label,
    ].join('  ·  ');
    final (statusText, statusColor) = switch (o.status) {
      MedicationOrderStatus.completed => (
        'Course finished',
        context.colors.textMuted,
      ),
      MedicationOrderStatus.discontinued ||
      MedicationOrderStatus.cancelled => ('Stopped', context.colors.danger),
      _ => ('Current', context.colors.success),
    };
    return Padding(
      key: ValueKey('prescription-${o.id}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xsPlus),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      o.medicationName,
                      style: context.text.clinicalValue.copyWith(
                        color: o.isLive ? null : context.colors.textMuted,
                        decoration: o.isLive
                            ? null
                            : TextDecoration.lineThrough,
                      ),
                    ),
                    if (o.formulation != null)
                      Text(
                        o.formulation!,
                        style: context.text.bodySmall.copyWith(
                          color: context.colors.textMuted,
                        ),
                      ),
                    Text(
                      statusText,
                      style: context.text.label.copyWith(
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  details,
                  style: context.text.bodySmall.copyWith(
                    color: context.colors.textMuted,
                  ),
                ),
                if (o.instructions != null && o.instructions!.trim().isNotEmpty)
                  Text(
                    o.instructions!,
                    style: context.text.bodySmall.copyWith(
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          ),
          if (canPrescribe && o.isLive)
            TextButton(
              onPressed: () => _stop(context, medCtrl, o),
              child: const Text('Stop'),
            ),
        ],
      ),
    );
  }

  /// The patient's sheet of [prescriptions], to print and give them.
  Future<void> _print(Iterable<MedicationOrder> prescriptions) {
    final patientCtrl = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
        : null;
    final patient = patientCtrl?.patients.firstWhereOrNull(
      (p) => p.id == patientId,
    );
    final encounter = patientCtrl?.allEncounters.firstWhereOrNull(
      (e) => e.id == encounterId,
    );
    final user = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().user.value
        : null;
    return printPrescriptionSheet(
      PrescriptionSheet.build(
        patientName: patient?.name ?? 'Patient',
        patientDetails: patient == null ? '' : 'Age ${patient.ageString}',
        visit: encounter?.type.displayName ?? '',
        printedBy: user?.name,
        prescriptions: prescriptions,
        printedAt: DateTime.now(),
      ),
    );
  }

  void _prescribe(BuildContext context, MedicationController medCtrl) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PrescriptionFormDialog(
        patientId: patientId,
        encounterId: encounterId,
        planId: medCtrl.sessionPlanId ?? '',
        // Saved at once: a prescription has no doses to stage on the MAR.
        onSubmit: medCtrl.prescribeMedication,
      ),
    );
  }

  Future<void> _stop(
    BuildContext context,
    MedicationController medCtrl,
    MedicationOrder o,
  ) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Stop ${o.medicationName}?'),
        content: TextField(
          controller: reasonCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Reason *',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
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
    final user = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().user.value
        : null;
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

  const TakeHomePrescriptionsPanel({
    super.key,
    required this.patientId,
    required this.encounterId,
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
          // Whoever may prescribe; it was everyone who opened a discharge.
          canPrescribe: Get.isRegistered<AuthController>() &&
              Get.find<AuthController>().can(AppPermissions.prescribeMedication),
        ),
        Obx(() {
          final visit = medCtrl.orders
              .where((o) => o.encounterId == encounterId)
              .toList();
          // Already going home: a live prescription of the same product, or
          // by name for a drug prescribed by name.
          bool continued(MedicationOrder given) => visit.any(
            (o) =>
                o.isPrescription &&
                o.isLive &&
                (given.drugProductId != null
                    ? o.drugProductId == given.drugProductId
                    : o.medicationName.trim().toLowerCase() ==
                          given.medicationName.trim().toLowerCase()),
          );
          final continuable = visit
              .where((o) => Prescriptions.canContinueAtHome(o) && !continued(o))
              .toList();
          if (continuable.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Wrap(
              spacing: AppSpacing.xsPlus,
              runSpacing: AppSpacing.xsPlus,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Continue at home:',
                  style: context.text.bodySmall,
                ),
                for (final o in continuable)
                  ActionChip(
                    key: ValueKey('continue-${o.id}'),
                    avatar: const Icon(LucideIcons.plus, size: 12),
                    label: Text(
                      '${o.medicationName} ${o.dose} ${o.unit} ${o.route} ${o.frequency}',
                      style: AppTypography.caption,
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
  Future<void> _continue(
    BuildContext context,
    MedicationController medCtrl,
    MedicationOrder given,
  ) async {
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
                decoration: const InputDecoration(
                  labelText: 'Days *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              AppTabBar<PrescriptionSupply>(
                selectedValue: supply,
                items: [
                  for (final s in PrescriptionSupply.values)
                    AppTabItem(value: s, label: s.label),
                ],
                onSelected: (selection) => setState(() => supply = selection),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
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
    await medCtrl.prescribeMedication(
      Prescriptions.continueAtHome(given, days: days, supply: supply),
    );
  }
}
