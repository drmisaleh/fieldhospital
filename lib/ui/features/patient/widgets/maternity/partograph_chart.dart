import 'dart:math' as math;

import 'package:flutter/material.dart';
// intl has a TextDirection of its own; only DateFormat is wanted here.
import 'package:intl/intl.dart' show DateFormat;

import '../../../../../data/models/labour_record.dart';
import '../../../../../data/models/partograph.dart';

/// The WHO modified partograph, drawn from a labour's observations: fetal
/// heart rate, liquor and moulding, the cervicograph (cervix X, descent O,
/// alert and action lines) and contractions per 10 minutes.
class PartographChart extends StatelessWidget {
  final List<PartographObservation> observations;

  /// When the labour record was opened; the chart starts at this hour or at
  /// the first observation, whichever is earlier.
  final DateTime startedAt;

  const PartographChart({super.key, required this.observations, required this.startedAt});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final obs = Partograph.chronological(observations);
    final first = obs.isNotEmpty && obs.first.observedAt.isBefore(startedAt) ? obs.first.observedAt : startedAt;
    final origin = DateTime(first.year, first.month, first.day, first.hour);
    final last = obs.isEmpty ? origin : obs.last.observedAt;
    final hours = math.max(12, (last.difference(origin).inMinutes / 60).ceil() + 2);

    final textScaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      final painter = _PartographPainter(
        observations: obs,
        origin: origin,
        hours: hours,
        isDark: isDark,
        alertStart: Partograph.alertStart(obs),
        textScaler: textScaler,
      );
      // An hour column is wide enough for its clock time at the text size.
      final width = math.max(constraints.maxWidth, painter.left + hours * 44.0 * painter.f + 12);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: CustomPaint(
          size: Size(width, painter.height),
          painter: painter,
        ),
      );
    });
  }
}

class _PartographPainter extends CustomPainter {
  final List<PartographObservation> observations;
  final DateTime origin;
  final int hours;
  final bool isDark;
  final AlertLineStart? alertStart;
  final TextScaler textScaler;

  _PartographPainter({
    required this.observations,
    required this.origin,
    required this.hours,
    required this.isDark,
    required this.alertStart,
    required this.textScaler,
  });

  /// How much the user's text size grows the chart's 10pt labels: 1.0 at
  /// 100%. The label gutter, the text rows and the axis grow by it; the
  /// plotted panels keep their height.
  late final double f = textScaler.scale(10) / 10;

  late final double left = 64.0 * f;
  static const _top = 8.0;
  static const _fhrHeight = 150.0;
  late final double _rowHeight = 22.0 * f;
  static const _cervixHeight = 260.0;
  late final double _contractionRow = 16.0 * f;
  static const _gap = 12.0;

  static const _fhrTop = _top;
  static const _liquorTop = _fhrTop + _fhrHeight + _gap;
  late final double _mouldingTop = _liquorTop + _rowHeight;
  late final double _cervixTop = _mouldingTop + _rowHeight + _gap;
  late final double _contractionTop = _cervixTop + _cervixHeight + _gap;
  late final double _axisTop = _contractionTop + _contractionRow * 5 + 4;
  late final double height = _axisTop + 34 * f;

  static const _fhrMin = 80.0;
  static const _fhrMax = 200.0;

