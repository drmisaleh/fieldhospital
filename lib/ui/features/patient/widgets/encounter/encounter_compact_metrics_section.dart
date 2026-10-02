import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/routes/app_links.dart';
import '../../../../../app/theme/app_theme.dart' show AppDimensions;
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/anthropometric_measurement.dart';
import '../../../../widgets/vitals_trend_chart.dart';
import '../../../../widgets/anthropometric_trend_chart.dart';
import '../../../../widgets/edit_anthropometrics_dialog.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import '../../../../widgets/edit_allergies_dialog.dart';
import '../triage_audit_timeline.dart';

/// The earlier, denser presentation of the same measurements that
/// [EncounterVitalsAnthropometricsSection] now shows on the overview: a row of
/// chips per reading, with a trend chart that folds out underneath.
///
/// Nothing on the chart reaches these today. They are kept because the chip
/// row still reads better than the grid on a narrow screen, and because the
/// fold-out trend chart has no equivalent in the current section.

/// Vitals as a row of chips, with an expandable trend chart.
class EncounterCompactVitalsSection extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final bool isTabChild;

  const EncounterCompactVitalsSection({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    this.isTabChild = false,
  });

  @override
  State<EncounterCompactVitalsSection> createState() =>
      _EncounterCompactVitalsSectionState();
}

