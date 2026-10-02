import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// A picked chip went first to the scheme's selected colour - the base
/// scheme's bright teal, 03DAC6 - and only then faded to its own. These pin
/// that a chip is its colour from the first frame, picked or let go, and
/// that no chip goes back to the selectedColor that did it.
void main() {
  Future<void> pumpChip(
    WidgetTester tester,
    ThemeData theme, {
    WidgetStateProperty<Color?> Function(BuildContext)? fill,
  }) async {
    var selected = false;
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Center(
          child: StatefulBuilder(
            builder: (context, setState) => ChoiceChip(
              label: const Text('Chip'),
              selected: selected,
              color: fill?.call(context),
              onSelected: (on) => setState(() => selected = on),
            ),
          ),
        ),
      ),
    ));
  }

  Color? fillOf(WidgetTester tester) {
    final ink = tester.widget<Ink>(
      find.descendant(of: find.byType(ChoiceChip), matching: find.byType(Ink)).first,
    );
    return (ink.decoration! as ShapeDecoration).color;
  }

  Future<void> expectEveryFrame(WidgetTester tester, Color? expected, String what) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      // As drawn: the chip still lerps a colour to itself, off in the last
      // decimal of a channel.
      expect(fillOf(tester)?.toARGB32(), expected?.toARGB32(), reason: '$what, frame $i');
    }
  }

  for (final (name, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('a chip given AppChip.fill is its colour from the first frame ($name)',
        (tester) async {
      const picked = Color(0xFF475569);
      const unpicked = Color(0xFFF1F5F9);
      await pumpChip(
        tester,
        theme,
        fill: (context) => AppChip.fill(context, selected: picked, unselected: unpicked),
      );
      expect(fillOf(tester), unpicked);

      await tester.tap(find.byType(ChoiceChip));
      await expectEveryFrame(tester, picked, 'picked');
      await tester.tap(find.byType(ChoiceChip));
      await expectEveryFrame(tester, unpicked, 'let go');
    });

    testWidgets('a chip in the theme\'s colours is the selected tint from the first frame ($name)',
        (tester) async {
      await pumpChip(tester, theme);
      await tester.tap(find.byType(ChoiceChip));
      await expectEveryFrame(tester, theme.extension<AppColors>()!.selected, 'picked');
    });

    testWidgets('a filled chip still shows the hover ($name)', (tester) async {
      const picked = Color(0xFFD97706);
      await pumpChip(tester, theme, fill: (context) => AppChip.fill(context, selected: picked));
      await tester.tap(find.byType(ChoiceChip));
      await tester.pumpAndSettle();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byType(ChoiceChip)));
      await tester.pumpAndSettle();
      expect(fillOf(tester), Color.alphaBlend(theme.hoverColor, picked));
    });
  }

  test('no chip is given a selectedColor', () {
    // A chip's selectedColor is where the fade starts from the scheme's own
    // colour; AppChip.fill, given to its color, has no fade.
    final chip = RegExp(r'\b(ChoiceChip|FilterChip|InputChip|RawChip)\s*\(');
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final m in chip.allMatches(source)) {
        if (_topLevelArgs(source, m.end - 1).contains('selectedColor')) {
          final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
          offenders.add('${file.path}:$line');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Give these chips color: AppChip.fill(...)');
  });
}

/// The names of the named arguments of the call whose `(` is at [open].
Set<String> _topLevelArgs(String s, int open) {
  final names = <String>{};
  final name = RegExp(r'\s*(\w+)\s*:');
  var depth = 0;
  var argStart = open + 1;
  for (var i = open; i < s.length; i++) {
    final c = s[i];
    if (c == "'" || c == '"') {
      // Skip a string; an escape skips the next character.
      final quote = c;
      i++;
      while (i < s.length && s[i] != quote) {
        if (s[i] == r'\') i++;
        i++;
      }
    } else if (c == '/' && i + 1 < s.length && s[i + 1] == '/') {
      i = s.indexOf('\n', i);
    } else if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      depth--;
      if (depth == 0) {
        final m = name.matchAsPrefix(s, argStart);
        if (m != null) names.add(m.group(1)!);
        return names;
      }
    } else if (c == ',' && depth == 1) {
      final m = name.matchAsPrefix(s, argStart);
      if (m != null) names.add(m.group(1)!);
      argStart = i + 1;
    }
  }
  return names;
}
