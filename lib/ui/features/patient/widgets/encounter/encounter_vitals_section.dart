import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/anthropometric_measurement.dart';
import '../../../../../data/models/clinical_value_interpretation.dart';
import '../../../../design_system/design_system.dart';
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
                // The labels are Flexible because half a tab strip is
                // narrower than either label wants; a clipped label still names
                // its tab, where an overflowing one shows nothing at all.
                tabs: const [
                  Tab(
                    height: 32,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.activity, size: 14),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Vital Signs',
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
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
                        Flexible(
                          child: Text(
                            'Growth & Body',
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // TabBar View Body. A TabBarView still has to be given a
            // height, but the number is derived from how many rows the tiles
            // reflow into rather than hand-set, so a card narrow enough to need
            // three rows grows one instead of clipping it.
            LayoutBuilder(
              builder: (context, constraints) {
                final vitalsColumns = _metricColumns(constraints.maxWidth, 3);
                final growthColumns = _metricColumns(constraints.maxWidth, 2);
                final vitalsRows = _metricRows(
                  _vitalsMetricCount,
                  vitalsColumns,
                );
                final growthRows = _metricRows(
                  _growthMetricCount,
                  growthColumns,
                );

                return SizedBox(
                  // One box serves both tabs, so it fits whichever wants more.
                  height: _metricBodyHeight(
                    vitalsRows > growthRows ? vitalsRows : growthRows,
                  ),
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
                        vitalsColumns,
                      ),

                      // Tab 2: Minimal Anthropometrics Grid
                      _buildMinimalAnthropometricsGrid(
                        context,
                        patient,
                        encounter,
                        canEdit,
                        patientCtrl,
                        isDark,
                        growthColumns,
                      ),
                    ],
                  ),
                );
              },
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
  int columns,
) {
  final session = PatientScope.sessionOrFocused(context);
  // An Obx: the vitals arrive after the overview is first drawn, and nothing
  // else rebuilds this card when they do. Without it a fresh chart said "No
  // Vitals Recorded" until the clinician happened to switch tabs.
  return Obx(() {
    final vitals = session.selectedEncounterVitals.toList();
    final loaded = session.vitalsLoadedFor(encounter.id);
    final VitalEntry? newest = vitals.isNotEmpty ? vitals.first : null;
    // Generic adult ranges (ClinicalThresholds): a child's normal pulse would
    // read as high, so a child's values are shown unflagged.
    final flags = newest != null && patient.age >= 16
        ? vitalFlags(newest)
        : const <String, ClinicalValueStatus>{};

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
              // The heading gives way first: the actions beside it are the
              // part of this row a clinician has to be able to reach.
              Flexible(
                child: Text(
                  lastRecordedStr != null
                      ? 'Recorded: $lastRecordedStr · ${vitalsAge(newest!.timestamp)}'
                      : (loaded ? 'No Vitals Recorded' : 'Loading vitals…'),
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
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
                              : 'N/A'));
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

              return _buildMetricGrid(columns, [
                _buildMinimalMetricTile(
                  context: context,
                  label: 'Blood Pressure',
                  badgeText: _flagText(flags['bp']),
                  badgeColor: _flagColor(context, flags['bp']),
                  value: bp,
                  icon: LucideIcons.activity,
                  color: const Color(0xFFA855F7),
                  isDark: isDark,
                  onTap: navigateToVitalForm,
                ),
                _buildMinimalMetricTile(
                  context: context,
                  label: 'Heart Rate',
                  badgeText: _flagText(flags['hr']),
                  badgeColor: _flagColor(context, flags['hr']),
                  value: hr,
                  icon: LucideIcons.heart,
                  color: const Color(0xFFEF4444),
                  isDark: isDark,
                  onTap: navigateToVitalForm,
                ),
                _buildMinimalMetricTile(
                  context: context,
                  label: 'Temperature',
                  badgeText: _flagText(flags['temp']),
                  badgeColor: _flagColor(context, flags['temp']),
                  value: temp,
                  icon: LucideIcons.thermometer,
                  color: const Color(0xFFF97316),
                  isDark: isDark,
                  onTap: navigateToVitalForm,
                ),
                _buildMinimalMetricTile(
                  context: context,
                  label: 'SpO2 Saturation',
                  badgeText: _flagText(flags['spo2']),
                  badgeColor: _flagColor(context, flags['spo2']),
                  value: spo2,
                  icon: LucideIcons.percent,
                  color: const Color(0xFF3B82F6),
                  isDark: isDark,
                  onTap: navigateToVitalForm,
                ),
                _buildMinimalMetricTile(
                  context: context,
                  label: 'Resp. Rate',
                  badgeText: _flagText(flags['rr']),
                  badgeColor: _flagColor(context, flags['rr']),
                  value: rr,
                  icon: LucideIcons.wind,
                  color: const Color(0xFF14B8A6),
                  isDark: isDark,
                  onTap: navigateToVitalForm,
                ),
                _buildMinimalMetricTile(
                  context: context,
                  label: sixthLabel,
                  value: sixthValue,
                  badgeText: bg != null ? _flagText(flags['bg']) : null,
                  badgeColor: bg != null
                      ? _flagColor(context, flags['bg'])
                      : null,
                  icon: sixthIcon,
                  color: sixthColor,
                  isDark: isDark,
                  onTap: navigateToVitalForm,
                ),
              ]);
            },
          ),
        ],
      ),
    );
  });
}

