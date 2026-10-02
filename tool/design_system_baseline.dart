// Writes test/design_system_baseline.json: how many hard-coded colours, font
// sizes and radii each file under lib/ui has today. Run it after moving a
// screen onto design tokens, to lower that screen's allowance:
//
//   dart run tool/design_system_baseline.dart
//
// Raising a count here to let a new literal in defeats the guard; use a
// token, or add one to lib/app/theme, instead. See docs/design_system.md.
import 'dart:convert';
import 'dart:io';

import '../test/design_system_counts.dart';

void main() {
  final counts = scanUi();
  final json = const JsonEncoder.withIndent('  ').convert({
    for (final e in counts.entries) e.key: e.value.toJson(),
  });
  File(baselinePath).writeAsStringSync('$json\n');
  final total = counts.values.fold<int>(0, (s, c) => s + c.colours + c.fontSizes + c.radii);
  stdout.writeln('Wrote $baselinePath: ${counts.length} files, $total literals.');
}
