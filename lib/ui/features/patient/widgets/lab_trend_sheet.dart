import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// One lab value over time - every result of [componentCode] the patient
/// has, across encounters: a line of the numbers against the reference
/// range, and the values themselves, newest first, each flag in words.
/// Tapping a value on an order used to show that value alone.
class LabTrendSheet extends StatefulWidget {
  final String patientId;
  final String componentCode;
  final String componentName;

  const LabTrendSheet({
    super.key,
    required this.patientId,
    required this.componentCode,
    required this.componentName,
  });

  static Future<void> show(
    BuildContext context, {
    required String patientId,
    required String componentCode,
    required String componentName,
  }) =>
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (_) => LabTrendSheet(
          patientId: patientId,
          componentCode: componentCode,
          componentName: componentName,
        ),
      );

  @override
  State<LabTrendSheet> createState() => _LabTrendSheetState();
}

class _LabTrendSheetState extends State<LabTrendSheet> {
  String get patientId => widget.patientId;
  String get componentCode => widget.componentCode;
  String get componentName => widget.componentName;

  // Made once: opened in build, any rebuild of the sheet (the keyboard, the
  // text size) closed and reopened the patient's results stream.
  late final Stream<List<LabResult>> _results = LiveFeeds.stream(
    'Lab results',
    () => Get.find<DatabaseService>().getLabResultsForPatientStream(widget.patientId),
  );