class _EncounterCompactVitalsSectionState
    extends State<EncounterCompactVitalsSection> {
  final RxBool showTrendChart = false.obs;

  Patient get patient => widget.patient;
  ClinicalService get encounter => widget.encounter;
  bool get canEdit => widget.canEdit;
  bool get isTabChild => widget.isTabChild;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vitals = PatientScope.sessionOrFocused(context).selectedEncounterVitals;
    final VitalEntry? newestVital = vitals.isNotEmpty ? vitals.first : null;

    final String bp = newestVital?.bloodPressure ?? 'N/A';
    final String hr = newestVital?.heartRate != null
        ? '${newestVital!.heartRate} bpm'
        : 'N/A';
    final String temp = newestVital?.temperature != null
        ? '${newestVital!.temperature}°C'
        : 'N/A';
    final String spo2 = newestVital?.spo2 != null
        ? '${newestVital!.spo2}%'
        : 'N/A';
    final String rr = newestVital?.respiratoryRate != null
        ? '${newestVital!.respiratoryRate}/min'
        : 'N/A';
    final String? bg = newestVital?.bloodGlucoseLevel != null
        ? '${newestVital!.bloodGlucoseLevel} mg/dL'
        : null;
    final String? avpu = newestVital?.consciousLevel != null
        ? 'AVPU (${newestVital!.consciousLevel!.toUpperCase()})'
        : null;
    final String? capRefill = newestVital?.capillaryRefill != null
        ? 'CR ${newestVital!.capillaryRefill}'
        : null;
    final String? respDistress =
        newestVital?.respiratoryDistress != null &&
            newestVital!.respiratoryDistress != 'none'
        ? '${newestVital.respiratoryDistress?.capitalizeFirst}'
        : null;

    final DateTime? lastTime = newestVital?.timestamp;

    final lastRecordedStr = lastTime != null
        ? DateFormat('MMM dd • HH:mm').format(lastTime)
        : null;

    return GestureDetector(
      onTap: () {
        context.go(
          AppLinks.encounterVitals(encounter.id),
          extra: {
            'patient': patient,
            'encounter': encounter,
            'existingVital': newestVital,
          },
        );
      },
      child: Container(
        width: double.infinity,
        padding: isTabChild ? EdgeInsets.zero : const EdgeInsets.all(16),
        decoration: isTabChild
            ? null
            : BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row spanning full width
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFFEF4444,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          LucideIcons.activity,
                          size: 16,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Latest Vital Signs',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                      if (lastRecordedStr != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Recorded $lastRecordedStr',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // Action Buttons (Trend Chart + Record)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (vitals.isNotEmpty)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                          icon: Icon(
                            showTrendChart.value
                                ? LucideIcons.chevronUp
                                : LucideIcons.lineChart,
                            size: 14,
                          ),
                          label: Text(
                            showTrendChart.value ? 'Hide Chart' : 'Trend Chart',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () => showTrendChart.toggle(),
                        ),
                      if (canEdit) ...[
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFEF4444),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(LucideIcons.plus, size: 13),
                          label: const Text(
                            'Record',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () {
                            context.go(
                              AppLinks.encounterVitals(encounter.id),
                              extra: {
                                'patient': patient,
                                'encounter': encounter,
                                'existingVital': null,
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Compact Mini-Vital Chips (Full-Width Responsive Grid)
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                int cols = 2;
                if (width > 600) {
                  cols = 6;
                } else if (width > 420) {
                  cols = 3;
                } else if (width > 280) {
                  cols = 2;
                }

                final itemWidth = (width - (cols - 1) * 8) / cols;
                // Rows are 52px at 100%; they grow with the text.
                final childAspectRatio = (itemWidth / 52).clamp(1.2, 4.0) /
                    AppDimensions.textFactor(context);

                return GridView.count(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 0),
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: cols,
                  childAspectRatio: childAspectRatio,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  children: [
                    if (encounter.type == ServiceType.er &&
                        encounter.triageLevel != null)
                      _buildMiniVitalChip(
                        context,
                        encounter.triageLevel!.icon,
                        'Triage',
                        encounter.triageLevel!.shortName,
                        encounter.triageLevel!.color,
                      ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.heartPulse,
                      'BP',
                      bp,
                      const Color(0xFFEF4444),
                    ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.activity,
                      'HR',
                      hr,
                      const Color(0xFFF59E0B),
                    ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.thermometer,
                      'TEMP',
                      temp,
                      const Color(0xFF3B82F6),
                    ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.percent,
                      'SpO2',
                      spo2,
                      const Color(0xFF06B6D4),
                    ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.wind,
                      'RR',
                      rr,
                      const Color(0xFF8B5CF6),
                    ),
                    if (bg != null)
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.droplets,
                        'GLUCOSE',
                        bg,
                        const Color(0xFF10B981),
                      ),
                    if (avpu != null)
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.brain,
                        'AVPU',
                        avpu,
                        const Color(0xFF8B5CF6),
                      ),
                    if (capRefill != null)
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.timer,
                        'REFILL',
                        capRefill,
                        const Color(0xFF0D9488),
                      ),
                    if (respDistress != null)
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.stethoscope,
                        'DISTRESS',
                        respDistress,
                        const Color(0xFFF97316),
                      ),
                  ],
                );
              },
            ),

            // Expandable Vitals Trend Chart
            if (showTrendChart.value && vitals.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Column(
                  children: [
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    VitalsTrendChart(vitals: vitals),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Growth and nutrition as a row of chips, with an expandable trend chart.
class EncounterCompactAnthropometricsSection extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;
  final bool isTabChild;

  const EncounterCompactAnthropometricsSection({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
    this.isTabChild = false,
  });

  @override
  State<EncounterCompactAnthropometricsSection> createState() =>
      _EncounterCompactAnthropometricsSectionState();
}

class _EncounterCompactAnthropometricsSectionState
    extends State<EncounterCompactAnthropometricsSection> {
  final RxBool showAnthropometricChart = false.obs;

  Patient get patient => widget.patient;
  ClinicalService get encounter => widget.encounter;
  bool get canEdit => widget.canEdit;
  PatientController get patientCtrl => widget.patientCtrl;
  bool get isTabChild => widget.isTabChild;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final AnthropometricMeasurement? newest =
        PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics.firstWhereOrNull(
          (a) => a.patientId == patient.id,
        ) ??
        patientCtrl.allAnthropometrics.firstWhereOrNull(
          (a) => a.patientId == patient.id,
        );

    final String weight = newest?.weight != null
        ? '${newest!.weight!.toStringAsFixed(1)} kg'
        : 'N/A';
    final String height = newest?.height != null
        ? '${newest!.height!.toStringAsFixed(1)} cm'
        : 'N/A';
    final String bmi = newest?.bmi != null
        ? '${newest!.bmi!.toStringAsFixed(1)} kg/m²'
        : 'N/A';
    final String muac = newest?.muac != null
        ? '${newest!.muac!.toStringAsFixed(1)} cm'
        : 'N/A';

    final String? lastRecordedStr = newest != null
        ? DateFormat('MMM dd • HH:mm').format(newest.timestamp)
        : null;

    return GestureDetector(
      onTap: () {
        context.go(
          AppLinks.encounterAnthropometrics(encounter.id),
          extra: {
            'patient': patient,
            'encounter': encounter,
            'existingAnthropometric': newest,
          },
        );
      },
      child: Container(
        width: double.infinity,
        padding: isTabChild ? EdgeInsets.zero : const EdgeInsets.all(16),
        decoration: isTabChild
            ? null
            : BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0D9488,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          LucideIcons.scale,
                          size: 16,
                          color: Color(0xFF0D9488),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Latest Anthropometrics',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D9488),
                        ),
                      ),
                      if (lastRecordedStr != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Recorded $lastRecordedStr',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // Actions (History + Trend Chart + Record)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(LucideIcons.history, size: 16),
                        tooltip: 'View Full Anthropometrics History',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          context.go(
                            AppLinks.encounterAnthropometrics(encounter.id),
                            extra: {'patient': patient, 'encounter': encounter},
                          );
                        },
                      ),
                      if (PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics.isNotEmpty)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                          icon: Icon(
                            showAnthropometricChart.value
                                ? LucideIcons.chevronUp
                                : LucideIcons.lineChart,
                            size: 14,
                          ),
                          label: Text(
                            showAnthropometricChart.value
                                ? 'Hide Chart'
                                : 'Trend Chart',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () => showAnthropometricChart.toggle(),
                        ),
                      if (canEdit) ...[
                        const SizedBox(width: 4),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(LucideIcons.plus, size: 13),
                          label: const Text(
                            'Record',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () {
                            context.go(
                              AppLinks.encounterAnthropometrics(encounter.id),
                              extra: {
                                'patient': patient,
                                'encounter': encounter,
                                'existingAnthropometric': null,
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (newest == null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  children: [
                    const Icon(LucideIcons.scale, size: 28, color: Colors.grey),
                    const SizedBox(height: 6),
                    Text(
                      'No anthropometrics logged for this patient yet.',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                    if (canEdit) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0D9488),
                          side: const BorderSide(color: Color(0xFF0D9488)),
                        ),
                        icon: const Icon(LucideIcons.plus, size: 14),
                        label: const Text(
                          'Log Anthropometrics',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: () {
                          context.go(
                            AppLinks.encounterAnthropometrics(encounter.id),
                            extra: {'patient': patient, 'encounter': encounter},
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ] else ...[
              // Compact Metric Chips
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  int cols = 2;
                  if (width > 600) {
                    cols = 4;
                  } else if (width > 420) {
                    cols = 3;
                  } else if (width > 280) {
                    cols = 2;
                  }

                  final itemWidth = (width - (cols - 1) * 8) / cols;
                  // Rows are 52px at 100%; they grow with the text.
                final childAspectRatio = (itemWidth / 52).clamp(1.2, 4.0) /
                    AppDimensions.textFactor(context);

                  return GridView.count(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(top: 0),
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: cols,
                    childAspectRatio: childAspectRatio,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    children: [
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.weight,
                        'WEIGHT',
                        weight,
                        const Color(0xFF3B82F6),
                      ),
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.ruler,
                        'HEIGHT',
                        height,
                        const Color(0xFF8B5CF6),
                      ),
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.activity,
                        'BMI',
                        bmi,
                        getBmiColor(newest.bmiCategory),
                      ),
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.heartPulse,
                        'MUAC',
                        muac,
                        getMuacColor(newest.muacCategory),
                      ),
                    ],
                  );
                },
              ),

              // Additional details row if present
              if (newest.bmiCategory != null ||
                  newest.muacCategory != null ||
                  (newest.notes != null && newest.notes!.isNotEmpty)) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (newest.bmiCategory != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: getBmiColor(
                            newest.bmiCategory,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: getBmiColor(
                              newest.bmiCategory,
                            ).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          'BMI Status: ${newest.bmiCategory}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: getBmiColor(newest.bmiCategory),
                          ),
                        ),
                      ),
                    if (newest.muacCategory != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: getMuacColor(
                            newest.muacCategory,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: getMuacColor(
                              newest.muacCategory,
                            ).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          'MUAC: ${newest.muacCategory}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: getMuacColor(newest.muacCategory),
                          ),
                        ),
                      ),
                  ],
                ),
                if (newest.notes != null && newest.notes!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Notes: ${newest.notes}',
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                ],
              ],

              // Expandable Anthropometrics Trend Chart
              if (showAnthropometricChart.value &&
                  PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Column(
                    children: [
                      const Divider(height: 1),
                      const SizedBox(height: 12),
                      AnthropometricTrendChart(
                        measurements:
                            PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics,
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

Widget _buildMiniVitalChip(
  BuildContext context,
  IconData icon,
  String label,
  String value,
  Color color,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: color.withValues(alpha: isDark ? 0.08 : 0.05),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: 0.25)),
    ),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 12),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: color,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}


