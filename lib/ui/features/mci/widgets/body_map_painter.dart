import 'package:flutter/material.dart';

import '../../../../data/models/body_region.dart';
import '../../../../data/models/mci_intake.dart';
import 'body_map_geometry.dart';
import 'svg_path.dart';

/// One fine region of the figure, with the geometry to draw and test it.
class BodyMapRegion {
  /// The catalogue entry, e.g. 'anterior.shoulder.right'.
  final BodyRegion region;

  /// Vertices, in the figure's own coordinate box.
  final List<Offset> polygon;

  BodyMapRegion(this.region, this.polygon);

  /// The coarse zone this rolls up to — what rapid intake records.
  BodyRegion get zone => BodyRegions.zoneOf(region.code)!;
}

/// Draws the anatomical figure and resolves taps to a coarse zone.
///
/// Rapid intake works in zones, not fine regions: the fine ones are far too
/// narrow to hit with gloves on — see BodyMapPainter.zoneAt. They are still
/// what gets hit-tested, because they are where the body actually is; the
/// answer is just rolled up to the zone.
class BodyMapPainter extends CustomPainter {
  final bool isPosterior;

  /// Injuries by coarse zone code.
  final Map<String, List<AnatomicalInjury>> injuriesByZone;

  /// Zone code currently being picked, if any.
  final String? selectedZone;

  final String _injurySignature;

  /// The user's text size, for the badge counts and the L/R markers. The
  /// figure itself never scales with it. Pass `MediaQuery.textScalerOf`.
  final TextScaler textScaler;

  BodyMapPainter({
    required this.isPosterior,
    required this.injuriesByZone,
    this.selectedZone,
    this.textScaler = TextScaler.noScaling,
  }) : _injurySignature = _signatureOf(injuriesByZone);

  /// How much the user's text size grows the glyphs: 1.0 at 100%.
  double get _textFactor => textScaler.scale(16) / 16;

  static String _signatureOf(Map<String, List<AnatomicalInjury>> byZone) {
    final parts = byZone.entries
        .where((e) => e.value.isNotEmpty)
        .map((e) => '${e.key}=${e.value.length}')
        .toList()
      ..sort();
    return parts.join('|');
  }

  // ---- geometry, parsed once ----------------------------------------------

  static final Map<bool, List<BodyMapRegion>> _regions = {};
  static final Map<bool, Path> _outlines = {};
  static final Map<bool, Map<String, Path>> _zoneFills = {};
  static final Map<bool, Path> _silhouettes = {};

  static List<BodyMapRegion> regionsFor(bool isPosterior) =>
      _regions.putIfAbsent(isPosterior, () {
        final out = <BodyMapRegion>[];
        BodyMapGeometry.regionsOf(isPosterior).forEach((code, d) {
          final region = BodyRegions.byCode(code);
          if (region == null) return;
          out.add(BodyMapRegion(region, SvgPath.parsePolygon(d)));
        });
        return out;
      });

  static Path outlineFor(bool isPosterior) =>
      _outlines.putIfAbsent(isPosterior, () {
        // The outline is an outer contour with an inset one inside it; even-odd
        // fills the band between them and leaves the body transparent, so the
        // zone shading painted underneath shows through.
        return SvgPath.parse(BodyMapGeometry.outlineOf(isPosterior))
          ..fillType = PathFillType.evenOdd;
      });

  /// The body's outer contour.
  ///
  /// The outline is an outer contour followed by an inset one; taking the
  /// first subpath gives the silhouette. Zone shading is clipped to it,
  /// because the hit regions are boxy approximations that otherwise spill
  /// past the body at the armpit and hip.
  static Path silhouetteFor(bool isPosterior) =>
      _silhouettes.putIfAbsent(isPosterior, () {
        final d = BodyMapGeometry.outlineOf(isPosterior);
        final second = d.indexOf('M', 1);
        return SvgPath.parse(second == -1 ? d : d.substring(0, second));
      });

  /// One fillable shape per zone, made of its fine regions.
  static Map<String, Path> zoneFillsFor(bool isPosterior) =>
      _zoneFills.putIfAbsent(isPosterior, () {
        final byZone = <String, Path>{};
        for (final r in regionsFor(isPosterior)) {
          (byZone[r.zone.code] ??= Path()).addPolygon(r.polygon, true);
        }
        return byZone;
      });

