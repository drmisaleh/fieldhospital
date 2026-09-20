import 'dart:ui';

/// Parsers for the path syntax the generated body-map geometry uses.
///
/// Deliberately not a general SVG implementation: the source figure uses only
/// absolute `M`, `L`, `C` and `Z`, and tool/gen_body_geometry.py fails loudly
/// on anything else, so there is nothing else to support.
class SvgPath {
  SvgPath._();

  static final RegExp _token = RegExp(r'([MLCZ])|(-?\d+\.?\d*)');

  /// Builds a [Path], including the cubic curves the body outline uses.
  static Path parse(String d) {
    final path = Path();
    _walk(d, (cmd, nums) {
      switch (cmd) {
        case 'M':
          path.moveTo(nums[0], nums[1]);
          for (var i = 2; i + 1 < nums.length; i += 2) {
            path.lineTo(nums[i], nums[i + 1]);
          }
        case 'L':
          for (var i = 0; i + 1 < nums.length; i += 2) {
            path.lineTo(nums[i], nums[i + 1]);
          }
        case 'C':
          for (var i = 0; i + 5 < nums.length; i += 6) {
            path.cubicTo(nums[i], nums[i + 1], nums[i + 2], nums[i + 3],
                nums[i + 4], nums[i + 5]);
          }
        case 'Z':
          path.close();
      }
    });
    return path;
  }

  /// Collects the vertices of a straight-edged path.
  ///
  /// The hit regions are polygons, which makes containment and distance
  /// cheap to compute directly — [Path.contains] would do the first but not
  /// the second, and the second is what removes dead zones from the map.
  static List<Offset> parsePolygon(String d) {
    final points = <Offset>[];
    _walk(d, (cmd, nums) {
      if (cmd == 'C') {
        throw FormatException('parsePolygon: curve in a hit region: $d');
      }
      for (var i = 0; i + 1 < nums.length; i += 2) {
        points.add(Offset(nums[i], nums[i + 1]));
      }
    });
    return points;
  }

  static void _walk(String d, void Function(String cmd, List<double> nums) emit) {
    String? cmd;
    var nums = <double>[];
    for (final m in _token.allMatches(d)) {
      final letter = m.group(1);
      if (letter != null) {
        if (cmd != null) emit(cmd, nums);
        cmd = letter;
        nums = <double>[];
      } else {
        nums.add(double.parse(m.group(2)!));
      }
    }
    if (cmd != null) emit(cmd, nums);
  }
}

/// Whether [p] is inside the polygon [v], by the even-odd ray rule.
bool polygonContains(List<Offset> v, Offset p) {
  var inside = false;
  for (var i = 0, j = v.length - 1; i < v.length; j = i++) {
    final a = v[i], b = v[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) &&
        p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

/// Distance from [p] to the nearest edge of polygon [v]. Zero inside it.
double polygonDistance(List<Offset> v, Offset p) {
  if (polygonContains(v, p)) return 0;
  var best = double.infinity;
  for (var i = 0, j = v.length - 1; i < v.length; j = i++) {
    final d = _segmentDistance(p, v[j], v[i]);
    if (d < best) best = d;
  }
  return best;
}

double _segmentDistance(Offset p, Offset a, Offset b) {
  final dx = b.dx - a.dx, dy = b.dy - a.dy;
  final lenSq = dx * dx + dy * dy;
  if (lenSq == 0) return (p - a).distance;
  var t = ((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / lenSq;
  t = t.clamp(0.0, 1.0);
  return (p - Offset(a.dx + t * dx, a.dy + t * dy)).distance;
}