Widget buildEncounterOverviewMetricsGrid(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
) {
  final patientCtrl = Get.find<PatientController>();
  final ward = patientCtrl.wards.firstWhereOrNull(
    (w) => encounter.isOnWard(w),
  );
  final wardCode = ward?.code ?? encounter.wardNumber;
  final wardDisplay = wardCode != null
      ? '$wardCode (Bed ${encounter.bedNumber ?? "N/A"})'
      : 'N/A';

  final admissionDateStr = encounter.admissionDateTime != null
      ? DateFormat(
          'MMM dd, yyyy • HH:mm',
        ).format(encounter.admissionDateTime!)
      : null;

  final logDateStr = DateFormat(
    'MMM dd, yyyy • HH:mm',
  ).format(encounter.timestamp);

  return LayoutBuilder(
    builder: (context, constraints) {
      final isWide = constraints.maxWidth > 600;
      final count = isWide ? 4 : 2;

      return GridView.count(
        shrinkWrap: true,
        padding: const EdgeInsets.only(top: 0),
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: count,
        childAspectRatio:
            (isWide ? 2.2 : 2.0) / AppDimensions.textFactor(context),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        children: [
          _buildMetricTile(
            context,
            icon: LucideIcons.calendar,
            title: encounter.admissionDateTime != null
                ? 'Admission Date'
                : 'Log Date',
            value: admissionDateStr ?? logDateStr,
            color: const Color(0xFF3B82F6),
          ),
          _buildMetricTile(
            context,
            icon: patient.hasKnownAllergies
                ? LucideIcons.shieldAlert
                : LucideIcons.shield,
            title: 'Allergies',
            value: patient.allergiesDisplay,
            color: patient.hasKnownAllergies
                ? const Color(0xFFEF4444)
                : Colors.grey,
            onTap: () => showEditAllergiesDialog(
              context,
              patient,
              encounter: encounter,
            ),
          ),
          if (encounter.type == ServiceType.er)
            _buildMetricTile(
              context,
              icon: encounter.triageLevel?.icon ?? LucideIcons.activity,
              title: 'Triage (Audit Log)',
              value: encounter.triageLevel?.shortName ?? 'Not Triaged',
              color: encounter.triageLevel?.color ?? const Color(0xFFEF4444),
              onTap: () => showTriageAuditHistorySheet(
                context,
                encounterId: encounter.id,
                encounter: encounter,
                casualtyTag: encounter.casualtyTag,
                patientName: patient.name,
              ),
            )
          else
            _buildMetricTile(
              context,
              icon:
                  (encounter.clinicName != null &&
                      encounter.clinicName!.isNotEmpty)
                  ? LucideIcons.stethoscope
                  : LucideIcons.building,
              title:
                  (encounter.clinicName != null &&
                      encounter.clinicName!.isNotEmpty)
                  ? 'Outpatient Clinic'
                  : 'Allocated Location',
              value:
                  (encounter.clinicName != null &&
                      encounter.clinicName!.isNotEmpty)
                  ? encounter.clinicName!
                  : wardDisplay,
              color: const Color(0xFF0D9488),
            ),
          _buildMetricTile(
            context,
            icon: LucideIcons.userCheck,
            title: 'Created By',
            value: Get.isRegistered<AuthController>()
                ? Get.find<AuthController>().getUserName(encounter.createdBy)
                : (encounter.createdBy ?? 'N/A'),
            color: const Color(0xFF8B5CF6),
          ),
        ],
      );
    },
  );
}

Widget _buildMetricTile(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String value,
  required Color color,
  VoidCallback? onTap,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  final tileWidget = Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Text(
                    title,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: 4),
                    Icon(
                      LucideIcons.pencil,
                      size: 10,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                value,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 1,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  if (onTap != null) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: tileWidget,
      ),
    );
  }
  return tileWidget;
}
