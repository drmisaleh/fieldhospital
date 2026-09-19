import 'package:flutter/material.dart';
import '../../../../data/models/mci_intake.dart';

/// A tappable, simplified anatomical body map (front / back) drawn with
/// geometric [Path] regions. No SVG dependency required.
///
/// Region names match the intake flow's existing region lists so
/// [AnatomicalInjury] persistence is unaffected.
class BodyMapRegion {
  final String name;
  final Path path;
  const BodyMapRegion(this.name, this.path);
}

class BodyMapPainter extends CustomPainter {
  final bool isPosterior;
  final Map<String, List<AnatomicalInjury>> injuriesByRegion;
  final String? selectedRegion;

  /// Compact fingerprint of [injuriesByRegion], used by [shouldRepaint].
  /// Comparing the map's length alone misses a delete-here/add-there change
  /// within one frame, which would leave the wrong region highlighted.
  final String _injurySignature;

  BodyMapPainter({
    required this.isPosterior,
    required this.injuriesByRegion,
    this.selectedRegion,
  }) : _injurySignature = _signatureOf(injuriesByRegion);

  static String _signatureOf(Map<String, List<AnatomicalInjury>> byRegion) {
    final parts = byRegion.entries
        .where((e) => e.value.isNotEmpty)
        .map((e) => '${e.key}=${e.value.length}')
        .toList()
      ..sort();
    return parts.join('|');
  }

  /// Logical canvas size; scaled to fit the widget.
  static const Size logicalSize = Size(200, 460);

  /// Anterior figure: drawn as if facing the patient, so the viewer's left is
  /// the patient's RIGHT.
  static final List<BodyMapRegion> _anterior = [
    BodyMapRegion('Head', _ellipse(const Rect.fromLTWH(82, 8, 36, 44))),
    BodyMapRegion('Face / Neck', _rounded(const Rect.fromLTWH(80, 52, 40, 34))),
    BodyMapRegion('Right Arm', _rounded(const Rect.fromLTWH(20, 88, 32, 150))),
    BodyMapRegion('Left Arm', _rounded(const Rect.fromLTWH(148, 88, 32, 150))),
    BodyMapRegion('Chest', _rounded(const Rect.fromLTWH(62, 88, 76, 74))),
    BodyMapRegion('Abdomen', _rounded(const Rect.fromLTWH(64, 164, 72, 60))),
    BodyMapRegion('Pelvis', _rounded(const Rect.fromLTWH(66, 226, 68, 46))),
    BodyMapRegion('Right Leg', _rounded(const Rect.fromLTWH(62, 274, 34, 176))),
    BodyMapRegion('Left Leg', _rounded(const Rect.fromLTWH(104, 274, 34, 176))),
  ];

  /// Posterior figure: drawn as if standing BEHIND the patient, so the
  /// viewer's left is the patient's LEFT — the mirror of [_anterior].
  /// Midline regions are symmetric about x = 100 and need no adjustment.
  static final List<BodyMapRegion> _posterior = [
    BodyMapRegion('Occiput / Neck', _rounded(const Rect.fromLTWH(80, 8, 40, 78))),
    BodyMapRegion('Left Post. Arm', _rounded(const Rect.fromLTWH(20, 88, 32, 150))),
    BodyMapRegion('Right Post. Arm', _rounded(const Rect.fromLTWH(148, 88, 32, 150))),
    BodyMapRegion('Upper Back', _rounded(const Rect.fromLTWH(62, 88, 76, 74))),
    BodyMapRegion('Lower Back', _rounded(const Rect.fromLTWH(64, 164, 72, 60))),
    BodyMapRegion('Buttocks', _rounded(const Rect.fromLTWH(66, 226, 68, 46))),
    BodyMapRegion('Left Post. Leg', _rounded(const Rect.fromLTWH(62, 274, 34, 176))),
    BodyMapRegion('Right Post. Leg', _rounded(const Rect.fromLTWH(104, 274, 34, 176))),
  ];

  static Path _ellipse(Rect rect) => Path()..addOval(rect);
  static Path _rounded(Rect rect) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)));

  /// Regions for the current view, in hit-test order.
  List<BodyMapRegion> regions() => isPosterior ? _posterior : _anterior;

  /// Hit-test a point in logical coordinates; returns the region name or null.
  static String? regionAt(Offset logicalPosition, bool isPosterior) {
    final list = isPosterior ? _posterior : _anterior;
    for (final region in list) {
      if (region.path.contains(logicalPosition)) return region.name;
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / logicalSize.width;
    final sy = size.height / logicalSize.height;
    canvas.save();
    canvas.scale(sx, sy);

    for (final region in regions()) {
      final injured = (injuriesByRegion[region.name] ?? const []).isNotEmpty;
      final selected = region.name == selectedRegion;
      canvas.drawPath(
        region.path,
        Paint()
          ..style = PaintingStyle.fill
          ..color = injured
              ? Colors.red.shade200
              : (selected ? Colors.blue.shade200 : Colors.grey.shade300),
      );
      canvas.drawPath(
        region.path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (selected || injured) ? 3 : 1.5
          ..color = injured
              ? Colors.red.shade800
              : (selected ? Colors.blue.shade700 : Colors.grey.shade600),
      );
      if (injured) {
        final bounds = region.path.getBounds();
        _paintGlyph(
          canvas,
          '!',
          bounds.center,
          Colors.red.shade900,
          22,
        );
      }
    }

    _paintLateralityMarkers(canvas);
    canvas.restore();
  }

  /// Labels the patient's own left and right on the figure, so the posterior
  /// view's orientation can't be read the wrong way round.
  void _paintLateralityMarkers(Canvas canvas) {
    final colour = Colors.blueGrey.shade500;
    _paintGlyph(
      canvas,
      isPosterior ? 'L' : 'R',
      const Offset(11, 20),
      colour,
      18,
    );
    _paintGlyph(
      canvas,
      isPosterior ? 'R' : 'L',
      const Offset(189, 20),
      colour,
      18,
    );
  }

  void _paintGlyph(
    Canvas canvas,
    String text,
    Offset center,
    Color color,
    double fontSize,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(BodyMapPainter oldDelegate) =>
      oldDelegate.isPosterior != isPosterior ||
      oldDelegate.selectedRegion != selectedRegion ||
      oldDelegate._injurySignature != _injurySignature;
}
