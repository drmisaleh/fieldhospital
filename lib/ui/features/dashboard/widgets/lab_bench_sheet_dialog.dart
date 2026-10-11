import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/patient.dart';
import '../../../design_system/design_system.dart';
import 'lab_specimen_print.dart';

/// Printable daily laboratory bench sheet dialog for paper-based redundancy and offline bench tracking.
class LabBenchSheetDialog extends StatelessWidget {
  final List<LabWorklistItem> items;
  /// When the sheet was printed: it lists what is open now, whatever day
  /// those orders were placed.
  final DateTime date;
  final LabBenchCategory bench;

  /// For each patient's second identifier on the printed sheet.
  final Map<String, Patient> patients;

  const LabBenchSheetDialog({
    super.key,
    required this.items,
    required this.date,
    required this.bench,
    this.patients = const {},
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The table scrolls sideways; a cell that holds a list (the tests, a
    // long name) is capped and wraps instead of widening the sheet, and
    // every row grows with what it holds, so nothing is clipped at a large
    // text size.
    final wide = AppDimensions.scaled(context, 220);
    final narrow = AppDimensions.scaled(context, 160);
    final head = context.text.tableHeader;

    return AppDialog(
      title: '${FacilityIdentity.currentName} — Laboratory Bench Sheet',
      subtitle:
          'Printed ${DateFormat('yyyy-MM-dd HH:mm').format(date)} · Section: ${bench.label} · Total orders: ${items.length}',
      icon: LucideIcons.clipboardList,
      maxWidth: AppDimensions.readingMaxWidth,
      actions: [
        FilledButton.icon(
          key: const Key('lab-bench-sheet-print'),
          onPressed: () => printLabBenchSheet(
            items,
            printedAt: date,
            section: bench.label,
            patients: patients,
          ),
          icon: const Icon(LucideIcons.printer, size: AppDimensions.iconSm),
          label: const Text('Print Sheet'),
        ),
      ],
      child: items.isEmpty
          ? const AppEmptyState(
              icon: LucideIcons.clipboardList,
              title: 'No orders matching current criteria to generate bench sheet.',
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStatePropertyAll(colors.fill),
                // DataTable's own heading height, grown with the header text.
                headingRowHeight: AppDimensions.forText(context, 56, fontSize: AppTypography.tableHeader.fontSize!),
                dataRowMaxHeight: double.infinity,
                columns: [
                  DataColumn(label: Text('#', style: head)),
                  DataColumn(label: Text('Priority', style: head)),
                  DataColumn(label: Text('Patient / ID', style: head)),
                  DataColumn(label: Text('Unit', style: head)),
                  DataColumn(label: Text('Ordered Tests & Container', style: head)),
                  DataColumn(label: Text('Specimen Stage', style: head)),
                  DataColumn(label: Text('Bench Tech / Verified', style: head)),
                  DataColumn(label: Text('Raw Findings / Result', style: head)),
                ],
                rows: List.generate(items.length, (index) {
                  final item = items[index];
                  final primaryTest = item.request.tests.isNotEmpty ? item.request.tests.first : 'Test';
                  final tube = LabTubeHelper.forTest(primaryTest, specimenSource: item.request.specimenSource);
                  final visitId = item.encounter.visitId;

                  return DataRow(
                    cells: [
                      DataCell(Text('${index + 1}', style: context.text.tableCell)),
                      DataCell(AppBadge(
                        label: item.request.priority.displayName,
                        color: item.request.priority.color,
                        uppercase: true,
                      )),
                      DataCell(_cell(
                        narrow,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              item.patientName,
                              style: context.text.tableCell.copyWith(fontWeight: FontWeight.w600),
                            ),
                            if (visitId != null && visitId.isNotEmpty)
                              Text(visitId, style: context.text.caption),
                          ],
                        ),
                      )),
                      DataCell(Text(item.encounter.type.displayName, style: context.text.tableCell)),
                      DataCell(_cell(
                        wide,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(item.request.tests.join(', '), style: context.text.tableCell),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              'Tube: ${tube.label}',
                              style: AppTypography.badge.copyWith(color: Color(tube.colorHex)),
                            ),
                          ],
                        ),
                      )),
                      DataCell(Text(
                        item.isCompleted ? 'Resulted' : (item.isRejected ? 'Rejected' : item.stage.label),
                        style: context.text.tableCell,
                      )),
                      DataCell(Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.square, size: AppDimensions.iconSm, color: colors.textFaint),
                          const SizedBox(width: AppSpacing.sm),
                          Text('___________', style: context.text.tableCell.copyWith(color: colors.textFaint)),
                        ],
                      )),
                      DataCell(Text(
                        '_____________________',
                        style: context.text.tableCell.copyWith(color: colors.textFaint),
                      )),
                    ],
                  );
                }),
              ),
            ),
    );
  }

  /// A cell that wraps at [maxWidth] rather than widening its column.
  Widget _cell(double maxWidth, Widget child) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}