  @override
  Widget build(BuildContext context) {
    final surfaces = AppSurfaces.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: StreamBuilder<List<LabResult>>(
          stream: _results,
          builder: (context, snap) {
            final code = componentCode.toLowerCase();
            // One point per order, at its latest value: an order saved
            // three times is one draw, not three.
            final all = snap.data ?? const <LabResult>[];
            final values = [
              for (final r in LabResult.latestPerOrder(all))
                if (r.componentCode.toLowerCase() == code) r,
            ]..sort((a, b) => a.reportedAt.compareTo(b.reportedAt));
            final unit = values.map((r) => r.unit?.trim()).whereType<String>().firstOrNull;
            final numeric = [for (final r in values) if (r.numericValue != null) r];
            // What each value replaced on its order, when it was amended.
            final replaced = {
              for (final r in values) r.id: LabResult.replacedBy(r, all),
            };
            // The date column grows with the user's text size, up to 40% of
            // the sheet; past that the date wraps onto a second line.
            final sheetWidth = math.min(MediaQuery.sizeOf(context).width, 640.0) - 40;
            final dateWidth = math.max(
              110.0,
              math.min(AppDimensions.scaled(context, 110), sheetWidth * 0.4),
            );
            return Padding(
              key: Key('lab-trend-$componentCode'),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    unit == null || unit.isEmpty ? componentName : '$componentName · $unit',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                  ),
                  Text(
                    values.length == 1 ? '1 result' : '${values.length} results',
                    style: TextStyle(fontSize: 12, color: surfaces.mutedText),
                  ),
                  const SizedBox(height: 12),
                  if (!snap.hasData)
                    const Center(child: CircularProgressIndicator())
                  else ...[
                    if (numeric.length >= 2)
                      SizedBox(
                        height: AppDimensions.forText(context, 160, fontSize: 11, lines: 2),
                        width: double.infinity,
                        child: CustomPaint(
                          key: const Key('lab-trend-chart'),
                          painter: _TrendPainter(
                            values: numeric,
                            low: numeric.last.refRangeLow,
                            high: numeric.last.refRangeHigh,
                            line: AppTheme.action,
                            band: surfaces.inset,
                            grid: surfaces.border,
                            text: surfaces.mutedText,
                            surface: surfaces.card,
                            amended: {
                              for (final r in numeric)
                                if (replaced[r.id]!.isNotEmpty) r.id,
                            },
                            textScaler: MediaQuery.textScalerOf(context),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final r in values.reversed)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: dateWidth,
                                    child: Text(
                                      DateFormat('d MMM HH:mm').format(r.reportedAt),
                                      style: TextStyle(fontSize: 13, color: surfaces.mutedText),
                                    ),
                                  ),
                                  Expanded(
                                    child: Builder(builder: (context) {
                                      final was = replaced[r.id]!;
                                      final notes = [
                                        if (r.isPreliminary) 'preliminary',
                                        if (r.isExternal)
                                          r.externalFacility != null
                                              ? 'outside: ${r.externalFacility}'
                                              : 'outside',
                                        if (was.isNotEmpty) 'amended, was ${was.first.textValue.trim()}',
                                      ];
                                      return Text.rich(
                                        TextSpan(children: [
                                          TextSpan(text: r.textValue),
                                          if (was.isNotEmpty)
                                            WidgetSpan(
                                              alignment: PlaceholderAlignment.middle,
                                              child: Padding(
                                                padding: const EdgeInsets.only(left: 4),
                                                child: Icon(
                                                  LucideIcons.pencilLine,
                                                  key: Key('lab-trend-amended-${r.id}'),
                                                  size: 12,
                                                ),
                                              ),
                                            ),
                                          if (notes.isNotEmpty) TextSpan(text: ' (${notes.join('; ')})'),
                                        ]),
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: r.flag.isAbnormal ? FontWeight.bold : FontWeight.w500,
                                        ),
                                      );
                                    }),
                                  ),
                                  if (r.flag.isAbnormal)
                                    Text(
                                      '${r.flagArrow}${r.flagLabel}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: r.flag.color,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The values as a 2px line with 8px markers, each ringed in the surface; an
/// abnormal one filled in its flag's colour (its flag is also in words in
/// the table below). An amended value is ringed in the line's colour (what
/// it replaced is in the table). The reference range, when known, is a
/// recessive band. One series, so no legend: the sheet's title names it.
class _TrendPainter extends CustomPainter {
  final List<LabResult> values;
  final double? low;
  final double? high;
  final Color line;
  final Color band;
  final Color grid;
  final Color text;
  final Color surface;
  final TextScaler textScaler;
  final Set<String> amended;

  _TrendPainter({
    required this.values,
    required this.low,
    required this.high,
    required this.line,
    required this.band,
    required this.grid,
    required this.text,
    required this.surface,
    required this.textScaler,
    this.amended = const {},
  });

  @override
  void paint(Canvas canvas, Size size) {
    // The axis-label gutters grow with the labels' text size.
    final f = textScaler.scale(11) / 11;
    final left = 40.0 * f, bottom = 20.0 * f;
    const right = 8.0, top = 8.0;
    final plot = Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    final nums = [for (final v in values) v.numericValue!];
    var minY = [...nums, ?low].reduce((a, b) => a < b ? a : b);
    var maxY = [...nums, ?high].reduce((a, b) => a > b ? a : b);
    if (maxY == minY) {
      maxY += 1;
      minY -= 1;
    }
    final pad = (maxY - minY) * 0.1;
    minY -= pad;
    maxY += pad;
    final t0 = values.first.reportedAt.millisecondsSinceEpoch.toDouble();
    final t1 = values.last.reportedAt.millisecondsSinceEpoch.toDouble();
    double x(DateTime t) => t1 == t0
        ? plot.center.dx
        : plot.left + (t.millisecondsSinceEpoch - t0) / (t1 - t0) * plot.width;
    double y(double v) => plot.bottom - (v - minY) / (maxY - minY) * plot.height;

    if (low != null && high != null) {
      canvas.drawRect(
        Rect.fromLTRB(plot.left, y(high!), plot.right, y(low!)),
        Paint()..color = band,
      );
    }
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, gridPaint);

    void label(String s, Offset at, {bool right = false}) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontSize: 11, color: text)),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      tp.paint(canvas, right ? at - Offset(tp.width, 0) : at);
    }

    String fmt(double v) => v.abs() >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    label(fmt(maxY - pad), Offset(0, y(maxY - pad) - 6 * f));
    label(fmt(minY + pad), Offset(0, y(minY + pad) - 6 * f));
    final dates = DateFormat('d MMM');
    label(dates.format(values.first.reportedAt), Offset(plot.left, plot.bottom + 4));
    label(dates.format(values.last.reportedAt), Offset(plot.right, plot.bottom + 4), right: true);

    final path = Path();
    for (final (i, v) in values.indexed) {
      final p = Offset(x(v.reportedAt), y(v.numericValue!));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    for (final v in values) {
      final p = Offset(x(v.reportedAt), y(v.numericValue!));
      canvas.drawCircle(p, 6, Paint()..color = surface);
      canvas.drawCircle(p, 4, Paint()..color = v.flag.isAbnormal ? v.flag.color : line);
      if (amended.contains(v.id)) {
        canvas.drawCircle(
          p,
          8,
          Paint()
            ..color = line
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.values != values ||
      old.line != line ||
      old.textScaler != textScaler ||
      !setEquals(old.amended, amended);
}
