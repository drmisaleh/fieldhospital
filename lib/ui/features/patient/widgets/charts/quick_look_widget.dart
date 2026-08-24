import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/fluid_record.dart';
import '../../../../../data/models/clinical_value_interpretation.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';

// ---------------------------------------------------------------------------
// Quick Look Widget
// ---------------------------------------------------------------------------

/// Displays the clinically most-relevant extreme values extracted from the
/// patient's vitals, anthropometrics, and fluid records for this encounter.
///
/// Does NOT duplicate data storage — queries from shared PatientController
/// streams only.
class QuickLookWidget extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final PatientController patientCtrl;

  const QuickLookWidget({
    super.key,
    required this.patient,
    required this.encounter,
    required this.patientCtrl,
  });

  @override
  State<QuickLookWidget> createState() => _QuickLookWidgetState();
}

class _QuickLookWidgetState extends State<QuickLookWidget> {
  bool _isExpanded = true;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: _buildCard(context, isDark),
        ),
      ),
    );
  }

  Widget _buildCard(BuildContext context, bool isDark) {
    final vitals = widget.patientCtrl.selectedEncounterVitals;
    final anthropometrics = widget.patientCtrl.selectedPatientAnthropometrics
        .where((a) => a.patientId == widget.patient.id)
        .toList();
    final fluidRecords = widget.patientCtrl.selectedEncounterFluidRecords;

    final extremes = _computeExtremes(vitals, anthropometrics, fluidRecords);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.12 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(context, isDark, extremes),
          if (_isExpanded) _buildExpandedBody(context, isDark, extremes),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header (always visible)
  // ---------------------------------------------------------------------------

  Widget _buildHeader(BuildContext context, bool isDark, List<_QuickLookItem> extremes) {
    final hasCritical = extremes.any((e) => e.status.isCritical);
    final hasAbnormal = extremes.any((e) => e.status.isAbnormal);
    final headerColor = hasCritical
        ? const Color(0xFFEF4444)
        : hasAbnormal
            ? const Color(0xFFF59E0B)
            : const Color(0xFF0EA5E9);

    return GestureDetector(
      onTap: () => setState(() => _isExpanded = !_isExpanded),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: headerColor.withValues(alpha: isDark ? 0.12 : 0.06),
          borderRadius: _isExpanded
              ? const BorderRadius.vertical(top: Radius.circular(16))
              : BorderRadius.circular(16),
          border: Border(
            bottom: _isExpanded
                ? BorderSide(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  )
                : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: headerColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(LucideIcons.zap, size: 18, color: headerColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Clinical Quick Look',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  if (!_isExpanded && extremes.isNotEmpty)
                    Text(
                      _buildCollapsedSummary(extremes),
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? Colors.white54 : const Color(0xFF64748B),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasCritical)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
                    ),
                    child: const Text(
                      '⚠ Critical',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFEF4444),
                      ),
                    ),
                  )
                else if (hasAbnormal)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                    ),
                    child: const Text(
                      'Abnormal',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                Icon(
                  _isExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 16,
                  color: isDark ? Colors.white38 : Colors.grey,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _buildCollapsedSummary(List<_QuickLookItem> extremes) {
    return extremes.take(3).map((e) => '${e.label} ${e.displayValue}${e.unit}').join(' · ');
  }

  // ---------------------------------------------------------------------------
  // Expanded body
  // ---------------------------------------------------------------------------

  Widget _buildExpandedBody(BuildContext context, bool isDark, List<_QuickLookItem> extremes) {
    if (extremes.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.clipboardX,
              size: 36,
              color: isDark ? Colors.white24 : Colors.grey.shade300,
            ),
            const SizedBox(height: 10),
            Text(
              'No clinical measurements recorded yet.',
              style: TextStyle(
                color: isDark ? Colors.white38 : Colors.grey,
                fontSize: 13,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 700;
          if (isWide) {
            // Responsive grid: 3 columns on wide
            return _buildGrid(context, isDark, extremes, 3);
          } else if (constraints.maxWidth >= 450) {
            return _buildGrid(context, isDark, extremes, 2);
          } else {
            return _buildGrid(context, isDark, extremes, 1);
          }
        },
      ),
    );
  }

  Widget _buildGrid(BuildContext context, bool isDark, List<_QuickLookItem> extremes, int cols) {
    final rows = <Widget>[];
    for (var i = 0; i < extremes.length; i += cols) {
      final rowItems = extremes.skip(i).take(cols).toList();
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < rowItems.length; j++) ...[
                Expanded(child: _buildValueCard(context, isDark, rowItems[j])),
                if (j < rowItems.length - 1) const SizedBox(width: 12),
              ],
              // Fill empty slots
              for (var k = rowItems.length; k < cols; k++) ...[
                const SizedBox(width: 12),
                const Expanded(child: SizedBox.shrink()),
              ],
            ],
          ),
        ),
      );
      if (i + cols < extremes.length) rows.add(const SizedBox(height: 12));
    }
    return Column(children: rows);
  }

  Widget _buildValueCard(BuildContext context, bool isDark, _QuickLookItem item) {
    final statusColor = _statusColor(item.status);
    final isAbnormal = item.status.isAbnormal;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isAbnormal
            ? statusColor.withValues(alpha: isDark ? 0.08 : 0.05)
            : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isAbnormal
              ? statusColor.withValues(alpha: 0.35)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: isAbnormal ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Label + status badge
          Row(
            children: [
              Expanded(
                child: Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: isDark ? Colors.white54 : const Color(0xFF64748B),
                  ),
                ),
              ),
              if (item.status != ClinicalValueStatus.unknown &&
                  item.status != ClinicalValueStatus.normal)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    item.status.label,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          // Value
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                item.displayValue,
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: isAbnormal
                      ? statusColor
                      : (isDark ? Colors.white : const Color(0xFF0F172A)),
                  height: 1.0,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  item.unit,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.white38 : Colors.grey,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Timestamp + author
          Text(
            DateFormat('MMM d · HH:mm').format(item.timestamp),
            style: TextStyle(
              fontSize: 10,
              color: isDark ? Colors.white38 : Colors.grey,
            ),
          ),
          if (item.contextNote != null) ...[
            const SizedBox(height: 2),
            Text(
              item.contextNote!,
              style: TextStyle(
                fontSize: 10,
                fontStyle: FontStyle.italic,
                color: isDark ? Colors.white38 : Colors.grey,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Extremes computation
  // ---------------------------------------------------------------------------

  List<_QuickLookItem> _computeExtremes(
    List vitals,
    List anthropometrics,
    List<FluidRecord> fluidRecords,
  ) {
    final results = <_QuickLookItem>[];
    final authCtrl = Get.find<AuthController>();

    // ------ Vitals extremes ------
    double? highestTemp;
    DateTime? highestTempTime;
    String? highestTempBy;

    double? lowestSystolic;
    DateTime? lowestSystolicTime;
    String? lowestSystolicBy;

    int? lowestSpo2;
    DateTime? lowestSpo2Time;
    String? lowestSpo2Context;
    String? lowestSpo2By;

    int? highestHr;
    DateTime? highestHrTime;
    String? highestHrBy;

    int? highestRr;
    DateTime? highestRrTime;
    String? highestRrBy;

    double? highestGlucose;
    DateTime? highestGlucoseTime;
    String? highestGlucoseContext;
    String? highestGlucoseBy;

    double? lowestGlucose;
    DateTime? lowestGlucoseTime;
    String? lowestGlucoseContext;
    String? lowestGlucoseBy;

    for (final v in vitals) {
      final whoRaw = v.createdBy ?? v.takenBy;
      final who = whoRaw != null ? authCtrl.getUserName(whoRaw) : null;

      if (v.temperature != null) {
        if (highestTemp == null || v.temperature! > highestTemp!) {
          highestTemp = v.temperature!;
          highestTempTime = v.timestamp;
          highestTempBy = who;
        }
      }
      if (v.bloodPressure != null && v.bloodPressure!.contains('/')) {
        final sys = double.tryParse(v.bloodPressure!.split('/')[0].trim());
        if (sys != null && (lowestSystolic == null || sys < lowestSystolic!)) {
          lowestSystolic = sys;
          lowestSystolicTime = v.timestamp;
          lowestSystolicBy = who;
        }
      }
      if (v.spo2 != null) {
        if (lowestSpo2 == null || v.spo2! < lowestSpo2!) {
          lowestSpo2 = v.spo2!;
          lowestSpo2Time = v.timestamp;
          lowestSpo2By = who;
          if (v.oxygenSource != null) {
            lowestSpo2Context = v.oxygenFlowRate != null
                ? '${v.oxygenSource} ${v.oxygenFlowRate!.toStringAsFixed(0)} L/min'
                : v.oxygenSource;
          }
        }
      }
      if (v.heartRate != null) {
        if (highestHr == null || v.heartRate! > highestHr!) {
          highestHr = v.heartRate!;
          highestHrTime = v.timestamp;
          highestHrBy = who;
        }
      }
      if (v.respiratoryRate != null) {
        if (highestRr == null || v.respiratoryRate! > highestRr!) {
          highestRr = v.respiratoryRate!;
          highestRrTime = v.timestamp;
          highestRrBy = who;
        }
      }
      if (v.bloodGlucoseLevel != null) {
        final ctx = v.bloodGlucoseContext?.displayName;
        if (highestGlucose == null || v.bloodGlucoseLevel! > highestGlucose!) {
          highestGlucose = v.bloodGlucoseLevel!;
          highestGlucoseTime = v.timestamp;
          highestGlucoseContext = ctx;
          highestGlucoseBy = who;
        }
        if (lowestGlucose == null || v.bloodGlucoseLevel! < lowestGlucose!) {
          lowestGlucose = v.bloodGlucoseLevel!;
          lowestGlucoseTime = v.timestamp;
          lowestGlucoseContext = ctx;
          lowestGlucoseBy = who;
        }
      }
    }

    void addVital(String label, String value, String unit, DateTime? time,
        ClinicalThreshold threshold, String? ctx, String? by) {
      if (time == null) return;
      final numeric = double.tryParse(value.replaceAll(RegExp(r'[^0-9.]'), ''));
      results.add(_QuickLookItem(
        label: label,
        displayValue: value,
        unit: unit,
        timestamp: time,
        status: numeric != null ? threshold.interpret(numeric) : ClinicalValueStatus.unknown,
        contextNote: ctx,
        recordedBy: by,
      ));
    }

    if (highestTemp != null) {
      addVital('Highest Temp', highestTemp!.toStringAsFixed(1), '°C',
          highestTempTime, ClinicalThresholds.temperatureC, null, highestTempBy);
    }
    if (lowestSystolic != null) {
      addVital('Lowest Systolic BP', lowestSystolic!.toInt().toString(), 'mmHg',
          lowestSystolicTime, ClinicalThresholds.systolicBp, null, lowestSystolicBy);
    }
    if (lowestSpo2 != null) {
      addVital('Lowest SpO₂', lowestSpo2!.toString(), '%',
          lowestSpo2Time, ClinicalThresholds.spo2, lowestSpo2Context, lowestSpo2By);
    }
    if (highestHr != null) {
      addVital('Highest Heart Rate', highestHr!.toString(), 'bpm',
          highestHrTime, ClinicalThresholds.heartRate, null, highestHrBy);
    }
    if (highestRr != null) {
      addVital('Highest Resp. Rate', highestRr!.toString(), '/min',
          highestRrTime, ClinicalThresholds.respiratoryRate, null, highestRrBy);
    }
    if (highestGlucose != null) {
      addVital('Highest Glucose', highestGlucose!.toStringAsFixed(0), 'mg/dL',
          highestGlucoseTime, ClinicalThresholds.bloodGlucoseMgDl,
          highestGlucoseContext, highestGlucoseBy);
    }
    if (lowestGlucose != null && highestGlucose != lowestGlucose) {
      addVital('Lowest Glucose', lowestGlucose!.toStringAsFixed(0), 'mg/dL',
          lowestGlucoseTime, ClinicalThresholds.bloodGlucoseMgDl,
          lowestGlucoseContext, lowestGlucoseBy);
    }

    // ------ Anthropometrics ------
    if (anthropometrics.isNotEmpty) {
      final sorted = anthropometrics.toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final latest = sorted.first;

      if (latest.weight != null) {
        results.add(_QuickLookItem(
          label: 'Most Recent Weight',
          displayValue: latest.weight!.toStringAsFixed(1),
          unit: 'kg',
          timestamp: latest.timestamp,
          status: ClinicalValueStatus.unknown,
          recordedBy: (latest.recordedById != null || latest.recordedBy != null)
              ? authCtrl.getUserName(latest.recordedById ?? latest.recordedBy)
              : null,
        ));
      }
      if (latest.height != null) {
        results.add(_QuickLookItem(
          label: 'Most Recent Height',
          displayValue: latest.height!.toStringAsFixed(0),
          unit: 'cm',
          timestamp: latest.timestamp,
          status: ClinicalValueStatus.unknown,
          recordedBy: (latest.recordedById != null || latest.recordedBy != null)
              ? authCtrl.getUserName(latest.recordedById ?? latest.recordedBy)
              : null,
        ));
      }
    }

    // ------ Fluid balance (last 24 h) ------
    final now = DateTime.now();
    final cutoff24h = now.subtract(const Duration(hours: 24));
    final records24h = fluidRecords
        .where((r) => r.timestamp.isAfter(cutoff24h) && r.status == FluidRecordStatus.active)
        .toList();

    if (records24h.isNotEmpty) {
      double totalIn = 0;
      double totalOut = 0;
      for (final r in records24h) {
        if (r.direction == FluidDirection.input) {
          totalIn += r.volume;
        } else {
          totalOut += r.volume;
        }
      }
      final net = totalIn - totalOut;
      final sign = net >= 0 ? '+' : '';
      results.add(_QuickLookItem(
        label: 'Fluid Balance (24 h)',
        displayValue: '$sign${net.toStringAsFixed(0)}',
        unit: 'mL',
        timestamp: records24h.first.timestamp,
        status: ClinicalValueStatus.unknown,
        contextNote: 'In ${totalIn.toStringAsFixed(0)} · Out ${totalOut.toStringAsFixed(0)}',
      ));
    }

    return results;
  }

  Color _statusColor(ClinicalValueStatus status) {
    switch (status) {
      case ClinicalValueStatus.criticalHigh:
      case ClinicalValueStatus.criticalLow:
        return const Color(0xFFEF4444);
      case ClinicalValueStatus.high:
        return const Color(0xFFF59E0B);
      case ClinicalValueStatus.low:
        return const Color(0xFF3B82F6);
      case ClinicalValueStatus.normal:
        return const Color(0xFF10B981);
      case ClinicalValueStatus.unknown:
        return const Color(0xFF64748B);
    }
  }
}

// ---------------------------------------------------------------------------
// Data class
// ---------------------------------------------------------------------------

class _QuickLookItem {
  final String label;
  final String displayValue;
  final String unit;
  final DateTime timestamp;
  final ClinicalValueStatus status;
  final String? contextNote;
  final String? recordedBy;

  const _QuickLookItem({
    required this.label,
    required this.displayValue,
    required this.unit,
    required this.timestamp,
    required this.status,
    this.contextNote,
    this.recordedBy,
  });
}
