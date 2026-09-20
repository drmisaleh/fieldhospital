import 'dart:math' as math;
import 'dart:ui';

import 'body_map_painter.dart';
import 'svg_path.dart';

/// Geometry for the detailed injury map: turning what somebody drew into
/// something worth storing.
class InjuryGeometry {
  InjuryGeometry._();

  /// Reduces a freehand stroke to the vertices that carry its shape.
  ///
  /// Ramer–Douglas–Peucker. A raw stroke is hundreds of points sampled by the
  /// framerate, which says nothing clinical and would grow the record without
  /// bound; [tolerance] is in the figure's own units.
  static List<Offset> simplify(List<Offset> points, {double tolerance = 2.0}) {
    if (points.length < 3) return List.of(points);
    final keep = List<bool>.filled(points.length, false);
    keep[0] = true;
    keep[points.length - 1] = true;
    _simplifyInto(points, 0, points.length - 1, tolerance, keep);
    return [
      for (var i = 0; i < points.length; i++)
        if (keep[i]) points[i],
    ];
  }

  static void _simplifyInto(List<Offset> pts, int first, int last,
      double tolerance, List<bool> keep) {
    if (last <= first + 1) return;
    var worst = 0.0;
    var index = first;
    for (var i = first + 1; i < last; i++) {
      final d = _perpendicularDistance(pts[i], pts[first], pts[last]);
      if (d > worst) {
        worst = d;
        index = i;
      }
    }
    if (worst <= tolerance) return;
    keep[index] = true;
    _simplifyInto(pts, first, index, tolerance, keep);
    _simplifyInto(pts, index, last, tolerance, keep);
  }

  static double _perpendicularDistance(Offset p, Offset a, Offset b) {
    final dx = b.dx - a.dx, dy = b.dy - a.dy;
    final lenSq = dx * dx + dy * dy;
    if (lenSq == 0) return (p - a).distance;
    final t = (((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / lenSq)
        .clamp(0.0, 1.0);
    return (p - Offset(a.dx + t * dx, a.dy + t * dy)).distance;
  }

  /// What fraction of each fine region [area] covers, keyed by region code.
  ///
  /// This is what a %TBSA calculation reads: a burn drawn across the chest
  /// and the upper arm contributes to each in proportion to how much of it
  /// is covered, rather than counting as a whole region of either.
  ///
  /// Sampled on a grid rather than computed exactly — region polygons are
  /// concave and a drawn area is arbitrary, so an exact intersection is a
  /// lot of machinery for a number that is clinically an estimate anyway.
  static Map<String, double> coverage(
    List<Offset> area,
    bool isPosterior, {
    int samplesPerAxis = 24,
  }) {
    if (area.length < 3) return const {};
    final result = <String, double>{};
    for (final region in BodyMapPainter.regionsFor(isPosterior)) {
      final bounds = _bounds(region.polygon);
      if (bounds.isEmpty) continue;
      var inRegion = 0, inBoth = 0;
      for (var i = 0; i < samplesPerAxis; i++) {
        final x = bounds.left + bounds.width * (i + 0.5) / samplesPerAxis;
        for (var j = 0; j < samplesPerAxis; j++) {
          final y = bounds.top + bounds.height * (j + 0.5) / samplesPerAxis;
          final p = Offset(x, y);
          if (!polygonContains(region.polygon, p)) continue;
          inRegion++;
          if (polygonContains(area, p)) inBoth++;
        }
      }
      if (inRegion == 0 || inBoth == 0) continue;
      result[region.region.code] = inBoth / inRegion;
    }
    return result;
  }

  /// The fine region a mark sits on, or the nearest one.
  static String? regionCodeAt(Offset logical, bool isPosterior) =>
      BodyMapPainter.regionAt(logical, isPosterior)?.region.code;

  static Rect _bounds(List<Offset> pts) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final p in pts) {
      minX = math.min(minX, p.dx);
      minY = math.min(minY, p.dy);
      maxX = math.max(maxX, p.dx);
      maxY = math.max(maxY, p.dy);
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  /// Converts figure coordinates to the normalised 0..1 an injury stores.
  static Offset normalise(Offset logical, bool isPosterior) {
    final size = BodyMapPainter.sizeOf(isPosterior);
    return Offset(logical.dx / size.width, logical.dy / size.height);
  }

  /// The inverse of [normalise].
  static Offset denormalise(Offset normalised, bool isPosterior) {
    final size = BodyMapPainter.sizeOf(isPosterior);
    return Offset(normalised.dx * size.width, normalised.dy * size.height);
  }
}
