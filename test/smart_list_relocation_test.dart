import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_list_parser.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

/// The picker's choice goes where the placeholder is now, not where it was
/// when the picker opened.
void main() {
  test('a placeholder that moved is still replaced in the right place', () {
    final c = SmartTextEditingController(text: 'Chest {clear|crackles} today.');
    final match = SmartListParser.findNext(c.text, 0)!;
    // Dictation lands ahead of it while the picker is open.
    c.text = 'Afebrile. Chest {clear|crackles} today.';
    expect(c.replaceSmartList(match, 'clear'), isTrue);
    expect(c.text, 'Afebrile. Chest clear today.');
  });

  test('a placeholder that is gone is left alone', () {
    final c = SmartTextEditingController(text: 'Chest {clear|crackles} today.');
    final match = SmartListParser.findNext(c.text, 0)!;
    c.text = 'Chest clear on auscultation today.';
    expect(c.replaceSmartList(match, 'crackles'), isFalse);
    expect(c.text, 'Chest clear on auscultation today.');
  });
}
