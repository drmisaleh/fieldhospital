import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/anthropometric_measurement.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import '../../../../widgets/anthropometric_trend_chart.dart';

class AnthropometricChartWidget extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;

  const AnthropometricChartWidget({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
  });

  @override
  State<AnthropometricChartWidget> createState() => _AnthropometricChartWidgetState();
}

class _AnthropometricChartWidgetState extends State<AnthropometricChartWidget> {
  bool _showChart = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Obx(() {
      final measurements = widget.patientCtrl.selectedPatientAnthropometrics
          .where((a) => a.patientId == widget.patient.id)
          .toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context, isDark, measurements),
                const SizedBox(height: 16),

                if (measurements.isEmpty)
                  _buildEmpty(isDark)
                else ...[
                  _buildLatestCard(context, isDark, measurements.first),
                  const SizedBox(height: 16),
                  _buildHistorySection(context, isDark, measurements),
                  if (_showChart && measurements.length > 1) ...[
                    const SizedBox(height: 16),
                    _buildTrendChart(context, isDark, measurements),
                  ],
                ],
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _buildHeader(BuildContext context, bool isDark,
      List<AnthropometricMeasurement> measurements) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(LucideIcons.scale, size: 18, color: Color(0xFF8B5CF6)),
        ),
        const SizedBox(width: 10),
        Text(
          'Anthropometric',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF8B5CF6),
          ),
        ),
        const Spacer(),
        if (measurements.length > 1)
          TextButton.icon(
            onPressed: () => setState(() => _showChart = !_showChart),
            icon: Icon(
              _showChart ? LucideIcons.list : LucideIcons.trendingUp,
              size: 14,
            ),
            label: Text(_showChart ? 'Hide Trend' : 'Weight Trend'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF8B5CF6),
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }

  Widget _buildLatestCard(BuildContext context, bool isDark,
      AnthropometricMeasurement m) {
    return Container(
      padding: const EdgeInsets.all(16),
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
              Text(
                'Latest Measurements',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white54 : const Color(0xFF64748B),
                  letterSpacing: 0.5,
                ),
              ),
              const Spacer(),
              Text(
                DateFormat('MMM d, yyyy · HH:mm').format(m.timestamp),
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? Colors.white38 : Colors.grey,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 500;
              final metrics = <Widget>[
                if (m.weight != null)
                  _MetricTile(
                    label: 'Weight',
                    value: '${m.weight!.toStringAsFixed(1)} kg',
                    isDark: isDark,
                  ),
                if (m.height != null)
                  _MetricTile(
                    label: 'Height',
                    value: '${m.height!.toStringAsFixed(0)} cm',
                    isDark: isDark,
                  ),
                if (m.bmi != null)
                  _MetricTile(
                    label: 'BMI',
                    value: '${m.bmi!.toStringAsFixed(1)} kg/m²',
                    subtitle: m.bmiCategory,
                    isDark: isDark,
                  ),
                if (m.muac != null)
                  _MetricTile(
                    label: 'MUAC',
                    value: '${m.muac!.toStringAsFixed(1)} cm',
                    subtitle: m.muacCategory,
                    isDark: isDark,
                  ),
                if (m.headCircumference != null)
                  _MetricTile(
                    label: 'Head Circ.',
                    value: '${m.headCircumference!.toStringAsFixed(1)} cm',
                    isDark: isDark,
                  ),
                if (m.waistCircumference != null)
                  _MetricTile(
                    label: 'Waist',
                    value: '${m.waistCircumference!.toStringAsFixed(1)} cm',
                    isDark: isDark,
                  ),
              ];
              if (metrics.isEmpty) {
                return Text(
                  'No measurement values recorded.',
                  style: TextStyle(
                    color: isDark ? Colors.white38 : Colors.grey,
                    fontSize: 12,
                  ),
                );
              }
              if (isWide) {
                return Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: metrics.map((m) => SizedBox(width: 150, child: m)).toList(),
                );
              }
              return Column(
                children: metrics.map((m) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: m,
                )).toList(),
              );
            },
          ),
          if (m.recordedBy != null || m.recordedById != null) ...[
            const SizedBox(height: 8),
            Text(
              'Recorded by ${Get.find<AuthController>().getUserName(m.recordedById ?? m.recordedBy)}',
              style: TextStyle(
                fontSize: 10,
                color: isDark ? Colors.white38 : Colors.grey,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHistorySection(
    BuildContext context,
    bool isDark,
    List<AnthropometricMeasurement> measurements,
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
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text(
              'History (${measurements.length} records)',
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
            itemCount: measurements.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
            ),
            itemBuilder: (context, index) {
              final m = measurements[index];
              final summary = _buildSummaryString(m);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Text(
                      DateFormat('MMM d').format(m.timestamp),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white54 : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      DateFormat('HH:mm').format(m.timestamp),
                      style: TextStyle(
                        fontSize: 10,
                        color: isDark ? Colors.white38 : Colors.grey,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        summary,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    if (m.recordedBy != null || m.recordedById != null)
                      Text(
                        Get.find<AuthController>().getUserName(m.recordedById ?? m.recordedBy),
                        style: TextStyle(
                          fontSize: 10,
                          color: isDark ? Colors.white38 : Colors.grey,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  String _buildSummaryString(AnthropometricMeasurement m) {
    final parts = <String>[];
    if (m.weight != null) parts.add('${m.weight!.toStringAsFixed(1)} kg');
    if (m.height != null) parts.add('${m.height!.toStringAsFixed(0)} cm');
    if (m.bmi != null) parts.add('BMI ${m.bmi!.toStringAsFixed(1)}');
    if (m.muac != null) parts.add('MUAC ${m.muac!.toStringAsFixed(1)} cm');
    return parts.isEmpty ? 'No values' : parts.join(' · ');
  }

  Widget _buildTrendChart(
    BuildContext context,
    bool isDark,
    List<AnthropometricMeasurement> measurements,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: AnthropometricTrendChart(measurements: measurements),
    );
  }

  Widget _buildEmpty(bool isDark) {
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
            Icon(LucideIcons.scale, size: 40,
                color: isDark ? Colors.white12 : Colors.grey.shade200),
            const SizedBox(height: 12),
            Text(
              'No anthropometric measurements recorded.',
              style: TextStyle(
                  color: isDark ? Colors.white38 : Colors.grey, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Metric Tile
// ---------------------------------------------------------------------------

class _MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String? subtitle;
  final bool isDark;

  const _MetricTile({
    required this.label,
    required this.value,
    this.subtitle,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 10,
              color: isDark ? Colors.white38 : Colors.grey,
            ),
          ),
      ],
    );
  }
}
