import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/enter_outside_lab_dialog.dart';

LabResult value({
  String code = 'hb',
  double numeric = 12,
  bool isExternal = false,
}) =>
    LabResult(
      id: '',
      actionId: '',
      patientId: 'p1',
      encounterId: 'e1',
      componentCode: code,
      componentName: 'Haemoglobin',
      numericValue: numeric,
      textValue: '$numeric',
      reportedAt: DateTime(2026, 9, 1),
      createdAt: DateTime(2026, 9, 1),
      isExternal: isExternal,
      externalFacility: isExternal ? 'District General Hospital' : null,
      externalCollectedAt: isExternal ? DateTime(2026, 9, 1) : null,
    );

/// Haemoglobin with a neonatal band (0-28 days) that an infant's differs from.
const _hb = LabTest(
  id: 'lt_hb',
  code: 'HB',
  name: 'Haemoglobin',
  category: 'Haematology',
  components: [
    LabTestComponent(
      id: 'cmp_hb',
      labTestId: 'lt_hb',
      code: 'hb',
      name: 'Haemoglobin',
      unit: 'g/dL',
      refRangeLow: 9,
      refRangeHigh: 14,
      ranges: [
        LabReferenceRange(
          id: 'band_neonate',
          componentId: 'cmp_hb',
          label: 'Neonate',
          minAgeDays: 0,
          maxAgeDays: 28,
          low: 14,
          high: 24,
        ),
      ],
    ),
  ],
);

