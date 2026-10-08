import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/patient.dart';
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        width: 1000,
        height: 700,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ICRC Field Hospital — Laboratory Bench Sheet',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Printed ${DateFormat('yyyy-MM-dd HH:mm').format(date)} · Section: ${bench.label} · Total orders: ${items.length}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
                Row(
                  children: [
                    OutlinedButton.icon(
                      key: const Key('lab-bench-sheet-print'),
                      onPressed: () => printLabBenchSheet(
                        items,
                        printedAt: date,
                        section: bench.label,
                        patients: patients,
                      ),
                      icon: const Icon(LucideIcons.printer, size: 16),
                      label: const Text('Print Sheet'),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 24),
            Expanded(
              child: items.isEmpty
                  ? const Center(
                      child: Text('No orders matching current criteria to generate bench sheet.'),
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowColor: WidgetStateProperty.all(
                            isDark ? const Color(0xFF1E293B) : Colors.grey.shade100,
                          ),
                          columns: const [
                            DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Priority', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Patient / ID', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Unit', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Ordered Tests & Container', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Specimen Stage', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Bench Tech / Verified', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Raw Findings / Result', style: TextStyle(fontWeight: FontWeight.bold))),
                          ],
                          rows: List.generate(items.length, (index) {
                            final item = items[index];
                            final primaryTest = item.request.tests.isNotEmpty ? item.request.tests.first : 'Test';
                            final tube = LabTubeHelper.forTest(primaryTest, specimenSource: item.request.specimenSource);

                            return DataRow(
                              cells: [
                                DataCell(Text('${index + 1}')),
                                DataCell(
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: item.request.priority.color.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      item.request.priority.displayName.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: item.request.priority.color,
                                      ),
                                    ),
                                  ),
                                ),
                                DataCell(Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(item.patientName, style: const TextStyle(fontWeight: FontWeight.w600)),
                                    if (item.encounter.icrcId != null && item.encounter.icrcId!.isNotEmpty)
                                      Text(
                                        item.encounter.icrcId!,
                                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                                      ),
                                  ],
                                )),
                                DataCell(Text(item.encounter.type.displayName)),
                                DataCell(Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(item.request.tests.join(', '), style: const TextStyle(fontSize: 12)),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Tube: ${tube.label}',
                                      style: TextStyle(fontSize: 10, color: Color(tube.colorHex), fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                )),
                                DataCell(Text(item.isCompleted ? 'Resulted' : (item.isRejected ? 'Rejected' : item.stage.label))),
                                const DataCell(Row(
                                  children: [
                                    Icon(LucideIcons.square, size: 16, color: Colors.grey),
                                    SizedBox(width: 8),
                                    Text('___________', style: TextStyle(color: Colors.grey)),
                                  ],
                                )),
                                const DataCell(Text('_____________________', style: TextStyle(color: Colors.grey))),
                              ],
                            );
                          }),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
