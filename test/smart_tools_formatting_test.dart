// Formatting buttons, and the toggles behind them.
//
// The buttons are a shortcut for typing the markers, so what a button does
// must be exactly what typing the characters does — and pressing it twice must
// give back what you started with. A "toggle" that only ever wraps produces
// ****text**** on the second press, which is the bug worth testing against.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

SmartTextEditingController withSelection(String text, int start, int end) {
  final c = SmartTextEditingController(text: text);
  c.selection = TextSelection(baseOffset: start, extentOffset: end);
  return c;
}

void main() {
  group('emphasis toggles rather than accumulates', () {
    test('bold wraps, then unwraps', () {
      final c = withSelection('Patient is stable', 11, 17);

      c.toggleBold();
      expect(c.text, 'Patient is **stable**');
      expect(c.text.substring(c.selection.start, c.selection.end), 'stable');

      c.toggleBold();
      expect(c.text, 'Patient is stable');
    });

    test('markers just outside the selection are found', () {
      // Double-clicking a bold word selects the word, not the asterisks.
      final c = withSelection('Patient is **stable** today', 13, 19);
      c.toggleBold();
      expect(c.text, 'Patient is stable today');
    });

    test('italicising a bold run does not demote it', () {
      final c = withSelection('**stable**', 0, 10);
      c.toggleItalic();
      // A single * must not strip one asterisk from each end.
      expect(c.text, '***stable***');
    });

    test('highlight, subscript and superscript wrap, then unwrap', () {
      final c = withSelection('Allergic to penicillin', 12, 22);
      c.toggleHighlight();
      expect(c.text, 'Allergic to ==penicillin==');
      c.toggleHighlight();
      expect(c.text, 'Allergic to penicillin');

      final h = withSelection('H2O', 1, 2);
      h.toggleSubscript();
      expect(h.text, 'H~2~O');
      h.toggleSubscript();
      expect(h.text, 'H2O');

      final m = withSelection('5 m2', 3, 4);
      m.toggleSuperscript();
      expect(m.text, '5 m^2^');
      m.toggleSuperscript();
      expect(m.text, '5 m2');
    });

    test('a collapsed caret formats nothing', () {
      final c = withSelection('Patient is stable', 5, 5);
      c.toggleBold();
      expect(c.text, 'Patient is stable');
    });
  });

  group('line prefixes apply to every line touched', () {
    test('bullets every selected line, then removes them', () {
      final c = withSelection('Mobilising\nEating\nSleeping', 0, 25);

      c.toggleBulletList();
      expect(c.text, '- Mobilising\n- Eating\n- Sleeping');

      c.toggleBulletList();
      expect(c.text, 'Mobilising\nEating\nSleeping');
    });

    test('numbering counts up', () {
      final c = withSelection('First\nSecond\nThird', 0, 18);
      c.toggleNumberedList();
      expect(c.text, '1. First\n2. Second\n3. Third');
    });

    test('a heading replaces an existing one rather than stacking', () {
      final c = withSelection('# Assessment', 0, 12);
      c.toggleHeading(2);
      // insertPrefix alone would give "## # Assessment".
      expect(c.text, '## Assessment');
    });

    test('switching list type does not leave both markers', () {
      final c = withSelection('- Mobilising', 0, 12);
      c.toggleNumberedList();
      expect(c.text, '1. Mobilising');
    });

    test('a collapsed caret still formats its own line', () {
      final c = withSelection('Mobilising', 4, 4);
      c.toggleBulletList();
      expect(c.text, '- Mobilising');
    });

    test('blank lines are not bulleted and do not block the toggle', () {
      final c = withSelection('- One\n\n- Two', 0, 12);
      c.toggleBulletList();
      expect(c.text, 'One\n\nTwo');
    });
  });

  group('a table goes in as its own block', () {
    test('inserted mid-sentence it still starts its own line', () {
      final c = withSelection('Findings today', 14, 14);
      c.insertTable();

      expect(c.text, startsWith('Findings today\n\n|'));
      expect(c.text, contains('|---|---|'));
    });

    test('into an empty note it adds no leading blank lines', () {
      final c = withSelection('', 0, 0);
      c.insertTable();
      expect(c.text, startsWith('| Column |'));
    });
  });

  group('formatting leaves the smart tools working', () {
    test('a SmartList is not disturbed by bolding around it', () {
      final c = withSelection('Wound is {clean|discharging} today', 0, 8);
      c.toggleBold();
      expect(c.text, '**Wound is** {clean|discharging} today');
    });

    test('the caret is left in the text, not reset to the start', () {
      final c = withSelection('Patient is stable', 11, 17);
      c.toggleBold();
      expect(c.selection.start, greaterThan(0));
      expect(c.selection.isValid, isTrue);
    });
  });
}
