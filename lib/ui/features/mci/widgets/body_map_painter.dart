import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../../data/models/body_region.dart';
import '../../../../data/models/mci_intake.dart';

/// A tappable, simplified anatomical body map (front / back) drawn with
/// geometric [Path] regions. No SVG dependency required.
///
/// Region names match the intake flow's existing region lists so
/// [AnatomicalInjury] persistence is unaffected.
/// One tappable region of the figure.
///
/// [tile] is what a tap is tested against; tiles abut their neighbours
/// exactly, so there are no dead gaps between regions and each region's
/// touch area is as large as the layout allows. [path] is the smaller,
/// inset outline that gets drawn, which is what keeps neighbouring regions
/// visually distinct without costing any touch area.
class BodyMapRegion {
  final String name;
  final Rect tile;
  final Path path;
  const BodyMapRegion({
    required this.name,
    required this.tile,
    required this.path,
  });

  /// The catalogue entry this region records against, resolved from [name].
  BodyRegion? get region => BodyRegions.fromLegacyName(name);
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

  // The figure is laid out as a column of torso tiles with a limb tile on
  // either side. Every tile shares its edges with its neighbours.
  static const double _limbLeft = 12;
  static const double _torsoLeft = 56;
  static const double _torsoRight = 144;
  static const double _limbRight = 188;
  static const double _midline = 100;

  static const double _neckTop = 48;
  static const double _shoulder = 92;
  static const double _waist = 166;
  static const double _hip = 228;
  static const double _crotch = 276;
  static const double _armBottom = 240;
  static const double _ankle = 452;

  /// Anterior figure: drawn as if facing the patient, so the viewer's left is
  /// the patient's RIGHT.
  static final List<BodyMapRegion> _anterior = [
    _oval('Head', const Rect.fromLTRB(_torsoLeft, 0, _torsoRight, _neckTop),
        const Rect.fromLTRB(78, 4, 122, 46)),
    _tile('Face / Neck',
        const Rect.fromLTRB(_torsoLeft, _neckTop, _torsoRight, _shoulder)),
    _tile('Right Arm',
        const Rect.fromLTRB(_limbLeft, _shoulder, _torsoLeft, _armBottom)),
    _tile('Left Arm',
        const Rect.fromLTRB(_torsoRight, _shoulder, _limbRight, _armBottom)),
    _tile('Chest',
        const Rect.fromLTRB(_torsoLeft, _shoulder, _torsoRight, _waist)),
    _tile('Abdomen',
        const Rect.fromLTRB(_torsoLeft, _waist, _torsoRight, _hip)),
    _tile('Pelvis',
        const Rect.fromLTRB(_torsoLeft, _hip, _torsoRight, _crotch)),
    _tile('Right Leg',
        const Rect.fromLTRB(_torsoLeft, _crotch, _midline, _ankle)),
    _tile('Left Leg',
        const Rect.fromLTRB(_midline, _crotch, _torsoRight, _ankle)),
  ];

  /// Posterior figure: drawn as if standing BEHIND the patient, so the
  /// viewer's left is the patient's LEFT — the mirror of [_anterior].
  /// Midline regions are symmetric about x = 100 and need no adjustment.
  static final List<BodyMapRegion> _posterior = [
    _tile('Occiput / Neck',
        const Rect.fromLTRB(_torsoLeft, 0, _torsoRight, _shoulder)),
    _tile('Left Post. Arm',
        const Rect.fromLTRB(_limbLeft, _shoulder, _torsoLeft, _armBottom)),
    _tile('Right Post. Arm',
        const Rect.fromLTRB(_torsoRight, _shoulder, _limbRight, _armBottom)),
    _tile('Upper Back',
        const Rect.fromLTRB(_torsoLeft, _shoulder, _torsoRight, _waist)),
    _tile('Lower Back',
        const Rect.fromLTRB(_torsoLeft, _waist, _torsoRight, _hip)),
    _tile('Buttocks',
        const Rect.fromLTRB(_torsoLeft, _hip, _torsoRight, _crotch)),
    _tile('Left Post. Leg',
        const Rect.fromLTRB(_torsoLeft, _crotch, _midline, _ankle)),
    _tile('Right Post. Leg',
        const Rect.fromLTRB(_midline, _crotch, _torsoRight, _ankle)),
  ];

  /// How far the drawn outline sits inside its tile, so neighbouring regions
  /// read as separate shapes while the gap between them stays tappable.
  static const double _drawInset = 2;

  static BodyMapRegion _tile(String name, Rect tile) => BodyMapRegion(
        name: name,
        tile: tile,
        path: Path()
          ..addRRect(RRect.fromRectAndRadius(
            tile.deflate(_drawInset),
            const Radius.circular(12),
          )),
      );

  static BodyMapRegion _oval(String name, Rect tile, Rect oval) =>
      BodyMapRegion(name: name, tile: tile, path: Path()..addOval(oval));

  /// The smallest dimension of any region on either figure, in logical
  /// units. Scaling is uniform, so this single number — not the narrowest
  /// width alone — governs how large the figure must be drawn for every
  /// region to be reliably hittable with gloves on.
  static final double narrowestRegionExtent = [..._anterior, ..._posterior]
      .map((r) => math.min(r.tile.width, r.tile.height))
      .reduce(math.min);

  /// The figure width at which every region is at least [minTouchTarget] in
  /// both axes.
  static double figureWidthForTouchTarget(double minTouchTarget) =>
      logicalSize.width * minTouchTarget / narrowestRegionExtent;

  /// Regions for the current view, in hit-test order.
  List<BodyMapRegion> regions() => isPosterior ? _posterior : _anterior;

  /// Hit-test a point in logical coordinates; returns the region name or null.
  static String? regionAt(Offset logicalPosition, bool isPosterior) {
    final list = isPosterior ? _posterior : _anterior;
    for (final region in list) {
      if (region.tile.contains(logicalPosition)) return region.name;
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
        _paintGlyph(
          canvas,
          '!',
          region.tile.center,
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
