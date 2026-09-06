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

class BloodGlucoseChartWidget extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final PatientController patientCtrl;

  const BloodGlucoseChartWidget({
    super.key,
    required this.patient,
    required this.encounter,
    required this.patientCtrl,
  });

  @override
  State<BloodGlucoseChartWidget> createState() => _BloodGlucoseChartWidgetState();
}

class _BloodGlucoseChartWidgetState extends State<BloodGlucoseChartWidget> {
  bool _showTrend = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Obx(() {
      final glucoseVitals = PatientScope.of(context).selectedEncounterVitals
          .where((v) => v.bloodGlucoseLevel != null)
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
                _buildHeader(context, isDark, glucoseVitals.length),
                const SizedBox(height: 16),

                if (glucoseVitals.isEmpty)
                  _buildEmpty(isDark)
                else ...[
                  _buildSummaryRow(context, isDark, glucoseVitals),
                  const SizedBox(height: 16),

                  if (_showTrend) ...[
                    _buildTrendChart(context, isDark, glucoseVitals),
                    const SizedBox(height: 16),
                  ],

                  _buildFlowsheet(context, isDark, glucoseVitals),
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
            color: const Color(0xFF10B981).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(LucideIcons.testTube, size: 18, color: Color(0xFF10B981)),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Blood Glucose',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF10B981),
              ),
            ),
            Text(
              '$count reading${count != 1 ? 's' : ''}',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white38 : Colors.grey,
              ),
            ),
          ],
        ),
        const Spacer(),
        if (count > 1)
          GestureDetector(
            onTap: () => setState(() => _showTrend = !_showTrend),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: _showTrend
                    ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.2 : 0.1)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _showTrend
                      ? const Color(0xFF10B981)
                      : (isDark ? Colors.white12 : const Color(0xFFCBD5E1)),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.trendingUp,
                    size: 13,
                    color: _showTrend
                        ? const Color(0xFF10B981)
                        : (isDark ? Colors.white38 : Colors.grey),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Trend',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: _showTrend ? FontWeight.bold : FontWeight.normal,
                      color: _showTrend
                          ? const Color(0xFF10B981)
                          : (isDark ? Colors.white54 : Colors.grey),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSummaryRow(
    BuildContext context,
    bool isDark,
    List vitals,
  ) {
    double latest = vitals.first.bloodGlucoseLevel!;
    DateTime latestTime = vitals.first.timestamp;
    String? latestCtx = vitals.first.bloodGlucoseContext?.displayName;

    double highest = latest;
    DateTime highestTime = latestTime;
    String? highestCtx = latestCtx;

    double lowest = latest;
    DateTime lowestTime = latestTime;
    String? lowestCtx = latestCtx;

    for (final v in vitals) {
      final g = v.bloodGlucoseLevel! as double;
      final ctx = v.bloodGlucoseContext?.displayName as String?;
      if (g > highest) {
        highest = g;
        highestTime = v.timestamp;
        highestCtx = ctx;
      }
      if (g < lowest) {
        lowest = g;
        lowestTime = v.timestamp;
        lowestCtx = ctx;
      }
    }

    ClinicalValueStatus _statusFor(double v) =>
        ClinicalThresholds.bloodGlucoseMgDl.interpret(v);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 500;
        final cards = [
          _GlucoseCard(
            label: 'Latest',
            value: latest.toStringAsFixed(0),
            time: latestTime,
            context: latestCtx,
            status: _statusFor(latest),
            isDark: isDark,
          ),
          _GlucoseCard(
            label: 'Highest',
            value: highest.toStringAsFixed(0),
            time: highestTime,
            context: highestCtx,
            status: _statusFor(highest),
            isDark: isDark,
          ),
          _GlucoseCard(
            label: 'Lowest',
            value: lowest.toStringAsFixed(0),
            time: lowestTime,
            context: lowestCtx,
            status: _statusFor(lowest),
            isDark: isDark,
          ),
        ];

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: cards
                .map((c) => Expanded(
                      child: Padding(padding: const EdgeInsets.only(right: 10), child: c),
                    ))
                .toList(),
          );
        }
        return Column(
          children: cards
              .map((c) => Padding(padding: const EdgeInsets.only(bottom: 10), child: c))
              .toList(),
        );
      },
    );
  }

  Widget _buildTrendChart(BuildContext context, bool isDark, List vitals) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      // Reuse VitalsTrendChart pre-selecting blood glucose metric
      child: VitalsTrendChart(
        vitals: vitals.cast(),
        initialMetric: VitalMetricType.bloodGlucoseLevel,
      ),
    );
  }

  Widget _buildFlowsheet(BuildContext context, bool isDark, List vitals) {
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
              'Readings (${vitals.length})',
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
            itemCount: vitals.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
            ),
            itemBuilder: (context, index) {
              final v = vitals[index];
              final g = v.bloodGlucoseLevel as double;
              final status = ClinicalThresholds.bloodGlucoseMgDl.interpret(g);
              final statusColor = _colorForStatus(status);
              final isAbnormal = status.isAbnormal;

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Text(
                      DateFormat('MMM d\nHH:mm').format(v.timestamp),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? Colors.white54 : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        v.bloodGlucoseContext?.displayName ?? 'Random',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white70 : const Color(0xFF475569),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: isAbnormal
                          ? BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: statusColor.withValues(alpha: 0.4)),
                            )
                          : null,
                      child: Text(
                        '${g.toStringAsFixed(0)} mg/dL',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isAbnormal
                              ? statusColor
                              : (isDark ? Colors.white : const Color(0xFF0F172A)),
                        ),
                      ),
                    ),
                    if (v.createdBy != null) ...[
                      const SizedBox(width: 12),
                      Text(
                        Get.find<AuthController>().getUserName(v.createdBy, fallback: ''),
                        style: TextStyle(
                          fontSize: 10,
                          color: isDark ? Colors.white38 : Colors.grey,
                        ),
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
            Icon(LucideIcons.testTube, size: 40,
                color: isDark ? Colors.white12 : Colors.grey.shade200),
            const SizedBox(height: 12),
            Text(
              'No blood glucose readings for this encounter.',
              style: TextStyle(
                  color: isDark ? Colors.white38 : Colors.grey, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Color _colorForStatus(ClinicalValueStatus s) {
    switch (s) {
      case ClinicalValueStatus.criticalHigh:
      case ClinicalValueStatus.criticalLow:
        return const Color(0xFFEF4444);
      case ClinicalValueStatus.high:
        return const Color(0xFFF59E0B);
      case ClinicalValueStatus.low:
        return const Color(0xFF3B82F6);
      default:
        return const Color(0xFF10B981);
    }
  }
}

// ---------------------------------------------------------------------------
// Glucose card
// ---------------------------------------------------------------------------

class _GlucoseCard extends StatelessWidget {
  final String label;
  final String value;
  final DateTime time;
  final String? context;
  final ClinicalValueStatus status;
  final bool isDark;

  const _GlucoseCard({
    required this.label,
    required this.value,
    required this.time,
    this.context,
    required this.status,
    required this.isDark,
  });

  Color get _statusColor {
    switch (status) {
      case ClinicalValueStatus.criticalHigh:
      case ClinicalValueStatus.criticalLow:
        return const Color(0xFFEF4444);
      case ClinicalValueStatus.high:
        return const Color(0xFFF59E0B);
      case ClinicalValueStatus.low:
        return const Color(0xFF3B82F6);
      default:
        return const Color(0xFF10B981);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: status.isAbnormal
              ? _statusColor.withValues(alpha: 0.4)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: status.isAbnormal ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: status.isAbnormal
                      ? _statusColor
                      : (isDark ? Colors.white : const Color(0xFF0F172A)),
                  height: 1.0,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  'mg/dL',
                  style: TextStyle(
                    fontSize: 10,
                    color: isDark ? Colors.white38 : Colors.grey,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            DateFormat('MMM d · HH:mm').format(time),
            style: TextStyle(
              fontSize: 10,
              color: isDark ? Colors.white38 : Colors.grey,
            ),
          ),
          if (this.context != null)
            Text(
              this.context!,
              style: TextStyle(
                fontSize: 10,
                fontStyle: FontStyle.italic,
                color: isDark ? Colors.white38 : Colors.grey,
              ),
            ),
        ],
      ),
    );
  }
}
