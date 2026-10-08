import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../app/theme/app_dimensions.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../data/models/anthropometric_measurement.dart';

enum MetricType {
  weight,
  height,
  bmi;

  String get label {
    switch (this) {
      case MetricType.weight:
        return 'Weight (kg)';
      case MetricType.height:
        return 'Height (cm)';
      case MetricType.bmi:
        return 'BMI (kg/m²)';
    }
  }

  Color get color {
    switch (this) {
      case MetricType.weight:
        return const Color(0xFF3B82F6);
      case MetricType.height:
        return const Color(0xFF8B5CF6);
      case MetricType.bmi:
        return const Color(0xFF10B981);
    }
  }
}

class AnthropometricTrendChart extends StatefulWidget {
  final List<AnthropometricMeasurement> measurements;

  const AnthropometricTrendChart({
    super.key,
    required this.measurements,
  });

  @override
  State<AnthropometricTrendChart> createState() => _AnthropometricTrendChartState();
}

class _AnthropometricTrendChartState extends State<AnthropometricTrendChart> {
  MetricType _selectedMetric = MetricType.weight;
  final ValueNotifier<int?> _hoveredIndexNotifier = ValueNotifier<int?>(null);
  late List<AnthropometricMeasurement> _sortedMeasurements;

  @override
  void initState() {
    super.initState();
    _sortMeasurements();
  }

  @override
  void didUpdateWidget(covariant AnthropometricTrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.measurements != widget.measurements) {
      _sortMeasurements();
    }
  }

  void _sortMeasurements() {
    _sortedMeasurements = widget.measurements.toList()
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

    final sorted = _sortedMeasurements;

    if (sorted.isEmpty) {
      return Container(
        height: 180,
        alignment: Alignment.center,
        child: const Text('No measurement history available to render trend chart.', style: TextStyle(color: Colors.grey)),
      );
    }

    // Extract values for selected metric
    final dataPoints = <_ChartPoint>[];
    for (int i = 0; i < sorted.length; i++) {
      final m = sorted[i];
      double? val;
      if (_selectedMetric == MetricType.weight) val = m.weight;
      if (_selectedMetric == MetricType.height) val = m.height;
      if (_selectedMetric == MetricType.bmi) val = m.bmi;

      if (val != null) {
        dataPoints.add(_ChartPoint(index: i, timestamp: m.timestamp, value: val));
      }
    }

    // Built before the empty case, so a metric with no data still offers
    // the way back to one that has it.
    final metricSelector = LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth.isFinite
            ? constraints.maxWidth < 600
            : MediaQuery.of(context).size.width < 600;
        final headerTitle = Row(
          children: [
            const Icon(LucideIcons.trendingUp, size: 16, color: Color(0xFF0D9488)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Physical Growth & Metric Trends',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white70 : Colors.grey[700],
                ),
              ),
            ),
          ],
        );

        final metricChips = Wrap(
          alignment: isMobile ? WrapAlignment.start : WrapAlignment.end,
          spacing: 6,
          runSpacing: 6,
          children: MetricType.values.map((metric) {
            final isSelected = _selectedMetric == metric;
            return InkWell(
              onTap: () => setState(() => _selectedMetric = metric),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isSelected ? metric.color.withValues(alpha: 0.15) : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isSelected ? metric.color : (isDark ? Colors.white24 : Colors.grey.shade300),
                  ),
                ),
                child: Text(
                  metric.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    color: isSelected ? metric.color : (isDark ? Colors.white70 : Colors.grey[600]),
                  ),
                ),
              ),
            );
          }).toList(),
        );

        if (isMobile) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              headerTitle,
              const SizedBox(height: 8),
              metricChips,
            ],
          );
        }

        // Both share the row and wrap, so a large text size squeezes them
        // instead of running off the edge.
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: headerTitle),
            const SizedBox(width: 12),
            Flexible(
              child: Align(alignment: Alignment.centerRight, child: metricChips),
            ),
          ],
        );
      },
    );

    if (dataPoints.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          metricSelector,
          const SizedBox(height: 16),
          Container(
            height: 180,
            alignment: Alignment.center,
            child: Text('No ${_selectedMetric.label} data logged yet.', style: const TextStyle(color: Colors.grey)),
          ),
        ],
      );
    }

    double minY = dataPoints.map((p) => p.value).reduce((a, b) => a < b ? a : b);
    double maxY = dataPoints.map((p) => p.value).reduce((a, b) => a > b ? a : b);

    if (minY == maxY) {
      minY = minY * 0.9;
      maxY = maxY * 1.1;
    }
    final rangeY = (maxY - minY) == 0 ? 1.0 : (maxY - minY);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