/// How each of [entry]'s vitals reads against the generic adult ranges,
/// keyed bp / hr / temp / spo2 / rr / bg. A value with no range is left out.
Map<String, ClinicalValueStatus> vitalFlags(VitalEntry entry) {
  final out = <String, ClinicalValueStatus>{};
  ClinicalValueStatus worse(ClinicalValueStatus a, ClinicalValueStatus b) =>
      b.isCritical || (b.isAbnormal && !a.isAbnormal) ? b : a;
  for (final v in VitalEntryInterpreter.interpret(entry)) {
    final key = switch (v.label) {
      'Systolic BP' || 'Diastolic BP' => 'bp',
      'Heart Rate' => 'hr',
      'Temperature' => 'temp',
      'SpO2' || 'SpO₂' => 'spo2',
      'Resp. Rate' => 'rr',
      'Blood Glucose' => 'bg',
      _ => null,
    };
    if (key == null || v.status == ClinicalValueStatus.unknown) continue;
    final seen = out[key];
    out[key] = seen == null ? v.status : worse(seen, v.status);
  }
  return out;
}

/// How long ago [at] was, for the age of a set of vitals.
String vitalsAge(DateTime at, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(at);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 48) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

String? _flagText(ClinicalValueStatus? status) =>
    status != null && status.isAbnormal ? status.label : null;

Color? _flagColor(BuildContext context, ClinicalValueStatus? status) {
  if (status == null || !status.isAbnormal) return null;
  return status.isCritical
      ? context.colors.dangerStrong
      : context.colors.warningStrong;
}

Widget _buildMinimalAnthropometricsGrid(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  bool canEdit,
  PatientController patientCtrl,
  bool isDark,
  int columns,
) {
  // An Obx for the same reason as the vitals grid: the measurements
  // arrive after the overview is first drawn.
  return Obx(() {
    final measurements =
        PatientScope.sessionOrFocused(
          context,
        ).selectedPatientAnthropometrics.isNotEmpty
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
              // The heading gives way first: the actions beside it are the
              // part of this row a clinician has to be able to reach.
              Flexible(
                child: Text(
                  lastRecordedStr != null
                      ? 'Measured: $lastRecordedStr'
                      : 'No Physical Measurements',
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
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
          _buildMetricGrid(columns, [
            _buildMinimalMetricTile(
              context: context,
              label: 'Weight',
              value: weight,
              icon: LucideIcons.scale,
              color: const Color(0xFF3B82F6),
              isDark: isDark,
              onTap: navigateToAnthropometricsForm,
            ),
            _buildMinimalMetricTile(
              context: context,
              label: 'Height',
              value: height,
              icon: LucideIcons.ruler,
              color: const Color(0xFF8B5CF6),
              isDark: isDark,
              onTap: navigateToAnthropometricsForm,
            ),
            _buildMinimalMetricTile(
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
            _buildMinimalMetricTile(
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
          ]),
        ],
      ),
    );
  });
}

/// How many tiles each grid holds. The body's height is worked out before
/// either grid is built, so the counts live where both can see them.
const int _vitalsMetricCount = 6;
const int _growthMetricCount = 4;

/// Below this a tile's label is squeezed past reading, so the grid drops a
/// column rather than keep holding the same number across.
const double _minMetricTileWidth = 150;
const double _metricTileGap = 6;

/// The padding and heading the grid sits under, both fixed in the grids below.
const double _metricGridPadding = 10;
const double _metricHeaderHeight = 20;
const double _metricHeaderGap = 8;

/// The widest grid [width] has room for, counting down from the [wideColumns]
/// the design asks for at full width.
int _metricColumns(double width, int wideColumns) {
  var columns = wideColumns;
  while (columns > 1) {
    final available =
        width - _metricGridPadding * 2 - _metricTileGap * (columns - 1);
    if (available / columns >= _minMetricTileWidth) break;
    columns--;
  }
  return columns;
}

int _metricRows(int tiles, int columns) => (tiles + columns - 1) ~/ columns;

/// The height a body of [rows] tile rows needs.
///
/// Two rows come out at exactly the 215px this card was hand-set to, so the
/// full-width card is unchanged. More rows than that only happen once the card
/// is too narrow to hold its tiles across, where a shorter tile reads better
/// than a stretched one anyway.
double _metricBodyHeight(int rows) {
  final rowHeight = rows <= 2 ? 80.5 : 52.0;
  return _metricGridPadding * 2 +
      _metricHeaderHeight +
      _metricHeaderGap +
      rows * rowHeight +
      (rows - 1) * _metricTileGap;
}

/// Lays [tiles] out [columns] across, in rows that share the height going
/// spare.
///
/// A short last row is padded with empty slots so its tiles keep the width of
/// the tiles above them instead of stretching to fill the row.
Widget _buildMetricGrid(int columns, List<Widget> tiles) {
  final rows = <Widget>[];
  for (var i = 0; i < tiles.length; i += columns) {
    final end = i + columns;
    final slice = tiles.sublist(i, end > tiles.length ? tiles.length : end);
    rows.add(
      Expanded(
        child: Row(
          children: [
            for (var c = 0; c < columns; c++) ...[
              if (c > 0) const SizedBox(width: _metricTileGap),
              Expanded(
                child: c < slice.length ? slice[c] : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  return Expanded(
    child: Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: _metricTileGap),
          rows[r],
        ],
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
