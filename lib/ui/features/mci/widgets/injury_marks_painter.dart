import 'package:flutter/material.dart';

import '../../../../data/models/mci_intake.dart';
import 'body_map_painter.dart';
import 'injury_geometry.dart';

/// Draws the detailed layer over the figure: shaded areas and exact marks.
///
/// Injuries recorded at zone level carry neither, and are shaded by
/// BodyMapPainter underneath; this only draws what tier 2 added.
class InjuryMarksPainter extends CustomPainter {
  final bool isPosterior;
  final List<AnatomicalInjury> injuries;

  /// The stroke in progress, in figure coordinates.
  final List<Offset> draftStroke;

  /// The mark placed but not yet given a finding.
  final Offset? pendingPoint;

  /// Index into [injuries] of the one being pointed at, if any.
  final int? highlighted;

  final String _signature;

  /// The user's text size, for the marks' numbers; a mark grows to hold its
  /// number. Pass `MediaQuery.textScalerOf`.
  final TextScaler textScaler;

  InjuryMarksPainter({
    required this.isPosterior,
    required this.injuries,
    this.draftStroke = const [],
    this.pendingPoint,
    this.highlighted,
    this.textScaler = TextScaler.noScaling,
  }) : _signature = injuries.map((i) => i.label).join('|');

  @override
  void paint(Canvas canvas, Size size) {
    final logical = InjuryGeometry.denormalise(const Offset(1, 1), isPosterior);
    canvas.save();
    canvas.scale(size.width / logical.dx, size.height / logical.dy);

    // Shaded areas are clipped to the body. A hand-drawn outline overruns
    // the silhouette at the waist or the shoulder, which reads as a
    // rendering fault; the stored outline keeps what was actually drawn, and
    // the coverage map only ever counted what fell inside a region anyway.
    canvas.save();
    canvas.clipPath(BodyMapPainter.silhouetteFor(isPosterior));
    for (var i = 0; i < injuries.length; i++) {
      final injury = injuries[i];
      if (injury.isPosterior != isPosterior) continue;
      final area = injury.area;
      if (area != null && area.outline.length >= 3) {
        _paintArea(canvas, area, i == highlighted);
      }
    }
    canvas.restore();

    var index = 1;
    for (var i = 0; i < injuries.length; i++) {
      final injury = injuries[i];
      if (injury.isPosterior != isPosterior) continue;
      final point = injury.point;
      if (point == null) continue;
      _paintMark(
        canvas,
        InjuryGeometry.denormalise(Offset(point.x, point.y), isPosterior),
        '${index++}',
        i == highlighted,
      );
    }

    if (draftStroke.length >= 2) {
      final path = Path()..addPolygon(draftStroke, true);
      canvas.save();
      canvas.clipPath(BodyMapPainter.silhouetteFor(isPosterior));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.fill
          ..color = Colors.orange.withValues(alpha: 0.30),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.orange.shade800,
      );
      canvas.restore();
    }

    final pending = pendingPoint;
    if (pending != null) _paintMark(canvas, pending, '?', true);

    canvas.restore();
  }

  void _paintArea(Canvas canvas, InjuryArea area, bool highlight) {
    final path = Path()
      ..addPolygon(
        [
          for (final p in area.outline)
            InjuryGeometry.denormalise(Offset(p.x, p.y), isPosterior)
        ],
        true,
      );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.fill
        ..color = Colors.deepOrange.withValues(alpha: highlight ? 0.55 : 0.35),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = highlight ? 3.5 : 2
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.deepOrange.shade900,
    );
  }

  void _paintMark(Canvas canvas, Offset centre, String label, bool highlight) {
    final radius = 11.0 * textScaler.scale(13) / 13;
    canvas.drawCircle(
      centre,
      radius + (highlight ? 3 : 0),
      Paint()..color = Colors.red.shade900,
    );
    canvas.drawCircle(
      centre,
      radius + (highlight ? 3 : 0),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
    // A crosshair through the centre: the dot marks a spot, and the spot is
    // the point of tier 2.
    final arm = radius + 7;
    final tick = Paint()
      ..strokeWidth = 1.5
      ..color = Colors.red.shade900;
    canvas.drawLine(centre.translate(-arm, 0), centre.translate(-radius, 0), tick);
    canvas.drawLine(centre.translate(radius, 0), centre.translate(arm, 0), tick);
    canvas.drawLine(centre.translate(0, -arm), centre.translate(0, -radius), tick);
    canvas.drawLine(centre.translate(0, radius), centre.translate(0, arm), tick);

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
            color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    tp.paint(canvas,
        Offset(centre.dx - tp.width / 2, centre.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(InjuryMarksPainter old) =>
      old.isPosterior != isPosterior ||
      old._signature != _signature ||
      old.draftStroke.length != draftStroke.length ||
      old.pendingPoint != pendingPoint ||
      old.highlighted != highlighted ||
      old.textScaler != textScaler;
}
