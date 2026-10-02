import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/lab_test_picker.dart';

/// Choosing a lab order's tests: a search that also takes a test the
/// catalogue does not list, what is chosen (removable), and the catalogue a
/// category at a time - where it was every test at once in small print, and
/// a test typed in showed nowhere once added.
void main() {
  const options = [
    LabTestOption(name: 'CBC', category: 'Hematology'),
    LabTestOption(name: 'Blood Smear', category: 'Hematology'),
    LabTestOption(name: 'Potassium', category: 'Chemistry'),
    LabTestOption(name: 'Lactate', category: 'Chemistry'),
    LabTestOption(name: 'Viral Load', category: 'Chemistry', isSendOut: true),
  ];

  Future<List<String>> pump(
    WidgetTester tester, {
    List<String>? selected,
    Size size = const Size(800, 900),
    double textScale = 1,
  }) async {
    final chosen = selected ?? <String>[];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: StatefulBuilder(
            builder: (context, setState) => LabTestPicker(
              options: options,
              selected: chosen,
              onToggle: (name) => setState(() {
                if (!chosen.remove(name)) chosen.add(name);
              }),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return chosen;
  }

  Finder test(String name) => find.byKey(Key('lab-test-$name'));

  testWidgets('a category at a time, the first to begin with; All for every test',
      (tester) async {
    await pump(tester);
    expect(test('CBC'), findsOneWidget);
    expect(test('Potassium'), findsNothing);

    await tester.tap(find.byKey(const Key('lab-category-Chemistry')));
    await tester.pumpAndSettle();
    expect(test('CBC'), findsNothing);
    expect(test('Potassium'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lab-category-all')));
    await tester.pumpAndSettle();
    expect(test('CBC'), findsOneWidget);
    expect(test('Lactate'), findsOneWidget);
  });

  testWidgets('chosen tests are listed, counted on their category, and removable',
      (tester) async {
    final chosen = await pump(tester);
    await tester.tap(test('CBC'));
    await tester.pumpAndSettle();
    expect(chosen, ['CBC']);
    expect(find.text('Selected (1)'), findsOneWidget);
    expect(find.text('Hematology · 1'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove CBC'));
    await tester.pumpAndSettle();
    expect(chosen, isEmpty);
    expect(find.byKey(const Key('lab-test-selected')), findsNothing);
  });

  testWidgets('the search finds a test in any category', (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const Key('lab-test-search')), 'lact');
    await tester.pumpAndSettle();
    expect(test('Lactate'), findsOneWidget);
    expect(test('CBC'), findsNothing);
    expect(find.byKey(const Key('lab-test-categories')), findsNothing,
        reason: 'the search spans them all');
  });

  testWidgets('a test the catalogue does not list is added from the search, and shown',
      (tester) async {
    final chosen = await pump(tester);
    await tester.enterText(find.byKey(const Key('lab-test-search')), 'Ferritin');
    await tester.pumpAndSettle();
    expect(find.text('No test in the catalogue matches "Ferritin".'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lab-test-add-typed')));
    await tester.pumpAndSettle();
    expect(chosen, ['Ferritin']);
    expect(find.byKey(const Key('lab-selected-Ferritin')), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('Enter on a listed name chooses that test, as the catalogue spells it',
      (tester) async {
    final chosen = await pump(tester);
    await tester.enterText(find.byKey(const Key('lab-test-search')), 'potassium');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(chosen, ['Potassium']);
  });

  testWidgets('a send-out test says so', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('lab-category-Chemistry')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Send-out: processed at another laboratory'), findsOneWidget);
  });

  testWidgets('fits a phone at twice the text size, long names wrapping', (tester) async {
    await pump(
      tester,
      selected: ['Urine Culture & Sensitivity with Antibiogram'],
      size: const Size(360, 1200),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Urine Culture & Sensitivity with Antibiogram'), findsOneWidget);
  });
}
