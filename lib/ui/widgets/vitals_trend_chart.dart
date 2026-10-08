import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../app/theme/app_dimensions.dart';
import '../../data/models/clinical_service.dart';

enum VitalMetricType {
  heartRate,
  bloodPressure,
  temperature,
  respiratoryRate,
  spo2,
  painLevel,
  bloodGlucoseLevel,
  urineOutput,
  oxygenFlowRate;

  String get label {
    switch (this) {
      case VitalMetricType.heartRate:
        return 'Heart Rate (bpm)';
      case VitalMetricType.bloodPressure:
        return 'Blood Pressure (mmHg)';
      case VitalMetricType.temperature:
        return 'Temp (°C)';
      case VitalMetricType.respiratoryRate:
        return 'Resp. Rate (bpm)';
      case VitalMetricType.spo2:
        return 'SpO2 (%)';
      case VitalMetricType.painLevel:
        return 'Pain Score (0-10)';
      case VitalMetricType.bloodGlucoseLevel:
        return 'Blood Glucose (mg/dL)';
      case VitalMetricType.urineOutput:
        return 'Urine Output (mL)';
      case VitalMetricType.oxygenFlowRate:
        return 'O2 Flow Rate (L/min)';
    }
  }

  Color get color {
    switch (this) {
      case VitalMetricType.heartRate:
        return const Color(0xFFEF4444);
      case VitalMetricType.bloodPressure:
        return const Color(0xFF8B5CF6);
      case VitalMetricType.temperature:
        return const Color(0xFFF59E0B);
      case VitalMetricType.respiratoryRate:
        return const Color(0xFF0D9488);
      case VitalMetricType.spo2:
        return const Color(0xFF3B82F6);
      case VitalMetricType.painLevel:
        return const Color(0xFFEC4899);
      case VitalMetricType.bloodGlucoseLevel:
        return const Color(0xFF10B981);
      case VitalMetricType.urineOutput:
        return const Color(0xFF6366F1);
      case VitalMetricType.oxygenFlowRate:
        return const Color(0xFF0284C7);
    }
  }
}

class VitalsTrendChart extends StatefulWidget {
  final List<VitalEntry> vitals;
  final VitalMetricType? initialMetric;

  const VitalsTrendChart({
    super.key,
    required this.vitals,
    this.initialMetric,
  });

  @override
  State<VitalsTrendChart> createState() => _VitalsTrendChartState();
}

class _VitalsTrendChartState extends State<VitalsTrendChart> {
  late VitalMetricType _selectedMetric;
  final ValueNotifier<int?> _hoveredIndexNotifier = ValueNotifier<int?>(null);
  late List<VitalEntry> _sortedVitals;

  @override
  void initState() {
    super.initState();
    _selectedMetric = widget.initialMetric ?? VitalMetricType.heartRate;
    _sortVitals();
  }

  @override
  void didUpdateWidget(covariant VitalsTrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vitals != widget.vitals) {
      _sortVitals();
    }
  }

  void _sortVitals() {
    _sortedVitals = widget.vitals.toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  @override
  void dispose() {
    _hoveredIndexNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final sorted = _sortedVitals;

    if (sorted.isEmpty) {
      return Container(
        height: 180,
        alignment: Alignment.center,
        child: const Text('No vital signs recorded for this encounter.', style: TextStyle(color: Colors.grey)),
      );
    }

    final dataPoints = <_VitalPoint>[];
    final bpSystolicPoints = <_VitalPoint>[];
    final bpDiastolicPoints = <_VitalPoint>[];

    for (int i = 0; i < sorted.length; i++) {
      final v = sorted[i];
      if (_selectedMetric == VitalMetricType.heartRate && v.heartRate != null) {
        dataPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: v.heartRate!.toDouble()));
      } else if (_selectedMetric == VitalMetricType.temperature && v.temperature != null) {
        dataPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: v.temperature!));
      } else if (_selectedMetric == VitalMetricType.respiratoryRate && v.respiratoryRate != null) {
        dataPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: v.respiratoryRate!.toDouble()));
      } else if (_selectedMetric == VitalMetricType.spo2 && v.spo2 != null) {
        dataPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: v.spo2!.toDouble()));
      } else if (_selectedMetric == VitalMetricType.painLevel && v.painLevel != null) {
        dataPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: v.painLevel!.toDouble()));
      } else if (_selectedMetric == VitalMetricType.bloodGlucoseLevel && v.bloodGlucoseLevel != null) {
        dataPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: v.bloodGlucoseLevel!));
      } else if (_selectedMetric == VitalMetricType.urineOutput && v.urineOutput != null) {
        dataPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: v.urineOutput!));
      } else if (_selectedMetric == VitalMetricType.oxygenFlowRate && v.oxygenFlowRate != null) {
        dataPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: v.oxygenFlowRate!));
      } else if (_selectedMetric == VitalMetricType.bloodPressure && v.bloodPressure != null) {
        final parts = v.bloodPressure!.split('/');
        if (parts.length == 2) {
          final sys = double.tryParse(parts[0].trim());
          final dia = double.tryParse(parts[1].trim());
          // Both or neither: a reading of "120/" left the two lines out of
          // step, and with no diastolic at all the scale threw.
          if (sys != null && dia != null) {
            bpSystolicPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: sys));
            bpDiastolicPoints.add(_VitalPoint(index: i, timestamp: v.timestamp, value: dia));
          }
        }
      }
    }

    final isBp = _selectedMetric == VitalMetricType.bloodPressure;
    final activePoints = isBp ? bpSystolicPoints : dataPoints;

    // Built before the empty case, so a metric with no data still offers
    // the way back to one that has it.
    final metricChips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: VitalMetricType.values.map((metric) {
          final isSelected = _selectedMetric == metric;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () => setState(() => _selectedMetric = metric),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isSelected ? metric.color.withValues(alpha: 0.15) : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isSelected ? metric.color : (isDark ? Colors.white24 : Colors.grey.shade300),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: metric.color,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      metric.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        color: isSelected ? metric.color : (isDark ? Colors.white70 : Colors.grey[700]),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );

    if (activePoints.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          metricChips,
          const SizedBox(height: 12),
          Container(
            height: 180,
            alignment: Alignment.center,
            child: Text('No ${_selectedMetric.label} data logged yet.', style: const TextStyle(color: Colors.grey)),
          ),
        ],
      );
    }

    double minY;
    double maxY;
    if (isBp) {
      final sysMax = bpSystolicPoints.map((p) => p.value).reduce((a, b) => a > b ? a : b);
      final diaMin = bpDiastolicPoints.map((p) => p.value).reduce((a, b) => a < b ? a : b);
      minY = (diaMin - 10).clamp(40.0, 200.0);
      maxY = (sysMax + 10).clamp(80.0, 220.0);
    } else {
      minY = activePoints.map((p) => p.value).reduce((a, b) => a < b ? a : b);
      maxY = activePoints.map((p) => p.value).reduce((a, b) => a > b ? a : b);
      if (minY == maxY) {
        minY = minY * 0.9;
        maxY = maxY * 1.1;
      }
    }
    final rangeY = (maxY - minY) == 0 ? 1.0 : (maxY - minY);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
