import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/app/utils/clinical_number.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/fluid_record.dart';
import '../../../../../data/models/fluid_integration.dart';
import '../../../../../data/models/medication_models.dart';
import '../../controllers/patient_controller.dart';
import '../../../../../ui/features/auth/controllers/auth_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import 'fluid_balance_report_dialog.dart';

// ---------------------------------------------------------------------------
// Period selector enum
// ---------------------------------------------------------------------------

enum _FluidPeriod {
  h6('6 hours', Duration(hours: 6)),
  h12('12 hours', Duration(hours: 12)),
  h24('24 hours', Duration(hours: 24)),
  d3('3 days', Duration(days: 3));

  const _FluidPeriod(this.label, this.duration);
  final String label;
  final Duration duration;
}

// ---------------------------------------------------------------------------
// Fluid Balance Widget
// ---------------------------------------------------------------------------

class FluidBalanceWidget extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;

  const FluidBalanceWidget({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
  });

  @override
  State<FluidBalanceWidget> createState() => _FluidBalanceWidgetState();
}

class _FluidBalanceWidgetState extends State<FluidBalanceWidget> {
  _FluidPeriod _period = _FluidPeriod.h24;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Obx(() {
      final allRecords = PatientScope.of(context).selectedEncounterFluidRecords
          .where((r) => r.status == FluidRecordStatus.active)
          .toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

      // Latest weight for mL/kg/hr calculation
      final latestWeight = _getLatestWeight();

      final now = DateTime.now();
      final cutoff = now.subtract(_period.duration);
      final periodRecords =
          allRecords.where((r) => r.timestamp.isAfter(cutoff)).toList();
      final running = _runningInfusions(now);

      final totalIn = periodRecords
          .where((r) => r.direction == FluidDirection.input)
          .fold(0.0, (sum, r) => sum + r.volume);
      final totalOut = periodRecords
          .where((r) => r.direction == FluidDirection.output)
          .fold(0.0, (sum, r) => sum + r.volume);
      final net = totalIn - totalOut;

      // Cumulative balance (all time for this encounter)
      final cumulativeIn = allRecords
          .where((r) => r.direction == FluidDirection.input)
          .fold(0.0, (sum, r) => sum + r.volume);
      final cumulativeOut = allRecords
          .where((r) => r.direction == FluidDirection.output)
          .fold(0.0, (sum, r) => sum + r.volume);
      final cumulativeNet = cumulativeIn - cumulativeOut;

      // Urine output mL/kg/hr
      final urineOut = periodRecords
          .where((r) =>
              r.direction == FluidDirection.output &&
              r.category == FluidCategory.urine)
          .fold(0.0, (sum, r) => sum + r.volume);
      final hours = _period.duration.inMinutes / 60.0;
      final urineRate = latestWeight != null && latestWeight > 0 && hours > 0
          ? urineOut / latestWeight / hours
          : null;
      final alerts = FluidBalanceAlerts.of(allRecords, weightKg: latestWeight, now: now);

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header + add button
                _buildHeader(context, isDark, allRecords),
                const SizedBox(height: 16),

                // Period selector
                _buildPeriodSelector(context, isDark),
                const SizedBox(height: 16),

                // Summary cards
                _buildSummaryCards(context, isDark, totalIn, totalOut, net,
                    cumulativeNet, urineRate),
                const SizedBox(height: 20),

                // Cumulative overload and low urine output
                if (alerts.isNotEmpty) ...[
                  _buildAlerts(alerts),
                  const SizedBox(height: 16),
                ],

                // Running infusions, not yet counted
                if (running.isNotEmpty) ...[
                  _buildRunningInfusions(context, isDark, running),
                  const SizedBox(height: 16),
                ],

                // Record list
                _buildRecordList(context, isDark, allRecords),
              ],
            ),
          ),
        ),
      );
    });
  }

  /// Running infusions on this encounter and what each has run in since it
  /// was last counted - shown, never stored or added to the totals. The
  /// MAR's infusion events and the hourly count post it.
  List<({MedicationOrder order, double volume, DateTime since})> _runningInfusions(
    DateTime now,
  ) {
    final running = <({MedicationOrder order, double volume, DateTime since})>[];
    for (final order in PatientScope.medicationsOf(context).orders) {
      final state = order.infusionState;
      final since = state?.countedFrom;
      if (order.encounterId != widget.encounter.id || state == null || since == null) {
        continue;
      }
      double? volume;
      try {
        volume = state.volumeSinceCounted(now);
      } on StateError {
        volume = null;
      }
      if (volume != null && volume >= 1) {
        running.add((order: order, volume: volume, since: since));
      }
    }
    return running;
  }

  /// Fluid and blood orders on this encounter that haven't ended - their
  /// volume reaches the balance from the MAR.
  List<MedicationOrder> _chartedFluidOrders() {
    return PatientScope.medicationsOf(context)
        .orders
        .where((o) =>
            o.encounterId == widget.encounter.id &&
            o.therapyCategory != TherapyCategory.medication &&
            (o.status == MedicationOrderStatus.active ||
                o.status == MedicationOrderStatus.onHold))
        .toList();
  }

  Future<bool?> _confirmPossibleDuplicate(
    BuildContext context,
    List<MedicationOrder> orders,
  ) {
    final names = orders.map((o) => o.medicationName).toSet().join(', ');
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Already on the MAR?'),
        content: Text(
          '$names ${orders.length == 1 ? 'is' : 'are'} ordered for this patient. '
          'What the MAR records as given is added to the balance automatically, '
          'so entering it here as well would count it twice.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Add anyway'),
          ),
        ],
      ),
    );
  }

  Widget _buildRunningInfusions(
    BuildContext context,
    bool isDark,
    List<({MedicationOrder order, double volume, DateTime since})> running,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
            child: Text(
              'Running Now (${running.length})',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.4,
                color: isDark ? Colors.white54 : const Color(0xFF64748B),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Estimated from the rate. Added to the totals at the next infusion '
              'event or hourly count.',
              style: TextStyle(fontSize: 11, color: isDark ? Colors.white38 : Colors.grey),
            ),
          ),
          const Divider(height: 1),
          for (final r in running)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  const Icon(LucideIcons.activity, size: 14, color: Color(0xFF0EA5E9)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.order.medicationName,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          '${r.order.infusionState?.rateMlPerHr?.toStringAsFixed(0)} mL/hr '
                          'since ${DateFormat('HH:mm').format(r.since)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.white38 : Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '~+${r.volume.toStringAsFixed(0)} mL',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      fontStyle: FontStyle.italic,
                      color: Color(0xFF0EA5E9),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAlerts(List<FluidAlert> alerts) {
    return Column(
      key: const ValueKey('fluid-balance-alerts'),
      children: [
        for (final a in alerts)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: a.level == FluidAlertLevel.severe ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: a.level == FluidAlertLevel.severe ? const Color(0xFFFCA5A5) : const Color(0xFFFCD34D),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  LucideIcons.triangleAlert,
                  size: 16,
                  color: a.level == FluidAlertLevel.severe ? const Color(0xFFDC2626) : const Color(0xFFD97706),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    a.message,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: a.level == FluidAlertLevel.severe ? const Color(0xFFB91C1C) : const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  double? _getLatestWeight() {
    final anthroPList = PatientScope.of(context).selectedPatientAnthropometrics
        .where((a) => a.patientId == widget.patient.id && a.weight != null)
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (anthroPList.isNotEmpty) return anthroPList.first.weight;

    final vitalsList = PatientScope.of(context).selectedEncounterVitals
        .where((v) => v.weight != null)
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (vitalsList.isNotEmpty) return vitalsList.first.weight;

    return null;
  }

  Widget _buildHeader(BuildContext context, bool isDark, List<FluidRecord> records) {
    final count = records.length;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF0891B2).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(LucideIcons.droplets, size: 18, color: Color(0xFF0891B2)),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Fluid Balance',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0891B2),
              ),
            ),
            Text(
              '$count record${count != 1 ? 's' : ''} total',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white38 : Colors.grey,
              ),
            ),
          ],
        ),
        const Spacer(),
        OutlinedButton.icon(
          key: const ValueKey('fluid-balance-report'),
          onPressed: () => FluidBalanceReportDialog.show(
            context,
            patient: widget.patient,
            records: records,
            weightKg: _getLatestWeight(),
          ),
          icon: const Icon(LucideIcons.fileText, size: 14),
          label: const Text('Report'),
        ),
        const SizedBox(width: 8),
        if (widget.canEdit)
          FilledButton.icon(
            onPressed: () => _showAddFluidDialog(context),
            icon: const Icon(LucideIcons.plus, size: 14),
            label: const Text('Add Record'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0891B2),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
      ],
    );
  }

  Widget _buildPeriodSelector(BuildContext context, bool isDark) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _FluidPeriod.values.map((p) {
          final isSelected = _period == p;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: () => setState(() => _period = p),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF0891B2).withValues(alpha: isDark ? 0.2 : 0.1)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected
                        ? const Color(0xFF0891B2)
                        : (isDark ? Colors.white12 : const Color(0xFFCBD5E1)),
                    width: isSelected ? 1.5 : 1.0,
                  ),
                ),
                child: Text(
                  p.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    color: isSelected
                        ? const Color(0xFF0891B2)
                        : (isDark ? Colors.white54 : const Color(0xFF64748B)),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSummaryCards(
    BuildContext context,
    bool isDark,
    double totalIn,
    double totalOut,
    double net,
    double cumulativeNet,
    double? urineRate,
  ) {
    final netColor = net >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    final sign = net >= 0 ? '+' : '';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;
        final cards = [
          _SummaryCard(
            label: 'Input',
            value: '${totalIn.toStringAsFixed(0)} mL',
            icon: LucideIcons.arrowDownToLine,
            color: const Color(0xFF0EA5E9),
            subtitle: _period.label,
            isDark: isDark,
          ),
          _SummaryCard(
            label: 'Output',
            value: '${totalOut.toStringAsFixed(0)} mL',
            icon: LucideIcons.arrowUpFromLine,
            color: const Color(0xFFF59E0B),
            subtitle: _period.label,
            isDark: isDark,
          ),
          _SummaryCard(
            label: 'Net Balance',
            value: '$sign${net.toStringAsFixed(0)} mL',
            icon: LucideIcons.scale,
            color: netColor,
            subtitle: _period.label,
            isDark: isDark,
          ),
          if (urineRate != null)
            _SummaryCard(
              label: 'Urine Output',
              value: '${urineRate.toStringAsFixed(2)} mL/kg/hr',
              icon: LucideIcons.droplet,
              color: const Color(0xFF8B5CF6),
              subtitle: _period.label,
              isDark: isDark,
            ),
          _SummaryCard(
            label: 'Cumulative',
            value: '${cumulativeNet >= 0 ? '+' : ''}${cumulativeNet.toStringAsFixed(0)} mL',
            icon: LucideIcons.sigma,
            color: const Color(0xFF64748B),
            subtitle: 'Entire encounter',
            isDark: isDark,
          ),
        ];

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: cards.map((c) => Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: c,
              ),
            )).toList(),
          );
        }
        return Column(
          children: cards.map((c) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: c,
          )).toList(),
        );
      },
    );
  }

  Widget _buildRecordList(
    BuildContext context,
    bool isDark,
    List<FluidRecord> records,
  ) {
    if (records.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.droplets, size: 36,
                  color: isDark ? Colors.white12 : Colors.grey.shade200),
              const SizedBox(height: 10),
              Text('No fluid records for this encounter.',
                  style: TextStyle(
                      color: isDark ? Colors.white38 : Colors.grey, fontSize: 13)),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text(
              'All Records (${records.length})',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.4,
                color: isDark ? Colors.white54 : const Color(0xFF64748B),
              ),
            ),
          ),
          const Divider(height: 1),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: records.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
            ),
            itemBuilder: (context, index) {
              final r = records[index];
              final isInput = r.direction == FluidDirection.input;
              final dirColor =
                  isInput ? const Color(0xFF0EA5E9) : const Color(0xFFF59E0B);

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: dirColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        isInput
                            ? LucideIcons.arrowDownToLine
                            : LucideIcons.arrowUpFromLine,
                        size: 14,
                        color: dirColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  r.category.displayName,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                              if (r.isAutomatic) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0891B2).withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    r.source.badgeLabel,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0891B2),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (r.notes != null && r.notes!.isNotEmpty)
                            Text(
                              r.notes!,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? Colors.white38 : Colors.grey,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${isInput ? '+' : '-'}${r.volume.toStringAsFixed(0)} mL',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: dirColor,
                          ),
                        ),
                        Text(
                          DateFormat('MMM d · HH:mm').format(r.timestamp),
                          style: TextStyle(
                            fontSize: 10,
                            color: isDark ? Colors.white38 : Colors.grey,
                          ),
                        ),
                      ],
                    ),
                    if (widget.canEdit && r.isAutomatic) ...[
                      const SizedBox(width: 8),
                      Tooltip(
                        message: 'Recorded from the MAR - correct the MAR entry instead.',
                        child: Icon(
                          LucideIcons.lock,
                          size: 14,
                          color: isDark ? Colors.white38 : Colors.grey,
                        ),
                      ),
                    ],
                    if (widget.canEdit && !r.isAutomatic) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(LucideIcons.trash2, size: 14),
                        color: Colors.red.shade300,
                        onPressed: () {
                          widget.patientCtrl.deleteFluidRecord(r.id);
                        },
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Add fluid dialog
  // ---------------------------------------------------------------------------

  void _showAddFluidDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    FluidDirection direction = FluidDirection.input;
    FluidCategory? category;
    final volumeCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final inputCategories = FluidCategory.values
              .where((c) => c.isInputCategory)
              .toList();
          final outputCategories = FluidCategory.values
              .where((c) => c.isOutputCategory)
              .toList();
          final categories =
              direction == FluidDirection.input ? inputCategories : outputCategories;

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            title: const Text(
              'Add Fluid Record',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Direction toggle
                    Row(
                      children: [
                        Expanded(
                          child: _DialogToggle(
                            label: 'Input',
                            icon: LucideIcons.arrowDownToLine,
                            isActive: direction == FluidDirection.input,
                            color: const Color(0xFF0EA5E9),
                            isDark: isDark,
                            onTap: () => setDlgState(() {
                              direction = FluidDirection.input;
                              category = null;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _DialogToggle(
                            label: 'Output',
                            icon: LucideIcons.arrowUpFromLine,
                            isActive: direction == FluidDirection.output,
                            color: const Color(0xFFF59E0B),
                            isDark: isDark,
                            onTap: () => setDlgState(() {
                              direction = FluidDirection.output;
                              category = null;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Category
                    DropdownButtonFormField<FluidCategory>(
                      value: category,
                      decoration: InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                      items: categories.map((c) => DropdownMenuItem(
                        value: c,
                        child: Text(c.displayName),
                      )).toList(),
                      onChanged: (v) => setDlgState(() => category = v),
                    ),
                    const SizedBox(height: 12),

                    // Volume
                    TextField(
                      controller: volumeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Volume (mL)',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Notes
                    TextField(
                      controller: notesCtrl,
                      decoration: InputDecoration(
                        labelText: 'Notes (optional)',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0891B2)),
                onPressed: () async {
                  // A decimal comma is read ("250,5"); a volume that is
                  // not a number is said so, not silently ignored.
                  final vol = ClinicalNumber.parse(volumeCtrl.text);
                  if (volumeCtrl.text.trim().isNotEmpty && vol == null) {
                    AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(const ['Volume']));
                    return;
                  }
                  if (vol == null || vol <= 0 || category == null) return;

                  final authCtrl = Get.find<AuthController>();
                  final record = FluidRecord(
                    id: '',
                    patientId: widget.patient.id,
                    encounterId: widget.encounter.id,
                    timestamp: DateTime.now(),
                    direction: direction,
                    category: category!,
                    volume: vol,
                    notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
                    recordedBy: authCtrl.user.value?.name,
                    recordedById: authCtrl.user.value?.uid,
                    createdAt: DateTime.now(),
                  );
                  // IV fluid or blood already ordered reaches the balance
                  // from the MAR; entering it again would count it twice.
                  final charted = _chartedFluidOrders();
                  if (direction == FluidDirection.input &&
                      (category == FluidCategory.ivFluid ||
                          category == FluidCategory.bloodProduct) &&
                      charted.isNotEmpty) {
                    final addAnyway = await _confirmPossibleDuplicate(ctx, charted);
                    if (addAnyway != true) return;
                  }
                  try {
                    await widget.patientCtrl.addFluidRecord(record);
                  } on Object {
                    // The controller said why; the entry stays to save again
                    // rather than missing from the balance.
                    return;
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Summary card
// ---------------------------------------------------------------------------

class _SummaryCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String subtitle;
  final bool isDark;

  const _SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.subtitle,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 10,
              color: isDark ? Colors.white38 : Colors.grey,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Dialog toggle button
// ---------------------------------------------------------------------------

class _DialogToggle extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isActive;
  final Color color;
  final bool isDark;
  final VoidCallback onTap;

  const _DialogToggle({
    required this.label,
    required this.icon,
    required this.isActive,
    required this.color,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isActive ? color.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive ? color : (isDark ? Colors.white12 : const Color(0xFFCBD5E1)),
            width: isActive ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: isActive ? color : Colors.grey),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                color: isActive ? color : Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
