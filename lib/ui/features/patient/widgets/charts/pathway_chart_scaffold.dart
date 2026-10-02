import 'package:flutter/material.dart';

// Shared furniture for the module chart sections. Each plots a small series
// against time, so the empty state, the framing and the simple line painter
// live here once instead of three times.

class PathwayChartFrame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;

  const PathwayChartFrame({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!,
                      style:
                          const TextStyle(fontSize: 12, color: Colors.grey)),
                ],
                const SizedBox(height: 16),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PathwayChartEmpty extends StatelessWidget {
  final String message;
  const PathwayChartEmpty(this.message, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(message,
            style: const TextStyle(fontSize: 13, color: Colors.grey)),
      );
}

/// A point on a pathway chart, and the band its value falls in.
class PathwayPoint {
  final DateTime at;
  final double value;
  final Color color;

  const PathwayPoint(this.at, this.value, this.color);
}

/// A plain time series with an optional normal band behind it. Deliberately
/// small: these sections answer one question each, and a full charting
/// library would be more than they need.
class PathwaySeriesChart extends StatelessWidget {
  final List<PathwayPoint> points;
  final double minY;
  final double maxY;
  final double? bandLow;
  final double? bandHigh;
  final Color bandColor;
  final String yLabel;

  const PathwaySeriesChart({
    super.key,
    required this.points,
    required this.minY,
    required this.maxY,
    this.bandLow,
    this.bandHigh,
    this.bandColor = const Color(0xFF10B981),
    required this.yLabel,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(yLabel,
            style: const TextStyle(
                fontSize: 10,
                color: Colors.grey,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        SizedBox(
          height: 200,
          width: double.infinity,
          child: CustomPaint(
            painter: _SeriesPainter(
              points: points,
              minY: minY,
              maxY: maxY,
              bandLow: bandLow,
              bandHigh: bandHigh,
              bandColor: bandColor,
              gridColor:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              labelColor: isDark ? Colors.grey[400]! : Colors.grey[600]!,
              textScaler: MediaQuery.textScalerOf(context),
            ),
          ),
        ),
      ],
    );
  }
}

class _SeriesPainter extends CustomPainter {
  final List<PathwayPoint> points;
  final double minY;
  final double maxY;
  final double? bandLow;
  final double? bandHigh;
  final Color bandColor;
  final Color gridColor;
  final Color labelColor;
  final TextScaler textScaler;

  _SeriesPainter({
    required this.points,
    required this.minY,
    required this.maxY,
    required this.bandLow,
    required this.bandHigh,
    required this.bandColor,
    required this.gridColor,
    required this.labelColor,
    required this.textScaler,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    // The y-label gutter grows with the labels' text size.
    final left = 36.0 * textScaler.scale(9) / 9;
    final plotWidth = size.width - left - 8;
    final plotHeight = size.height - 18;
    if (plotWidth <= 0 || plotHeight <= 0) return;

    double y(double value) =>
        plotHeight - ((value - minY) / (maxY - minY)) * plotHeight;

    final first = points.first.at.millisecondsSinceEpoch.toDouble();
    final last = points.last.at.millisecondsSinceEpoch.toDouble();
    final span = (last - first) == 0 ? 1.0 : (last - first);
    double x(DateTime at) =>
        left + ((at.millisecondsSinceEpoch - first) / span) * plotWidth;

    // The normal band, behind everything.
    if (bandLow != null && bandHigh != null) {
      canvas.drawRect(
        Rect.fromLTRB(left, y(bandHigh!), left + plotWidth, y(bandLow!)),
        Paint()..color = bandColor.withValues(alpha: 0.10),
      );
    }

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final value in [minY, maxY]) {
      canvas.drawLine(
          Offset(left, y(value)), Offset(left + plotWidth, y(value)), grid);
      final tp = TextPainter(
        text: TextSpan(
          text: value.toStringAsFixed(0),
          style: TextStyle(fontSize: 9, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      tp.paint(canvas, Offset(2, y(value) - tp.height / 2));
    }

    if (points.length > 1) {
      final path = Path()..moveTo(x(points.first.at), y(points.first.value));
      for (final p in points.skip(1)) {
        path.lineTo(x(p.at), y(p.value));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = labelColor.withValues(alpha: 0.5)
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke,
      );
    }

    for (final p in points) {
      canvas.drawCircle(
          Offset(x(p.at), y(p.value)), 3.5, Paint()..color = p.color);
    }
  }

  @override
  bool shouldRepaint(covariant _SeriesPainter old) =>
      old.points != points ||
      old.minY != minY ||
      old.maxY != maxY ||
      old.textScaler != textScaler;
}
