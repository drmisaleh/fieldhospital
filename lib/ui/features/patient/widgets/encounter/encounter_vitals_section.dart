import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/anthropometric_measurement.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../../../../app/routes/app_links.dart';
import '../../controllers/patient_controller.dart';

/// The two measurement panels the overview leads with, behind one pair of
/// tabs: the last set of vitals, and growth and nutrition.
///
/// They share a card because a clinician reads them together - a pulse means
/// something different at 8kg than at 80kg - and because only one of the two
/// needs the space at a time.
class EncounterVitalsAnthropometricsSection extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;

  const EncounterVitalsAnthropometricsSection({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DefaultTabController(
      length: 2,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Segmented Header Toolbar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
              ),
              child: TabBar(
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: const Color(0xFF059669),
                  borderRadius: BorderRadius.circular(20),
                ),
                labelColor: Colors.white,
                unselectedLabelColor: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
                dividerColor: Colors.transparent,
                tabs: const [
                  Tab(
                    height: 32,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.activity, size: 14),
                        SizedBox(width: 6),
                        Text('Vital Signs'),
                      ],
                    ),
                  ),
                  Tab(
                    height: 32,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.scale, size: 14),
                        SizedBox(width: 6),
                        Text('Growth & Body'),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // TabBar View Body (Sleek ~210px Height)
            SizedBox(
              height: 215,
              child: TabBarView(
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  // Tab 1: Minimal Vital Signs Grid
                  _buildMinimalVitalsGrid(
                    context,
                    patient,
                    encounter,
                    canEdit,
                    patientCtrl,
                    isDark,
                  ),

                  // Tab 2: Minimal Anthropometrics Grid
                  _buildMinimalAnthropometricsGrid(
                    context,
                    patient,
                    encounter,
                    canEdit,
                    patientCtrl,
                    isDark,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _buildMinimalVitalsGrid(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  bool canEdit,
  PatientController patientCtrl,
  bool isDark,
) {
  final vitals = PatientScope.sessionOrFocused(context).selectedEncounterVitals;
  final VitalEntry? newest = vitals.isNotEmpty ? vitals.first : null;

  final String bp = newest?.bloodPressure ?? 'N/A';
  final String hr = newest?.heartRate != null
      ? '${newest!.heartRate} bpm'
      : 'N/A';
  final String temp = newest?.temperature != null
      ? '${newest!.temperature}°C'
      : 'N/A';
  final String spo2 = newest?.spo2 != null ? '${newest!.spo2}%' : 'N/A';
  final String rr = newest?.respiratoryRate != null
      ? '${newest!.respiratoryRate}/min'
      : 'N/A';
  final String? bg = newest?.bloodGlucoseLevel != null
      ? '${newest!.bloodGlucoseLevel} mg/dL'
      : null;

  final lastRecordedStr = newest?.timestamp != null
      ? DateFormat('MMM dd • HH:mm').format(newest!.timestamp)
      : null;

  void navigateToVitalForm() {
    context.go(
      AppLinks.encounterVitals(encounter.id),
      extra: {
        'patient': patient,
        'encounter': encounter,
        'existingVital': newest,
      },
    );
  }

  return Padding(
    padding: const EdgeInsets.all(10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              lastRecordedStr != null
                  ? 'Recorded: $lastRecordedStr'
                  : 'No Vitals Recorded',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
              ),
            ),
            Row(
              children: [
                InkWell(
                  onTap: navigateToVitalForm,
                  child: const Row(
                    children: [
                      Text(
                        'Full View',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF059669),
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(
                        LucideIcons.arrowUpRight,
                        size: 12,
                        color: Color(0xFF059669),
                      ),
                    ],
                  ),
                ),
                if (canEdit) ...[
                  const SizedBox(width: 10),
                  InkWell(
                    onTap: navigateToVitalForm,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            LucideIcons.plus,
                            size: 10,
                            color: Colors.white,
                          ),
                          SizedBox(width: 2),
                          Text(
                            'Record',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final String sixthLabel = bg != null
                ? 'Blood Glucose'
                : (newest?.consciousLevel != null
                      ? 'Conscious (AVPU)'
                      : 'Pain Level');
            final String sixthValue = bg != null
                ? bg
                : (newest?.consciousLevel != null
                      ? newest!.consciousLevel!
                      : (newest?.painLevel != null
                            ? '${newest!.painLevel}/10'
                            : 'Normal'));
            final IconData sixthIcon = bg != null
                ? LucideIcons.droplets
                : (newest?.consciousLevel != null
                      ? LucideIcons.brain
                      : LucideIcons.activity);
            final Color sixthColor = bg != null
                ? const Color(0xFFE11D48)
                : (newest?.consciousLevel != null
                      ? const Color(0xFF8B5CF6)
                      : const Color(0xFF6366F1));

            return Expanded(
              child: Column(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildMinimalMetricTile(
                            context: context,
                            label: 'Blood Pressure',
                            value: bp,
                            icon: LucideIcons.activity,
                            color: const Color(0xFFA855F7),
                            isDark: isDark,
                            onTap: navigateToVitalForm,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildMinimalMetricTile(
                            context: context,
                            label: 'Heart Rate',
                            value: hr,
                            icon: LucideIcons.heart,
                            color: const Color(0xFFEF4444),
                            isDark: isDark,
                            onTap: navigateToVitalForm,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildMinimalMetricTile(
                            context: context,
                            label: 'Temperature',
                            value: temp,
                            icon: LucideIcons.thermometer,
                            color: const Color(0xFFF97316),
                            isDark: isDark,
                            onTap: navigateToVitalForm,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildMinimalMetricTile(
                            context: context,
                            label: 'SpO2 Saturation',
                            value: spo2,
                            icon: LucideIcons.percent,
                            color: const Color(0xFF3B82F6),
                            isDark: isDark,
                            onTap: navigateToVitalForm,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildMinimalMetricTile(
                            context: context,
                            label: 'Resp. Rate',
                            value: rr,
                            icon: LucideIcons.wind,
                            color: const Color(0xFF14B8A6),
                            isDark: isDark,
                            onTap: navigateToVitalForm,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildMinimalMetricTile(
                            context: context,
                            label: sixthLabel,
                            value: sixthValue,
                            icon: sixthIcon,
                            color: sixthColor,
                            isDark: isDark,
                            onTap: navigateToVitalForm,
                          ),
                        ),
                      ],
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

Widget _buildMinimalAnthropometricsGrid(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  bool canEdit,
  PatientController patientCtrl,
  bool isDark,
) {
  final measurements = PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics.isNotEmpty
      ? PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics
      : patientCtrl.allAnthropometrics
            .where((a) => a.patientId == patient.id)
            .toList();

  final AnthropometricMeasurement? newest = measurements.isNotEmpty
      ? measurements.first
      : null;

  final String weight = newest?.weight != null
      ? '${newest!.weight!.toStringAsFixed(1)} kg'
      : 'N/A';
  final String height = newest?.height != null
      ? '${newest!.height!.toStringAsFixed(1)} cm'
      : 'N/A';
  final String bmi = newest?.bmi != null
      ? '${newest!.bmi!.toStringAsFixed(1)}'
      : 'N/A';
  final String muac = newest?.muac != null
      ? '${newest!.muac!.toStringAsFixed(1)} cm'
      : 'N/A';

  final lastRecordedStr = newest?.timestamp != null
      ? DateFormat('MMM dd • HH:mm').format(newest!.timestamp)
      : null;

  void navigateToAnthropometricsForm() {
    context.go(
      AppLinks.encounterAnthropometrics(encounter.id),
      extra: {
        'patient': patient,
        'encounter': encounter,
        'existingAnthropometric': newest,
      },
    );
  }

  return Padding(
    padding: const EdgeInsets.all(10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              lastRecordedStr != null
                  ? 'Measured: $lastRecordedStr'
                  : 'No Physical Measurements',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
              ),
            ),
            Row(
              children: [
                InkWell(
                  onTap: navigateToAnthropometricsForm,
                  child: const Row(
                    children: [
                      Text(
                        'Full View',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF059669),
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(
                        LucideIcons.arrowUpRight,
                        size: 12,
                        color: Color(0xFF059669),
                      ),
                    ],
                  ),
                ),
                if (canEdit) ...[
                  const SizedBox(width: 10),
                  InkWell(
                    onTap: navigateToAnthropometricsForm,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF059669),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            LucideIcons.plus,
                            size: 10,
                            color: Colors.white,
                          ),
                          SizedBox(width: 2),
                          Text(
                            'Log',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: _buildMinimalMetricTile(
                        context: context,
                        label: 'Weight',
                        value: weight,
                        icon: LucideIcons.scale,
                        color: const Color(0xFF3B82F6),
                        isDark: isDark,
                        onTap: navigateToAnthropometricsForm,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildMinimalMetricTile(
                        context: context,
                        label: 'Height',
                        value: height,
                        icon: LucideIcons.ruler,
                        color: const Color(0xFF8B5CF6),
                        isDark: isDark,
                        onTap: navigateToAnthropometricsForm,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: _buildMinimalMetricTile(
                        context: context,
                        label: 'Body Mass Index',
                        value: bmi,
                        icon: LucideIcons.activity,
                        color: const Color(0xFF10B981),
                        badgeText: newest?.bmiCategory,
                        badgeColor: _getBmiColor(newest?.bmiCategory),
                        isDark: isDark,
                        onTap: navigateToAnthropometricsForm,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildMinimalMetricTile(
                        context: context,
                        label: 'MUAC',
                        value: muac,
                        icon: LucideIcons.heartPulse,
                        color: const Color(0xFFF59E0B),
                        badgeText: newest?.muacCategory != null
                            ? (newest!.muacCategory!.contains('SAM')
                                  ? 'SAM'
                                  : (newest.muacCategory!.contains('MAM')
                                        ? 'MAM'
                                        : 'Normal'))
                            : null,
                        badgeColor: _getMuacColor(newest?.muacCategory),
                        isDark: isDark,
                        onTap: navigateToAnthropometricsForm,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _buildMinimalMetricTile({
  required BuildContext context,
  required String label,
  required String value,
  required IconData icon,
  required Color color,
  required bool isDark,
  String? badgeText,
  Color? badgeColor,
  VoidCallback? onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        value,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (badgeText != null) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor ?? color,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          badgeText,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Color _getBmiColor(String? category) {
  if (category == null) return Colors.grey;
  if (category == 'Underweight') return Colors.blue;
  if (category == 'Normal weight') return const Color(0xFF10B981);
  if (category == 'Overweight') return Colors.orange;
  return Colors.red;
}

Color _getMuacColor(String? category) {
  if (category == null) return Colors.grey;
  if (category.contains('SAM')) return Colors.red;
  if (category.contains('MAM')) return Colors.orange;
  return const Color(0xFF10B981);
}

