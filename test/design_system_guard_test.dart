import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'design_system_counts.dart';

/// No file under lib/ui gains a hard-coded colour, font size or corner
/// radius. Those come from the design system (docs/design_system.md):
/// `context.colors`, `context.text` / `AppTypography`, `AppRadius`.
///
/// The screens written before the design system still carry theirs; the
/// baseline freezes each file's count, so a file can only lose literals, and
/// a new file starts at none. After migrating a screen, lower its allowance
/// with `dart run tool/design_system_baseline.dart`.
void main() {
  test('no screen adds a hard-coded colour, font size or radius', () {
    final raw = jsonDecode(File(baselinePath).readAsStringSync()) as Map<String, dynamic>;
    final baseline = {
      for (final e in raw.entries) e.key: LiteralCounts.fromJson(e.value as Map<String, dynamic>),
    };
    final grew = <String>[];
    for (final e in scanUi().entries) {
      final allowed = baseline[e.key] ?? const LiteralCounts(0, 0, 0);
      final now = e.value;
      void check(String what, int has, int may) {
        if (has > may) grew.add('${e.key}: $has $what (allowed $may)');
      }

      check('colour literals', now.colours, allowed.colours);
      check('fontSize literals', now.fontSizes, allowed.fontSizes);
      check('radius literals', now.radii, allowed.radii);
    }
    expect(
      grew,
      isEmpty,
      reason: 'Use design tokens instead of literals (docs/design_system.md): '
          'context.colors.*, context.text.* / AppTypography.*, AppRadius.*.',
    );
  });

  test('the design system components themselves use no literals', () {
    final own = scanUi('lib/ui/design_system');
    expect(own.keys, isEmpty, reason: 'Components must be built from tokens.');
  });
}