void main() {
  group('saving', () {
    test('the mock refuses what the database function refuses', () async {
      final db = MockDatabaseService();
      Future<String> record({
        String facility = 'District General Hospital',
        DateTime? at,
        List<LabResult>? results,
      }) =>
          db.recordOutsideLabResults(
            patientId: 'p1',
            encounterId: 'e1',
            externalFacility: facility,
            externalCollectedAt: at ?? DateTime.now().subtract(const Duration(days: 2)),
            tests: ['Haemoglobin'],
            results: results ?? [value()],
          );

      await expectLater(record(facility: '  '), throwsStateError);
      await expectLater(
        record(at: DateTime.now().add(const Duration(hours: 1))),
        throwsStateError,
      );
      await expectLater(record(results: const []), throwsStateError);
    });

    test('a value is charted when drawn and says when it was entered', () async {
      final db = MockDatabaseService();
      final drawn = DateTime.now().subtract(const Duration(days: 3));
      final id = await db.recordOutsideLabResults(
        patientId: 'p1',
        encounterId: 'e1',
        externalFacility: 'District General Hospital',
        externalCollectedAt: drawn,
        tests: ['Haemoglobin'],
        results: [value()],
      );

      final saved = (await db.getLabResultsForPatientStream('p1').first)
          .where((r) => r.actionId == id)
          .single;
      expect(saved.isExternal, isTrue);
      expect(saved.reportedAt, drawn);
      expect(saved.createdAt.difference(DateTime.now()).inMinutes.abs(), lessThan(1));
    });

    test('only an outside result sends the outside columns', () {
      expect(value().toMap().keys, isNot(contains('is_external')));
      expect(value().toMap().keys, isNot(contains('external_facility')));
      final outside = value(isExternal: true).toMap();
      expect(outside['is_external'], isTrue);
      expect(outside['external_facility'], 'District General Hospital');
    });
  });

  test('an outside order is not the laboratory\'s work', () {
    LabActionOrder order(String id, {bool external = false}) => LabActionOrder(
          id: id,
          patientId: 'p1',
          encounterId: 'e1',
          planId: 'plan1',
          createdAt: DateTime(2026, 9, 1),
          updatedAt: DateTime(2026, 9, 1),
          status: 'completed',
          tests: const ['Haemoglobin'],
          completedAt: DateTime(2026, 9, 1),
          isExternal: external,
        );
    final items = LabWorklist.build(
      requests: [order('bench'), order('outside', external: true)],
    );
    expect(items.map((i) => i.request.id), ['bench']);
  });

  group('the dialog', () {
    late MockDatabaseService db;
    final today = DateTime.now();
    final born = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 40));

    Future<void> pumpDialog(
      WidgetTester tester, {
      List<LabTest> catalog = const [_hb],
      Size size = const Size(1200, 1600),
      double scale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      db = MockDatabaseService();
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: EnterOutsideLabDialog(
            patient: Patient(
              id: 'p1',
              name: 'Baby Test',
              dateOfBirth: born,
              nationalId: 'N1',
              gender: Gender.female,
              phoneNumbers: const [],
              createdAt: born,
              updatedAt: born,
            ),
            encounter: ClinicalService(
              id: 'e1',
              patientId: 'p1',
              type: ServiceType.admission,
              timestamp: today,
            ),
            catalog: catalog,
            database: db,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<List<LabResult>> saved() async =>
        (await db.getLabResultsForPatientStream('p1').first).where((r) => r.isExternal).toList();

    Future<void> tapSave(WidgetTester tester) async {
      await tester.tap(find.text('Save Outside Results'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle(const Duration(seconds: 5));
    }

    /// Types [date] into the date picker, then accepts the time it offers.
    Future<void> setCollected(WidgetTester tester, DateTime date) async {
      await tester.tap(find.text('Set Date'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Switch to input'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, DateFormat.yMd().format(date));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    testWidgets('chooses no test and no collection time for the user', (tester) async {
      await pumpDialog(tester);
      expect(find.text('Choose the test'), findsOneWidget);
      expect(find.byKey(const Key('outside-lab-collected-unset')), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'District General Hospital');
      await tapSave(tester);
      expect(await saved(), isEmpty, reason: 'no collection time was chosen');
    });

    testWidgets('flags at the age the specimen was drawn, once the units are checked',
        (tester) async {
      await pumpDialog(tester);
      await tester.enterText(find.byType(TextField).first, 'District General Hospital');
      // Drawn at 10 days old, a neonate; the patient is an infant today.
      await setCollected(tester, born.add(const Duration(days: 10)));

      await tester.tap(find.byKey(const Key('outside-lab-test')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Haemoglobin (Haematology)').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.ancestor(of: find.text('g/dL'), matching: find.byType(TextField)),
          matching: find.byType(EditableText),
        ),
        '12',
      );
      await tester.pumpAndSettle();

      // The unit has not been checked yet.
      await tapSave(tester);
      expect(await saved(), isEmpty);

      await tester.tap(find.byKey(const Key('outside-lab-units-confirmed')));
      await tester.pumpAndSettle();
      await tapSave(tester);

      final results = await saved();
      expect(results, hasLength(1));
      // 12 g/dL is low for a neonate (14-24), normal for an infant (9-14).
      expect(results.single.flag, LabResultFlag.low);
      expect(results.single.reportedAt.day, born.add(const Duration(days: 10)).day);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('the longest test name fits the picker at ${(scale * 100).round()}% text',
          (tester) async {
        const catalog = BuiltInLabCatalog.standard;
        final longest = catalog.reduce((a, b) =>
            '${a.name} (${a.category})'.length >= '${b.name} (${b.category})'.length ? a : b);
        final label = '${longest.name} (${longest.category})';
        await pumpDialog(tester, catalog: catalog, size: const Size(480, 1600), scale: scale);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.byKey(const Key('outside-lab-test')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('outside-lab-test')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'no overflow');
        // Shown whole once chosen: wrapped, never cut.
        final shown = tester.widget<Text>(find.descendant(
          of: find.byKey(const Key('outside-lab-test')),
          matching: find.text(label),
        ));
        expect(shown.overflow, isNot(TextOverflow.ellipsis));
        expect(shown.maxLines, isNull);
      });
    }

    testWidgets('a value\'s flag is a mark inside its box', (tester) async {
      await pumpDialog(tester);
      await setCollected(tester, born.add(const Duration(days: 10)));
      await tester.tap(find.byKey(const Key('outside-lab-test')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Haemoglobin (Haematology)').last);
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.ancestor(of: find.text('g/dL'), matching: find.byType(TextField)),
        matching: find.byType(EditableText),
      );
      final marker = find.byKey(const Key('outside-lab-flag-hb'));
      final insideBox = find.descendant(
        of: find.ancestor(of: find.text('g/dL'), matching: find.byType(TextField)),
        matching: marker,
      );

      // Low for a neonate: a down caret, in the box, and no chip beside it.
      await tester.enterText(field, '12');
      await tester.pumpAndSettle();
      expect(insideBox, findsOneWidget);
      expect(find.descendant(of: marker, matching: find.byIcon(LucideIcons.chevronDown)), findsOneWidget);
      expect(find.text('Low'), findsNothing);
      expect(tester.widget<Tooltip>(marker).message, 'Low');

      // Normal: the letter N.
      await tester.enterText(field, '18');
      await tester.pumpAndSettle();
      expect(find.descendant(of: marker, matching: find.text('N')), findsOneWidget);
      expect(tester.widget<Tooltip>(marker).message, 'Normal');

      // High: an up caret.
      await tester.enterText(field, '30');
      await tester.pumpAndSettle();
      expect(find.descendant(of: marker, matching: find.byIcon(LucideIcons.chevronUp)), findsOneWidget);

      // Words are not judged: no mark.
      await tester.enterText(field, 'haemolysed');
      await tester.pumpAndSettle();
      expect(marker, findsNothing);
    });

    testWidgets('an unlisted test is flagged by the report, never assumed normal',
        (tester) async {
      await pumpDialog(tester, catalog: const []);
      await tester.enterText(find.byType(TextField).first, 'District General Hospital');
      await setCollected(tester, today.subtract(const Duration(days: 1)));
      await tester.enterText(find.widgetWithText(TextField, 'Test Name *'), 'Ferritin');
      await tester.enterText(find.widgetWithText(TextField, 'Result Value *'), '900');
      await tester.pumpAndSettle();

      // No range and no flag: refused.
      await tapSave(tester);
      expect(await saved(), isEmpty);

      await tester.tap(find.byKey(const Key('outside-lab-custom-flag-abnormal')));
      await tester.pumpAndSettle();
      await tapSave(tester);
      expect((await saved()).single.flag, LabResultFlag.abnormal);
    });
  });
}