metricSelector,
        const SizedBox(height: 16),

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
                  if (dataPoints.length == 1) {
                    if (_hoveredIndexNotifier.value != 0) {
                      _hoveredIndexNotifier.value = 0;
                    }
                    return;
                  }
                  final step = chartWidth / (dataPoints.length - 1);
                  final idx = (dx / step).round().clamp(0, dataPoints.length - 1);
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
                      painter: _TrendChartPainter(
                        points: dataPoints,
                        minY: minY,
                        maxY: maxY,
                        rangeY: rangeY,
                        lineColor: _selectedMetric.color,
                        isDark: isDark,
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

class _ChartPoint {
  final int index;
  final DateTime timestamp;
  final double value;

  _ChartPoint({
    required this.index,
    required this.timestamp,
    required this.value,
  });
}

class _TrendChartPainter extends CustomPainter {
  final List<_ChartPoint> points;
  final double minY;
  final double maxY;
  final double rangeY;
  final Color lineColor;
  final bool isDark;
  final int? hoveredIndex;
  final TextScaler textScaler;

  _TrendChartPainter({
    required this.points,
    required this.minY,
    required this.maxY,
    required this.rangeY,
    required this.lineColor,
    required this.isDark,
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

    // Draw 3 horizontal grid lines & Y-axis labels
    const gridLines = 3;
    for (int i = 0; i <= gridLines; i++) {
      final y = size.height * (1 - i / gridLines);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);

      final val = minY + (rangeY * (i / gridLines));
      textPainter.text = TextSpan(text: val.toStringAsFixed(1), style: textStyle);
      textPainter.layout();
      textPainter.paint(canvas, Offset(-32 * f, y - textPainter.height / 2));
    }

    // Calculate canvas coordinates for points
    final offsets = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final x = points.length == 1 ? size.width / 2 : (i / (points.length - 1)) * size.width;
      final normalizedY = (points[i].value - minY) / rangeY;
      final y = size.height * (1 - normalizedY);
      offsets.add(Offset(x, y));
    }

    // Draw gradient area under line
    if (offsets.length > 1) {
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

    // Draw main line path
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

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

    // Draw dots & X-axis date labels
    final dotPaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.fill;
    final whiteDotPaint = Paint()
      ..color = isDark ? const Color(0xFF0F172A) : Colors.white
      ..style = PaintingStyle.fill;

    for (int i = 0; i < offsets.length; i++) {
      final offset = offsets[i];
      final isHovered = hoveredIndex == i;

      canvas.drawCircle(offset, isHovered ? 6 : 4, dotPaint);
      canvas.drawCircle(offset, isHovered ? 3 : 2, whiteDotPaint);

      // Date Label on X-axis
      final dateStr = DateFormat('MMM dd').format(points[i].timestamp);
      textPainter.text = TextSpan(
        text: dateStr,
        style: textStyle.copyWith(
          fontWeight: isHovered ? FontWeight.bold : FontWeight.normal,
          color: isHovered ? lineColor : textStyle.color,
        ),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(offset.dx - textPainter.width / 2, size.height + 6),
      );

      // Hover Value Tooltip Badge
      if (isHovered) {
        final valStr = points[i].value.toStringAsFixed(1);
        textPainter.text = TextSpan(
          text: valStr,
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
        );
        textPainter.layout();

        final tooltipWidth = textPainter.width + 12;
        final tooltipHeight = textPainter.height + 6;
        final tooltipRect = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(offset.dx, (offset.dy - 18).clamp(12.0, size.height)),
            width: tooltipWidth,
            height: tooltipHeight,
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
  bool shouldRepaint(covariant _TrendChartPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.hoveredIndex != hoveredIndex ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.textScaler != textScaler;
  }
}
