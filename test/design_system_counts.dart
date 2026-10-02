import 'dart:io';

/// What the design-system guard counts in a Dart file: the values a screen
/// should take from a token instead of writing out. Shared by
/// `design_system_guard_test.dart` and `tool/design_system_baseline.dart`.
class LiteralCounts {
  final int colours;
  final int fontSizes;
  final int radii;
  const LiteralCounts(this.colours, this.fontSizes, this.radii);

  static final _colour = RegExp(r'Color\(0x[0-9A-Fa-f]{8}\)|Colors\.grey\b');
  static final _fontSize = RegExp(r'fontSize:\s*[0-9]');
  static final _radius = RegExp(r'(?:BorderRadius|Radius)\.circular\(\s*[0-9]');

  factory LiteralCounts.of(String source) => LiteralCounts(
        _colour.allMatches(source).length,
        _fontSize.allMatches(source).length,
        _radius.allMatches(source).length,
      );

  factory LiteralCounts.fromJson(Map<String, dynamic> json) => LiteralCounts(
        json['colours'] as int? ?? 0,
        json['fontSizes'] as int? ?? 0,
        json['radii'] as int? ?? 0,
      );

  Map<String, int> toJson() => {
        if (colours > 0) 'colours': colours,
        if (fontSizes > 0) 'fontSizes': fontSizes,
        if (radii > 0) 'radii': radii,
      };

  bool get isZero => colours == 0 && fontSizes == 0 && radii == 0;
}

/// The files the guard covers: every screen and widget under `lib/ui`.
/// The theme itself (`lib/app/theme`) is where the literals belong.
Map<String, LiteralCounts> scanUi([String root = 'lib/ui']) {
  final result = <String, LiteralCounts>{};
  final files = Directory(root)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final counts = LiteralCounts.of(file.readAsStringSync());
    if (!counts.isZero) result[file.path.replaceAll(r'\', '/')] = counts;
  }
  return result;
}

const baselinePath = 'test/design_system_baseline.json';
