import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/pharmacy_reports.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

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

  DataColumn _col(BuildContext context, String label, {bool numeric = true}) =>
      DataColumn(label: Text(label, style: context.text.tableHeader), numeric: numeric);

  DataCell _cell(BuildContext context, String text) => DataCell(Text(text, style: context.text.tableCell));

  static String _times(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final failed = _ctrl.reportError.value;
      if (failed != null) return AppErrorState(title: 'The report could not be loaded', message: failed);
      if (!_ctrl.reportLoaded.value || !_ctrl.stockLoaded.value) return const AppLoadingState();
      final colors = context.colors;
      final report = ConsumptionReport.build(
        from: _ctrl.reportFrom.value,
        to: _ctrl.reportTo.value,
        events: _ctrl.reportEvents,
        movements: _ctrl.reportMovements,
        items: _ctrl.stockItems,
        products: _patients.drugProducts,
        encounters: _patients.allEncounters,
        locations: _ctrl.locations,
        today: widget.today ?? DateTime.now(),
      );
      final lastDay = report.to.subtract(const Duration(days: 1));
      // Its own scroll: a long list of products overflowed the tab.
      return SingleChildScrollView(
        key: const Key('report-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final d in _periods)
                      ChoiceChip(
                        key: Key('report-days-$d'),
                        label: Text('Last $d days'),
                        selected: _ctrl.reportDays.value == d,
                        onSelected: (_) => _ctrl.setReportPeriod(d),
                      ),
                  ],
                ),
                TextButton.icon(
                  key: const Key('report-copy'),
                  icon: const Icon(LucideIcons.copy, size: AppDimensions.iconSm),
                  label: const Text('Copy CSV'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: report.toCsv()));
                    AppToast.success('Copied', 'Consumption report copied as CSV');
                  },
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${DateFormat('d MMM yyyy').format(report.from)} to ${DateFormat('d MMM yyyy').format(lastDay)}: '
              'what the pharmacy received, sent to the wards (to patients and onto ward shelves), got back, '
              'sent home and wrote off, and how long its stock lasts at this rate.',
              style: context.text.bodySmall,
            ),
            const SizedBox(height: AppSpacing.lg),
            if (report.rows.isEmpty)
              const AppEmptyState(icon: LucideIcons.chartColumn, title: 'Nothing moved in this period')
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  key: const Key('report-table'),
                  columnSpacing: AppSpacing.lgPlus,
                  // Rows grow with the text: a drug's name is never cut.
                  dataRowMaxHeight: double.infinity,
                  columns: [
                    _col(context, 'Product', numeric: false),
                    _col(context, 'Received'),
                    _col(context, 'Issued'),
                    _col(context, 'Returned'),
                    _col(context, 'Take-home'),
                    _col(context, 'Written off'),
                    _col(context, 'Counts'),
                    _col(context, 'A day'),
                    _col(context, 'In pharmacy'),
                    _col(context, 'Days left'),
                  ],
                  rows: [
                    for (final r in report.rows)
                      DataRow(cells: [
                        DataCell(Text('${r.label} (${r.unit})', style: context.text.tableCell)),
                        _cell(context, stockQty(r.received)),
                        _cell(context, stockQty(r.issued)),
                        _cell(context, stockQty(r.returned)),
                        _cell(context, stockQty(r.takeHome)),
                        _cell(context, stockQty(r.writtenOff)),
                        _cell(context, stockQty(r.adjusted)),
                        _cell(context, r.dailyUse.toStringAsFixed(1)),
                        _cell(context, r.product == null ? '-' : stockQty(r.onHand)),
                        DataCell(Text(
                          r.daysLeft == null ? '-' : r.daysLeft!.floor().toString(),
                          style: context.text.tableCell.copyWith(
                            fontWeight: FontWeight.w600,
                            color: r.daysLeft != null && r.daysLeft! < 7 ? colors.dangerStrong : null,
                          ),
                        )),
                      ]),
                  ],
                ),
              ),
            if (report.wards.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xl),
              Text('By ward', style: context.text.sectionTitle),
              const SizedBox(height: AppSpacing.xs),
              for (final w in report.wards)
                Text(
                  [
                    '${w.ward}: ${_times(w.issues, 'issue')}',
                    if (w.deliveries > 0) _times(w.deliveries, 'shelf delivery').replaceFirst('deliverys', 'deliveries'),
                    _times(w.returns, 'return'),
                    '${w.takeHomes} take-home',
                  ].join(', '),
                  key: ValueKey('report-ward-${w.ward}'),
                  style: context.text.body,
                ),
            ],
          ],
        ),
      );
    });
  }
}
