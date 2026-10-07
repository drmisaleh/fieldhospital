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
import '../profile/patient_measurements_card.dart';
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
    final colors = context.colors;
    final tabHeight = AppDimensions.forText(
      context,
      32,
      fontSize: AppTypography.label.fontSize!,
    );

    return DefaultTabController(
      length: 2,
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Segmented Header Toolbar
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smPlus,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.inset,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.card),
                ),
                border: Border(bottom: BorderSide(color: colors.border)),
              ),
              child: TabBar(
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: colors.successStrong,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppRadius.pill),
                  ),
                ),
                labelColor: colors.onAccent,
                unselectedLabelColor: colors.textMuted,
                labelStyle: AppTypography.label.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                dividerColor: Colors.transparent,
                // The labels are Flexible because half a tab strip is
                // narrower than either label wants; a clipped label still names
                // its tab, where an overflowing one shows nothing at all.
                tabs: [
                  Tab(
                    height: tabHeight,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.activity, size: AppDimensions.iconXs),
                        SizedBox(width: AppSpacing.xsPlus),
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
                    height: tabHeight,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.scale, size: AppDimensions.iconXs),
                        SizedBox(width: AppSpacing.xsPlus),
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
            // three rows grows one instead of clipping it. Large text counts
            // as a narrower card (fewer columns), and the rows grow with it.
            LayoutBuilder(
              builder: (context, constraints) {
                final textWidth =
                    constraints.maxWidth / AppDimensions.textFactor(context);
                final vitalsColumns = _metricColumns(textWidth, 3);
                final growthColumns = _metricColumns(textWidth, 2);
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
                    context,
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
                        vitalsColumns,
                      ),

                      // Tab 2: Minimal Anthropometrics Grid
                      _buildMinimalAnthropometricsGrid(
                        context,
                        patient,
                        encounter,
                        canEdit,
                        patientCtrl,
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

/// The line above a grid: when it was recorded, then "Full View" and the
/// record button. The heading gives way first: the actions beside it are
/// the part of this row a clinician has to be able to reach, so they keep
/// their width and, when even that is more than the card has (large text
/// on a phone), wrap under each other rather than run off the edge.
Widget _buildGridHeader(
  BuildContext context, {
  required String heading,
  required String actionLabel,
  required Color actionColor,
  required bool canEdit,
  required VoidCallback onTap,
}) {
  final colors = context.colors;
  final link = colors.successStrong;
  return ConstrainedBox(
    constraints: BoxConstraints(
      minHeight: AppDimensions.scaled(context, _metricHeaderHeight),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: Text(
              heading,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: context.text.caption.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.smPlus,
              runSpacing: AppSpacing.xxs,
              children: [
                InkWell(
                  onTap: onTap,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Full View',
                        style: AppTypography.badge.copyWith(color: link),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      Icon(
                        LucideIcons.arrowUpRight,
                        size: AppDimensions.iconXs,
                        color: link,
                      ),
                    ],
                  ),
                ),
                if (canEdit)
                  InkWell(
                    onTap: onTap,
                    borderRadius: AppRadius.badgeAll,
                    child: Container(
                      padding: AppInsets.badge,
                      decoration: BoxDecoration(
                        color: actionColor,
                        borderRadius: AppRadius.badgeAll,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.plus,
                            size: AppDimensions.iconXs,
                            color: colors.onAccent,
                          ),
                          const SizedBox(width: AppSpacing.xxs),
                          Text(
                            actionLabel,
                            style: AppTypography.badge.copyWith(
                              color: colors.onAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// A tab's page: the heading and grid, padded. It is sized to fit (see
/// [_metricBodyHeight]); should a value still need more room than that - a
/// long value wrapping at a very large text size - the page scrolls rather
/// than cut it off.
class _MetricPage extends StatelessWidget {
  final Widget child;
  const _MetricPage({required this.child});

  @override
  Widget build(BuildContext context) => ListView(
    primary: false,
    padding: const EdgeInsets.all(_metricGridPadding),
    children: [child],
  );
}

Widget _buildMinimalVitalsGrid(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  bool canEdit,
  PatientController patientCtrl,
  int columns,
) {
  final colors = context.colors;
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

    return _MetricPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildGridHeader(
            context,
            heading: lastRecordedStr != null
                ? 'Recorded: $lastRecordedStr · ${vitalsAge(newest!.timestamp)}'
                : (loaded ? 'No Vitals Recorded' : 'Loading vitals…'),
            actionLabel: 'Record',
            actionColor: colors.danger,
            canEdit: canEdit,
            onTap: navigateToVitalForm,
          ),
          const SizedBox(height: _metricHeaderGap),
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
                  ? AppPalette.pink500
                  : (newest?.consciousLevel != null
                        ? AppPalette.violet500
                        : AppPalette.indigo500);

              return _buildMetricGrid(context, columns, [
                _buildMinimalMetricTile(
                  context: context,
                  label: 'Blood Pressure',
                  badgeText: _flagText(flags['bp']),
                  badgeColor: _flagColor(context, flags['bp']),
                  value: bp,
                  icon: LucideIcons.activity,
                  color: AppPalette.violet600,
                  onTap: navigateToVitalForm,
                ),
                _buildMinimalMetricTile(
                  context: context,
                  label: 'Heart Rate',
                  badgeText: _flagText(flags['hr']),
                  badgeColor: _flagColor(context, flags['hr']),
                  value: hr,
                  icon: LucideIcons.heart,
                  color: colors.danger,
                  onTap: navigateToVitalForm,
                ),
                _buildMinimalMetricTile(
                  context: context,
                  label: 'Temperature',
                  badgeText: _flagText(flags['temp']),
                  badgeColor: _flagColor(context, flags['temp']),
                  value: temp,
                  icon: LucideIcons.thermometer,
                  color: AppPalette.orange500,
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
                  onTap: navigateToVitalForm,
                ),
                _buildMinimalMetricTile(
                  context: context,
                  label: 'Resp. Rate',
                  badgeText: _flagText(flags['rr']),
                  badgeColor: _flagColor(context, flags['rr']),
                  value: rr,
                  icon: LucideIcons.wind,
                  color: AppPalette.teal500,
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

    return _MetricPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildGridHeader(
            context,
            heading: lastRecordedStr != null
                ? 'Measured: $lastRecordedStr'
                : 'No Physical Measurements',
            actionLabel: 'Log',
            actionColor: context.colors.successStrong,
            canEdit: canEdit,
            onTap: navigateToAnthropometricsForm,
          ),
          const SizedBox(height: _metricHeaderGap),
          _buildMetricGrid(context, columns, [
            _buildMinimalMetricTile(
              context: context,
              label: 'Weight',
              value: weight,
              icon: LucideIcons.scale,
              color: const Color(0xFF3B82F6),
              onTap: navigateToAnthropometricsForm,
            ),
            _buildMinimalMetricTile(
              context: context,
              label: 'Height',
              value: height,
              icon: LucideIcons.ruler,
              color: AppPalette.violet500,
              onTap: navigateToAnthropometricsForm,
            ),
            _buildMinimalMetricTile(
              context: context,
              label: 'Body Mass Index',
              value: bmi,
              icon: LucideIcons.activity,
              color: AppPalette.emerald500,
              badgeText: newest?.bmiCategory,
              badgeColor: PatientMeasurementsCard.bmiHue(
                context,
                newest?.bmiCategory,
              ),
              onTap: navigateToAnthropometricsForm,
            ),
            _buildMinimalMetricTile(
              context: context,
              label: 'MUAC',
              value: muac,
              icon: LucideIcons.heartPulse,
              color: AppPalette.amber500,
              badgeText: newest?.muacCategory != null
                  ? (newest!.muacCategory!.contains('SAM')
                        ? 'SAM'
                        : (newest.muacCategory!.contains('MAM')
                              ? 'MAM'
                              : 'Normal'))
                  : null,
              badgeColor: PatientMeasurementsCard.muacHue(
                context,
                newest?.muacCategory,
              ),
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
const double _metricTileGap = AppSpacing.xsPlus;

/// The padding and heading the grid sits under, both fixed in the grids below.
const double _metricGridPadding = AppSpacing.smPlus;
const double _metricHeaderHeight = 20;
const double _metricHeaderGap = AppSpacing.sm;

/// A tile at 100% text with its flag wrapped under the value: the padding,
/// a caption line, a clinical value line and a badge line, with their gaps.
const double _metricThreeLineTileHeight = 64;

/// The widest grid [width] has room for, counting down from the [wideColumns]
/// the design asks for at full width. [width] is the card's width over the
/// text factor, so at large text the grid drops columns as a narrower card
/// would, and each tile keeps room for its value.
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

/// The height each tile row is given in a body of [rows] rows.
double _metricRowHeight(BuildContext context, int rows) => AppDimensions.scaled(
  context,
  rows <= 2 ? 80.5 : _metricThreeLineTileHeight,
);

/// The height a body of [rows] tile rows needs.
///
/// Two rows come out at exactly the 215px this card was hand-set to, so the
/// full-width card is unchanged at 100% text. More rows than that only happen
/// once the card is too narrow to hold its tiles across, where a shorter tile
/// reads better than a stretched one - but never shorter than a tile whose
/// flag has dropped under its value (label, value, flag: three lines) needs.
/// The heading and the rows, which hold text, grow with the user's text size;
/// the padding and gaps do not.
double _metricBodyHeight(BuildContext context, int rows) {
  final rowHeight = _metricRowHeight(context, rows);
  return _metricGridPadding * 2 +
      AppDimensions.scaled(context, _metricHeaderHeight) +
      _metricHeaderGap +
      rows * rowHeight +
      (rows - 1) * _metricTileGap;
}

/// Lays [tiles] out [columns] across, in rows of at least the height
/// [_metricBodyHeight] allowed each, and taller when a tile's text needs it.
/// The tiles of a row share its height.
///
/// A short last row is padded with empty slots so its tiles keep the width of
/// the tiles above them instead of stretching to fill the row.
Widget _buildMetricGrid(BuildContext context, int columns, List<Widget> tiles) {
  final rowCount = _metricRows(tiles.length, columns);
  final minRowHeight = _metricRowHeight(context, rowCount);
  final rows = <Widget>[];
  for (var i = 0; i < tiles.length; i += columns) {
    final end = i + columns;
    final slice = tiles.sublist(i, end > tiles.length ? tiles.length : end);
    rows.add(
      ConstrainedBox(
        constraints: BoxConstraints(minHeight: minRowHeight),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
      ),
    );
  }

  return Column(
    children: [
      for (var r = 0; r < rows.length; r++) ...[
        if (r > 0) const SizedBox(height: _metricTileGap),
        rows[r],
      ],
    ],
  );
}

/// One measurement: its icon on the measurement's hue, the label, and the
/// value, which wraps rather than being cut. An out-of-range flag or a
/// category sits after the value, and drops under it when there is no room.
Widget _buildMinimalMetricTile({
  required BuildContext context,
  required String label,
  required String value,
  required IconData icon,
  required Color color,
  String? badgeText,
  Color? badgeColor,
  VoidCallback? onTap,
}) {
  return AppCard(
    color: context.colors.inset,
    radius: AppRadius.inset,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.smPlus,
      vertical: AppSpacing.xsPlus,
    ),
    onTap: onTap,
    child: Row(
      children: [
        AppIconTile(icon: icon, color: color, size: AppIconTileSize.small),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: context.text.caption.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(value, style: context.text.clinicalValue),
                  if (badgeText != null)
                    AppBadge(label: badgeText, color: badgeColor ?? color),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
