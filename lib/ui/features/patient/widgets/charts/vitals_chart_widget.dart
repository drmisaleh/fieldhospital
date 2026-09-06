import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/clinical_value_interpretation.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import '../../../../widgets/vitals_trend_chart.dart';
import '../../../workspace/widgets/patient_scope.dart';

// ---------------------------------------------------------------------------
// Vitals Chart Widget
// ---------------------------------------------------------------------------

class VitalsChartWidget extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;

  const VitalsChartWidget({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
  });

  @override
  State<VitalsChartWidget> createState() => _VitalsChartWidgetState();
}

class _VitalsChartWidgetState extends State<VitalsChartWidget> {
  bool _showTrends = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Obx(() {
      final vitals = PatientScope.of(context).selectedEncounterVitals.toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Section header + toggle
                _buildHeader(context, isDark, vitals.length),
                const SizedBox(height: 16),

                if (vitals.isEmpty)
                  _buildEmpty(context, isDark)
                else ...[
                  if (!_showTrends) _buildFlowsheet(context, isDark, vitals),
                  if (_showTrends) _buildTrends(context, isDark, vitals),
                ],
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _buildHeader(BuildContext context, bool isDark, int count) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF0EA5E9).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(LucideIcons.activity, size: 18, color: Color(0xFF0EA5E9)),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vital Signs',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF0EA5E9),
              ),
            ),
            Text(
              '$count recording${count != 1 ? 's' : ''}',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white38 : Colors.grey,
              ),
            ),
          ],
        ),
        const Spacer(),
        // Flowsheet / Trends toggle
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ToggleButton(
                label: 'Flowsheet',
                icon: LucideIcons.table2,
                isActive: !_showTrends,
                isDark: isDark,
                onTap: () => setState(() => _showTrends = false),
              ),
              _ToggleButton(
                label: 'Trends',
                icon: LucideIcons.trendingUp,
                isActive: _showTrends,
                isDark: isDark,
                onTap: () => setState(() => _showTrends = true),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Flowsheet
  // ---------------------------------------------------------------------------

  Widget _buildFlowsheet(BuildContext context, bool isDark, List vitals) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(
            isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          ),
          headingTextStyle: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
            color: isDark ? Colors.white54 : const Color(0xFF64748B),
          ),
          dataTextStyle: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
          columnSpacing: 20,
          columns: const [
            DataColumn(label: Text('TIME')),
            DataColumn(label: Text('BP (mmHg)')),
            DataColumn(label: Text('HR (bpm)')),
            DataColumn(label: Text('TEMP (°C)')),
            DataColumn(label: Text('SpO₂ (%)')),
            DataColumn(label: Text('RR (/min)')),
            DataColumn(label: Text('PAIN')),
            DataColumn(label: Text('GLUCOSE')),
            DataColumn(label: Text('BY')),
          ],
          rows: vitals.map<DataRow>((v) {
            return DataRow(
              cells: [
                DataCell(Text(DateFormat('MMM d\nHH:mm').format(v.timestamp))),
                DataCell(_interpretedCell(
                  v.bloodPressure ?? '—',
                  v.bloodPressure != null
                      ? _bpStatus(v.bloodPressure!)
                      : ClinicalValueStatus.unknown,
                  isDark,
                )),
                DataCell(_interpretedCell(
                  v.heartRate != null ? '${v.heartRate}' : '—',
                  v.heartRate != null
                      ? ClinicalThresholds.heartRate.interpret(v.heartRate!.toDouble())
                      : ClinicalValueStatus.unknown,
                  isDark,
                )),
                DataCell(_interpretedCell(
                  v.temperature != null ? v.temperature!.toStringAsFixed(1) : '—',
                  v.temperature != null
                      ? ClinicalThresholds.temperatureC.interpret(v.temperature!)
                      : ClinicalValueStatus.unknown,
                  isDark,
                )),
                DataCell(_interpretedCell(
                  v.spo2 != null ? '${v.spo2}%' : '—',
                  v.spo2 != null
                      ? ClinicalThresholds.spo2.interpret(v.spo2!.toDouble())
                      : ClinicalValueStatus.unknown,
                  isDark,
                )),
                DataCell(_interpretedCell(
                  v.respiratoryRate != null ? '${v.respiratoryRate}' : '—',
                  v.respiratoryRate != null
                      ? ClinicalThresholds.respiratoryRate.interpret(v.respiratoryRate!.toDouble())
                      : ClinicalValueStatus.unknown,
                  isDark,
                )),
                DataCell(Text(v.painLevel != null ? '${v.painLevel}/10' : '—')),
                DataCell(Text(
                  v.bloodGlucoseLevel != null
                      ? '${v.bloodGlucoseLevel!.toStringAsFixed(0)} mg/dL'
                      : '—',
                )),
                DataCell(Text(
                  Get.find<AuthController>().getUserName(v.createdBy, fallback: '—'),
                  style: const TextStyle(fontSize: 11),
                )),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  ClinicalValueStatus _bpStatus(String bp) {
    if (!bp.contains('/')) return ClinicalValueStatus.unknown;
    final sys = double.tryParse(bp.split('/')[0].trim());
    if (sys == null) return ClinicalValueStatus.unknown;
    return ClinicalThresholds.systolicBp.interpret(sys);
  }

  Widget _interpretedCell(String value, ClinicalValueStatus status, bool isDark) {
    if (value == '—') return Text(value);
    Color? color;
    if (status == ClinicalValueStatus.criticalHigh || status == ClinicalValueStatus.criticalLow) {
      color = const Color(0xFFEF4444);
    } else if (status == ClinicalValueStatus.high || status == ClinicalValueStatus.low) {
      color = const Color(0xFFF59E0B);
    }
    return Text(
      value,
      style: TextStyle(
        fontWeight: color != null ? FontWeight.bold : FontWeight.normal,
        color: color ?? (isDark ? Colors.white : const Color(0xFF0F172A)),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Trends
  // ---------------------------------------------------------------------------

  Widget _buildTrends(BuildContext context, bool isDark, List vitals) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: VitalsTrendChart(vitals: vitals.cast()),
    );
  }

  Widget _buildEmpty(BuildContext context, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(40),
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
            Icon(
              LucideIcons.activity,
              size: 40,
              color: isDark ? Colors.white12 : Colors.grey.shade200,
            ),
            const SizedBox(height: 12),
            Text(
              'No vital signs recorded for this encounter.',
              style: TextStyle(
                color: isDark ? Colors.white38 : Colors.grey,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Toggle button
// ---------------------------------------------------------------------------

class _ToggleButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isActive;
  final bool isDark;
  final VoidCallback onTap;

  const _ToggleButton({
    required this.label,
    required this.icon,
    required this.isActive,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isActive
              ? const Color(0xFF0EA5E9).withValues(alpha: isDark ? 0.2 : 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isActive
                  ? const Color(0xFF0EA5E9)
                  : (isDark ? Colors.white38 : Colors.grey),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                color: isActive
                    ? const Color(0xFF0EA5E9)
                    : (isDark ? Colors.white54 : Colors.grey),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