metricChips,
        const SizedBox(height: 12),

        // Custom Canvas Chart
        // The axis-label gutters (padding) and the height grow with the
        // user's text size; unchanged at 100%.
        Container(
          height: AppDimensions.forText(context, 180, fontSize: 10, lines: 2),
          width: double.infinity,
          padding: EdgeInsets.only(
            top: 10,
            bottom: AppDimensions.scaled(context, 24),
            left: AppDimensions.scaled(context, 36),
            right: 20,
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.grey.shade50,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final chartWidth = constraints.maxWidth;
              final chartHeight = constraints.maxHeight;

              return MouseRegion(
                onHover: (event) {
                  final dx = event.localPosition.dx;
                  if (activePoints.length == 1) {
                    if (_hoveredIndexNotifier.value != 0) {
                      _hoveredIndexNotifier.value = 0;
                    }
                    return;
                  }
                  final step = chartWidth / (activePoints.length - 1);
                  final idx = (dx / step).round().clamp(0, activePoints.length - 1);
                  if (_hoveredIndexNotifier.value != idx) {
                    _hoveredIndexNotifier.value = idx;
                  }
                },
                onExit: (_) {
                  if (_hoveredIndexNotifier.value != null) {
                    _hoveredIndexNotifier.value = null;
                  }
                },
                child: ValueListenableBuilder<int?>(
                  valueListenable: _hoveredIndexNotifier,
                  builder: (context, hoveredIdx, _) {
                    return CustomPaint(
                      size: Size(chartWidth, chartHeight),
                      painter: _VitalsPainter(
                        points: activePoints,
                        bpDiastolicPoints: bpDiastolicPoints,
                        minY: minY,
                        maxY: maxY,
                        rangeY: rangeY,
                        lineColor: _selectedMetric.color,
                        isDark: isDark,
                        isBp: isBp,
                        hoveredIndex: hoveredIdx,
                        textScaler: MediaQuery.textScalerOf(context),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _VitalPoint {
  final int index;
  final DateTime timestamp;
  final double value;

  _VitalPoint({
    required this.index,
    required this.timestamp,
    required this.value,
  });
}

class _VitalsPainter extends CustomPainter {
  final List<_VitalPoint> points;
  final List<_VitalPoint> bpDiastolicPoints;
  final double minY;
  final double maxY;
  final double rangeY;
  final Color lineColor;
  final bool isDark;
  final bool isBp;
  final int? hoveredIndex;
  final TextScaler textScaler;

  _VitalsPainter({
    required this.points,
    required this.bpDiastolicPoints,
    required this.minY,
    required this.maxY,
    required this.rangeY,
    required this.lineColor,
    required this.isDark,
    required this.isBp,
    this.hoveredIndex,
    required this.textScaler,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final gridPaint = Paint()
      ..color = (isDark ? Colors.white10 : Colors.black12)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    final textStyle = TextStyle(
      fontSize: 10,
      color: isDark ? Colors.white54 : Colors.grey[600],
    );

    final textPainter = TextPainter(textDirection: ui.TextDirection.ltr, textScaler: textScaler);
    // The left gutter is AppDimensions.scaled(36); the labels sit in it.
    final f = textScaler.scale(14) / 14;

    // Draw 3 grid lines
    const gridLines = 3;
    for (int i = 0; i <= gridLines; i++) {
      final y = size.height * (1 - i / gridLines);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);

      final val = minY + (rangeY * (i / gridLines));
      textPainter.text = TextSpan(text: val.toStringAsFixed(0), style: textStyle);
      textPainter.layout();
      textPainter.paint(canvas, Offset(-32 * f, y - textPainter.height / 2));
    }

    // Points offset mapping
    final offsets = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final x = points.length == 1 ? size.width / 2 : (i / (points.length - 1)) * size.width;
      final normalizedY = (points[i].value - minY) / rangeY;
      final y = size.height * (1 - normalizedY);
      offsets.add(Offset(x, y));
    }

    final diaOffsets = <Offset>[];
    if (isBp) {
      for (int i = 0; i < bpDiastolicPoints.length; i++) {
        final x = bpDiastolicPoints.length == 1 ? size.width / 2 : (i / (bpDiastolicPoints.length - 1)) * size.width;
        final normalizedY = (bpDiastolicPoints[i].value - minY) / rangeY;
        final y = size.height * (1 - normalizedY);
        diaOffsets.add(Offset(x, y));
      }
    }

    // Fill area under line
    if (!isBp && offsets.length > 1) {
      final path = Path();
      path.moveTo(offsets.first.dx, size.height);
      path.lineTo(offsets.first.dx, offsets.first.dy);
      for (int i = 1; i < offsets.length; i++) {
        path.lineTo(offsets[i].dx, offsets[i].dy);
      }
      path.lineTo(offsets.last.dx, size.height);
      path.close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.25),
            lineColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

      canvas.drawPath(path, fillPaint);
    }

    // Main line paint
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    if (offsets.length == 1) {
      canvas.drawCircle(offsets.first, 4, linePaint..style = PaintingStyle.fill);
    } else {
      final linePath = Path();
      linePath.moveTo(offsets.first.dx, offsets.first.dy);
      for (int i = 1; i < offsets.length; i++) {
        linePath.lineTo(offsets[i].dx, offsets[i].dy);
      }
      canvas.drawPath(linePath, linePaint);
    }

    // Diastolic line paint for BP
    if (isBp && diaOffsets.isNotEmpty) {
      final diaPaint = Paint()
        ..color = const Color(0xFF60A5FA)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;

      if (diaOffsets.length == 1) {
        canvas.drawCircle(diaOffsets.first, 4, diaPaint..style = PaintingStyle.fill);
      } else {
        final diaPath = Path();
        diaPath.moveTo(diaOffsets.first.dx, diaOffsets.first.dy);
        for (int i = 1; i < diaOffsets.length; i++) {
          diaPath.lineTo(diaOffsets[i].dx, diaOffsets[i].dy);
        }
        canvas.drawPath(diaPath, diaPaint);
      }
    }

    // Draw dots and tooltip
    final dotPaint = Paint()..color = lineColor;
    final whiteDotPaint = Paint()..color = isDark ? const Color(0xFF0F172A) : Colors.white;

    for (int i = 0; i < offsets.length; i++) {
      final offset = offsets[i];
      final isHovered = hoveredIndex == i;

      canvas.drawCircle(offset, isHovered ? 6 : 4, dotPaint);
      canvas.drawCircle(offset, isHovered ? 3 : 2, whiteDotPaint);

      final dateStr = DateFormat('HH:mm').format(points[i].timestamp);
      textPainter.text = TextSpan(
        text: dateStr,
        style: textStyle.copyWith(
          fontWeight: isHovered ? FontWeight.bold : FontWeight.normal,
          color: isHovered ? lineColor : textStyle.color,
        ),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(offset.dx - textPainter.width / 2, size.height + 6));

      if (isHovered) {
        final valStr = isBp && i < diaOffsets.length
            ? '${points[i].value.toInt()}/${bpDiastolicPoints[i].value.toInt()}'
            : points[i].value.toStringAsFixed(1);

        textPainter.text = TextSpan(
          text: valStr,
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
        );
        textPainter.layout();

        final tooltipWidth = textPainter.width + 12;
        final tooltipRect = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(offset.dx, (offset.dy - 18).clamp(12.0, size.height)),
            width: tooltipWidth,
            height: textPainter.height + 6,
          ),
          const Radius.circular(6),
        );

        canvas.drawRRect(tooltipRect, Paint()..color = lineColor);
        textPainter.paint(
          canvas,
          Offset(offset.dx - textPainter.width / 2, (offset.dy - 18 - textPainter.height / 2).clamp(6.0, size.height)),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VitalsPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.hoveredIndex != hoveredIndex ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.textScaler != textScaler;
  }
}