  Color get _ink => isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B);
  Color get _muted => isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  Color get _grid => isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

  late double _hourWidth;

  double _x(DateTime t) => left + t.difference(origin).inSeconds / Duration.secondsPerHour * _hourWidth;

  double _fhrY(num bpm) =>
      _fhrTop + (1 - ((bpm.clamp(_fhrMin, _fhrMax) - _fhrMin) / (_fhrMax - _fhrMin))) * _fhrHeight;

  double _cervixY(num cm) => _cervixTop + (1 - cm.clamp(0, 10) / 10) * _cervixHeight;

  void _text(Canvas canvas, String s, Offset at,
      {double size = 10, Color? color, TextAlign align = TextAlign.left, FontWeight? weight}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: color ?? _muted, fontWeight: weight)),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    final dx = switch (align) {
      TextAlign.center => at.dx - tp.width / 2,
      TextAlign.right => at.dx - tp.width,
      _ => at.dx,
    };
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    _hourWidth = (size.width - left - 12) / hours;
    final gridPaint = Paint()
      ..color = _grid
      ..strokeWidth = 1;
    final right = left + hours * _hourWidth;

    // Hour columns across every panel, with elapsed hours and clock times.
    for (var h = 0; h <= hours; h++) {
      final x = left + h * _hourWidth;
      canvas.drawLine(Offset(x, _fhrTop), Offset(x, _axisTop), gridPaint);
      _text(canvas, '$h', Offset(x, _axisTop + 8 * f), align: TextAlign.center);
      _text(canvas, DateFormat('HH:mm').format(origin.add(Duration(hours: h))), Offset(x, _axisTop + 22 * f),
          size: 9, align: TextAlign.center);
    }
    _text(canvas, 'Hours', Offset(left - 8, _axisTop + 8 * f), align: TextAlign.right);
    _text(canvas, 'Time', Offset(left - 8, _axisTop + 22 * f), align: TextAlign.right);

    _paintFetalHeart(canvas, gridPaint, right);
    _paintLiquorAndMoulding(canvas, gridPaint, right);
    _paintCervicograph(canvas, gridPaint, right);
    _paintContractions(canvas, gridPaint, right);
  }

  void _paintFetalHeart(Canvas canvas, Paint gridPaint, double right) {
    canvas.drawRect(
      Rect.fromLTRB(left, _fhrY(Partograph.fhrNormalHigh), right, _fhrY(Partograph.fhrNormalLow)),
      Paint()..color = const Color(0xFF10B981).withValues(alpha: isDark ? 0.14 : 0.10),
    );
    for (var bpm = 80; bpm <= 200; bpm += 20) {
      final y = _fhrY(bpm);
      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
      _text(canvas, '$bpm', Offset(left - 6, y), align: TextAlign.right);
    }
    _text(canvas, 'Fetal heart', Offset(4, _fhrTop + 6 * f), size: 10, color: _ink, weight: FontWeight.bold);

    final points = [
      for (final o in observations)
        if (o.fetalHeartRate != null) (o, Offset(_x(o.observedAt), _fhrY(o.fetalHeartRate!))),
    ];
    if (points.length > 1) {
      final path = Path()..moveTo(points.first.$2.dx, points.first.$2.dy);
      for (final p in points.skip(1)) {
        path.lineTo(p.$2.dx, p.$2.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = _ink.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    for (final (o, at) in points) {
      final fhr = o.fetalHeartRate!;
      final abnormal = fhr < Partograph.fhrNormalLow || fhr > Partograph.fhrNormalHigh;
      canvas.drawCircle(at, 3.5, Paint()..color = abnormal ? Colors.redAccent : const Color(0xFF0D9488));
    }
  }

  void _paintLiquorAndMoulding(Canvas canvas, Paint gridPaint, double right) {
    for (final top in [_liquorTop, _mouldingTop]) {
      canvas.drawRect(
        Rect.fromLTRB(left, top, right, top + _rowHeight),
        Paint()
          ..color = _grid
          ..style = PaintingStyle.stroke,
      );
    }
    _text(canvas, 'Liquor', Offset(4, _liquorTop + _rowHeight / 2), color: _ink);
    _text(canvas, 'Moulding', Offset(4, _mouldingTop + _rowHeight / 2), color: _ink);
    const mouldingMarks = ['0', '+', '++', '+++'];
    for (final o in observations) {
      final x = _x(o.observedAt);
      if (o.liquor != null) {
        final alarming = o.liquor == Liquor.meconium || o.liquor == Liquor.blood;
        _text(canvas, o.liquor!.code, Offset(x, _liquorTop + _rowHeight / 2),
            size: 11, align: TextAlign.center, weight: FontWeight.bold, color: alarming ? Colors.redAccent : _ink);
      }
      if (o.moulding != null) {
        _text(canvas, mouldingMarks[o.moulding!.clamp(0, 3)], Offset(x, _mouldingTop + _rowHeight / 2),
            size: 11, align: TextAlign.center, weight: FontWeight.bold, color: _ink);
      }
    }
  }

  void _paintCervicograph(Canvas canvas, Paint gridPaint, double right) {
    for (var cm = 0; cm <= 10; cm++) {
      final y = _cervixY(cm);
      canvas.drawLine(Offset(left, y), Offset(right, y),
          cm == 4 ? (Paint()..color = _muted..strokeWidth = 1.2) : gridPaint);
      _text(canvas, '$cm', Offset(left - 6, y), align: TextAlign.right);
    }
    _text(canvas, 'Cervix X', Offset(4, _cervixTop + 6 * f), color: _ink, weight: FontWeight.bold);
    _text(canvas, 'Descent O', Offset(4, _cervixTop + 20 * f), color: _ink, weight: FontWeight.bold);
    _text(canvas, 'Latent', Offset(4, _cervixY(2)), size: 9);
    _text(canvas, 'Active', Offset(4, _cervixY(7)), size: 9);

    final start = alertStart;
    if (start != null) {
      final alert = Paint()
        ..color = const Color(0xFFF59E0B)
        ..strokeWidth = 2;
      final action = Paint()
        ..color = Colors.redAccent
        ..strokeWidth = 2;
      final alertEnd = Partograph.alertTimeFor(start, Partograph.fullDilatationCm);
      canvas.drawLine(Offset(_x(start.at), _cervixY(start.cervixCm)), Offset(_x(alertEnd), _cervixY(10)), alert);
      final actionStart = start.at.add(Duration(seconds: (Partograph.actionLagHours * Duration.secondsPerHour).round()));
      final actionEnd = Partograph.actionTimeFor(start, Partograph.fullDilatationCm);
      canvas.drawLine(Offset(_x(actionStart), _cervixY(start.cervixCm)), Offset(_x(actionEnd), _cervixY(10)), action);
      _text(canvas, 'Alert', Offset(_x(alertEnd) + 4, _cervixY(10) + 8 * f), size: 9, color: alert.color);
      _text(canvas, 'Action', Offset(_x(actionEnd) + 4, _cervixY(10) + 8 * f), size: 9, color: action.color);
    }

    // Descent, as fifths palpable, on the same 0–5 rows: O joined by a line.
    final descent = [
      for (final o in observations)
        if (o.descentFifths != null) Offset(_x(o.observedAt), _cervixY(o.descentFifths!)),
    ];
    final descentPaint = Paint()
      ..color = const Color(0xFF2563EB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (var i = 1; i < descent.length; i++) {
      canvas.drawLine(descent[i - 1], descent[i], descentPaint);
    }
    for (final p in descent) {
      canvas.drawCircle(p, 5, descentPaint);
    }

    // Cervix: X joined by a line.
    final cervix = [
      for (final o in observations)
        if (o.cervixCm != null) Offset(_x(o.observedAt), _cervixY(o.cervixCm!)),
    ];
    final cervixPaint = Paint()
      ..color = _ink
      ..strokeWidth = 2;
    for (var i = 1; i < cervix.length; i++) {
      canvas.drawLine(cervix[i - 1], cervix[i], cervixPaint..strokeWidth = 1.4);
    }
    for (final p in cervix) {
      cervixPaint.strokeWidth = 2.2;
      canvas.drawLine(p.translate(-5, -5), p.translate(5, 5), cervixPaint);
      canvas.drawLine(p.translate(-5, 5), p.translate(5, -5), cervixPaint);
    }
  }

  void _paintContractions(Canvas canvas, Paint gridPaint, double right) {
    for (var row = 0; row <= 5; row++) {
      final y = _contractionTop + row * _contractionRow;
      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
    }
    for (var n = 1; n <= 5; n++) {
      _text(canvas, '$n', Offset(left - 6, _contractionTop + (5 - n + 0.5) * _contractionRow), align: TextAlign.right);
    }
    _text(canvas, 'Contractions', Offset(4, _contractionTop + 10 * f), color: _ink, weight: FontWeight.bold);
    _text(canvas, 'per 10 min', Offset(4, _contractionTop + 24 * f), size: 9);

    const base = Color(0xFF8B5CF6);
    for (final o in observations) {
      final count = o.contractionCount;
      if (count == null || count <= 0) continue;
      final seconds = o.contractionSeconds ?? 0;
      // Shaded by duration, as on the paper chart: under 20 s, 20–40 s, over 40 s.
      final shade = seconds > 40 ? 1.0 : (seconds >= 20 ? 0.6 : 0.3);
      final x = _x(o.observedAt);
      final w = math.min(_hourWidth * 0.5, 22.0);
      for (var n = 1; n <= math.min(count, 5); n++) {
        final top = _contractionTop + (5 - n) * _contractionRow;
        canvas.drawRect(
          Rect.fromLTWH(x - w / 2, top + 1, w, _contractionRow - 2),
          Paint()..color = base.withValues(alpha: shade),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PartographPainter old) =>
      old.observations != observations ||
      old.hours != hours ||
      old.isDark != isDark ||
      old.origin != origin ||
      old.textScaler != textScaler;
}
