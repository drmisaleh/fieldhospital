import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/pharmacy_reports.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

String _qty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// The pharmacy portal's Reports view (docs/pharmacy-portal-design.md §7,
/// phase 5): consumption over the last 7, 30 or 90 days, product by product,
/// with how long the stock lasts at that rate, and how much each ward drew.
class PharmacyReportsView extends StatefulWidget {
  /// The day to judge stock by; today when null.
  final DateTime? today;

  const PharmacyReportsView({super.key, this.today});

  @override
  State<PharmacyReportsView> createState() => _PharmacyReportsViewState();
}

class _PharmacyReportsViewState extends State<PharmacyReportsView> {
  static const _periods = [7, 30, 90];

  PharmacyController get _ctrl => Get.find<PharmacyController>();
  PatientController get _patients => Get.find<PatientController>();

  @override
  void initState() {
    super.initState();
    _ctrl.setReportPeriod(_ctrl.reportDays.value);
  }

  DataColumn _col(String label, {bool numeric = true}) =>
      DataColumn(label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)), numeric: numeric);

  DataCell _cell(String text) => DataCell(Text(text, style: const TextStyle(fontSize: 12)));

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = TextStyle(fontSize: 12, color: isDark ? Colors.white54 : Colors.grey.shade600);

    return Obx(() {
      final failed = _ctrl.reportError.value;
      if (failed != null) return AppErrorState(title: 'The report could not be loaded', message: failed);
      final report = ConsumptionReport.build(
        from: _ctrl.reportFrom.value,
        to: _ctrl.reportTo.value,
        events: _ctrl.reportEvents,
        movements: _ctrl.reportMovements,
        items: _ctrl.stockItems,
        products: _patients.drugProducts,
        encounters: _patients.allEncounters,
        today: widget.today ?? DateTime.now(),
      );
      final lastDay = report.to.subtract(const Duration(days: 1));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final d in _periods)
                      ChoiceChip(
                        key: Key('report-days-$d'),
                        label: Text('Last $d days', style: const TextStyle(fontSize: 12)),
                        selected: _ctrl.reportDays.value == d,
                        color: AppChip.fill(context, selected: AppColors.tint(const Color(0xFF8B5CF6))),
                        onSelected: (_) => _ctrl.setReportPeriod(d),
                      ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const Key('report-copy'),
                icon: const Icon(LucideIcons.copy, size: 16),
                label: const Text('Copy CSV'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: report.toCsv()));
                  AppToast.success('Copied', 'Consumption report copied as CSV');
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${DateFormat('d MMM yyyy').format(report.from)} to ${DateFormat('d MMM yyyy').format(lastDay)}: '
            'what the pharmacy received, sent to the wards, got back, sent home and wrote off, '
            'and how long its stock lasts at this rate.',
            style: muted,
          ),
          const Divider(height: 28),
          if (report.rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: Text('Nothing moved in this period.', style: TextStyle(color: Colors.grey))),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                key: const Key('report-table'),
                columnSpacing: 20,
                headingRowHeight: 36,
                dataRowMinHeight: 30,
                dataRowMaxHeight: 40,
                columns: [
                  _col('Product', numeric: false),
                  _col('Received'),
                  _col('Issued'),
                  _col('Returned'),
                  _col('Take-home'),
                  _col('Written off'),
                  _col('Counts'),
                  _col('A day'),
                  _col('In pharmacy'),
                  _col('Days left'),
                ],
                rows: [
                  for (final r in report.rows)
                    DataRow(cells: [
                      DataCell(Text('${r.label} (${r.unit})', style: const TextStyle(fontSize: 12))),
                      _cell(_qty(r.received)),
                      _cell(_qty(r.issued)),
                      _cell(_qty(r.returned)),
                      _cell(_qty(r.takeHome)),
                      _cell(_qty(r.writtenOff)),
                      _cell(_qty(r.adjusted)),
                      _cell(r.dailyUse.toStringAsFixed(1)),
                      _cell(r.product == null ? '-' : _qty(r.onHand)),
                      DataCell(Text(
                        r.daysLeft == null ? '-' : r.daysLeft!.floor().toString(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: r.daysLeft != null && r.daysLeft! < 7 ? const Color(0xFFDC2626) : null,
                        ),
                      )),
                    ]),
                ],
              ),
            ),
          if (report.wards.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text('By ward', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            for (final w in report.wards)
              Text(
                '${w.ward}: ${w.issues} issue${w.issues == 1 ? '' : 's'}, ${w.returns} return${w.returns == 1 ? '' : 's'}, '
                '${w.takeHomes} take-home',
                style: const TextStyle(fontSize: 13),
              ),
          ],
        ],
      );
    });
  }
}