  /// The figure's coordinate box.
  static Size sizeOf(bool isPosterior) => BodyMapGeometry.sizeOf(isPosterior);

  // ---- hit testing --------------------------------------------------------

  /// The coarse zone at [logical], in the figure's coordinate box.
  ///
  /// A tap inside the body resolves through the region it landed on. A tap
  /// beside it resolves to the nearest region's zone, so the whitespace
  /// around a limb belongs to that limb and there are no dead zones — which
  /// is what makes a thin anatomical arm hittable with gloves on at all.
  static BodyRegion? zoneAt(Offset logical, bool isPosterior) =>
      regionAt(logical, isPosterior)?.zone;

  /// The fine region at [logical], or the nearest one.
  static BodyMapRegion? regionAt(Offset logical, bool isPosterior) {
    final regions = regionsFor(isPosterior);
    if (regions.isEmpty) return null;
    BodyMapRegion? nearest;
    var best = double.infinity;
    for (final r in regions) {
      final d = polygonDistance(r.polygon, logical);
      if (d == 0) return r;
      if (d < best) {
        best = d;
        nearest = r;
      }
    }
    return nearest;
  }

  // ---- painting -----------------------------------------------------------

  @override
  void paint(Canvas canvas, Size size) {
    final logical = sizeOf(isPosterior);
    canvas.save();
    canvas.scale(size.width / logical.width, size.height / logical.height);

    canvas.save();
    canvas.clipPath(silhouetteFor(isPosterior));
    zoneFillsFor(isPosterior).forEach((code, path) {
      final injured = (injuriesByZone[code] ?? const []).isNotEmpty;
      final selected = code == selectedZone;
      if (!injured && !selected) return;
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.fill
          ..color = injured ? Colors.red.shade300 : Colors.blue.shade200,
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = injured ? Colors.red.shade800 : Colors.blue.shade700,
      );
    });
    canvas.restore();

    canvas.drawPath(
      outlineFor(isPosterior),
      Paint()
        ..style = PaintingStyle.fill
        ..color = Colors.blueGrey.shade700,
    );

    // A count, not a bare '!': a zone with four findings should not look the
    // same as one with a single graze.
    injuriesByZone.forEach((code, injuries) {
      if (injuries.isEmpty) return;
      final path = zoneFillsFor(isPosterior)[code];
      if (path == null) return;
      final visible = Path.combine(
          PathOperation.intersect, path, silhouetteFor(isPosterior));
      final bounds =
          visible.getBounds().isEmpty ? path.getBounds() : visible.getBounds();
      _paintBadge(canvas, bounds.center, injuries.length);
    });

    _paintLateralityMarkers(canvas, logical);
    canvas.restore();
  }

  void _paintBadge(Canvas canvas, Offset centre, int count) {
    // The badge grows with its count's text size; the figure does not.
    final radius = 13.0 * _textFactor;
    canvas.drawCircle(
        centre, radius, Paint()..color = Colors.red.shade900);
    canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white);
    _paintGlyph(canvas, '$count', centre, Colors.white, 16);
  }

  /// Labels the patient's own left and right, so the posterior view's
  /// orientation can't be read the wrong way round.
  void _paintLateralityMarkers(Canvas canvas, Size logical) {
    final colour = Colors.blueGrey.shade500;
    // Inset from the corners in step with the glyphs' text size.
    final f = _textFactor;
    final inset = 10.0 * f;
    _paintGlyph(canvas, isPosterior ? 'L' : 'R',
        Offset(inset, inset + 6 * f), colour, 18);
    _paintGlyph(canvas, isPosterior ? 'R' : 'L',
        Offset(logical.width - inset, inset + 6 * f), colour, 18);
  }

  void _paintGlyph(
      Canvas canvas, String text, Offset centre, Color color, double fontSize) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
            color: color, fontSize: fontSize, fontWeight: FontWeight.w900),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    tp.paint(canvas,
        Offset(centre.dx - tp.width / 2, centre.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(BodyMapPainter oldDelegate) =>
      oldDelegate.isPosterior != isPosterior ||
      oldDelegate.selectedZone != selectedZone ||
      oldDelegate._injurySignature != _injurySignature ||
      oldDelegate.textScaler != textScaler;
}
