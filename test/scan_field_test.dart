import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/scan_field.dart';

// The camera cannot be driven in a widget test, and that is the point worth
// testing anyway: every scan has a keyboard beside it, because a torn label or
// a dead camera must not stop a transfusion.

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required Future<String?> Function(String) onSubmitted,
    String? confirmation,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScanField(
          label: 'Unit',
          helperText: 'Scan the bag, or type it',
          confirmation: confirmation,
          onSubmitted: onSubmitted,
        ),
      ),
    ));
  }

  testWidgets('a typed value reaches the caller', (tester) async {
    final seen = <String>[];
    await pump(tester, onSubmitted: (v) async {
      seen.add(v);
      return null;
    });
    await tester.enterText(find.byKey(const Key('scan-input-Unit')), ' DIN-1 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(seen, ['DIN-1'], reason: 'trimmed, as scanned codes arrive padded');
  });

  testWidgets('the caller refuses it in its own words', (tester) async {
    await pump(tester,
        onSubmitted: (v) async => 'That is not a unit issued for this patient.');
    await tester.enterText(find.byKey(const Key('scan-input-Unit')), 'WRONG');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('That is not a unit issued for this patient.'),
        findsOneWidget);
  });

  testWidgets('an empty entry is refused rather than passed on', (tester) async {
    var called = false;
    await pump(tester, onSubmitted: (v) async {
      called = true;
      return null;
    });
    await tester.enterText(find.byKey(const Key('scan-input-Unit')), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(called, isFalse);
    expect(find.textContaining('Scan or type'), findsOneWidget);
  });

  testWidgets('an accepted value can be confirmed back to the nurse',
      (tester) async {
    await pump(tester,
        onSubmitted: (v) async => null,
        confirmation: 'Wristband matches Amal Haddad');
    expect(find.text('Wristband matches Amal Haddad'), findsOneWidget);
  });

  testWidgets('the keyboard is always there, camera or not', (tester) async {
    await pump(tester, onSubmitted: (v) async => null);
    expect(find.byKey(const Key('scan-input-Unit')), findsOneWidget);
    expect(find.byKey(const Key('scan-button-Unit')), findsOneWidget);
  });
}
