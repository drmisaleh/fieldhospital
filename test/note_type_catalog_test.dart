import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/note_type_catalog_panel.dart';

void main() {
  setUp(Get.reset);

  group('ClinicalNoteTypeDefinition', () {
    test('survives a round trip through its map', () {
      const type = ClinicalNoteTypeDefinition(
        id: 'nt_1',
        code: 'transferNote',
        name: 'Transfer Note',
        description: 'Handover on transfer',
        category: 'discharge',
        requiresCosign: true,
        isSensitive: true,
        allowedPermission: 'enter_discharge_summary',
        active: false,
        sortOrder: 140,
      );
      final restored = ClinicalNoteTypeDefinition.fromMap(
        type.toMap(),
        docId: 'nt_1',
      );
      expect(restored.code, 'transferNote');
      expect(restored.name, 'Transfer Note');
      expect(restored.category, 'discharge');
      expect(restored.requiresCosign, isTrue);
      expect(restored.isSensitive, isTrue);
      expect(restored.allowedPermission, 'enter_discharge_summary');
      expect(restored.active, isFalse);
      expect(restored.sortOrder, 140);
    });

    test('a row missing its optional columns reads as a plain active type', () {
      final t = ClinicalNoteTypeDefinition.fromMap({'code': 'x', 'name': 'X'});
      expect(t.active, isTrue);
      expect(t.requiresCosign, isFalse);
      expect(t.isSensitive, isFalse);
      expect(t.category, isNull);
      expect(t.sortOrder, 1000);
    });

    test('the eight app codes have a bespoke shape; an added one does not', () {
      final seeded = ClinicalNoteTypeDefinition.seeded();
      expect(seeded.where((t) => t.hasBespokeShape).length, 8);
      expect(
        seeded.firstWhere((t) => t.code == 'transferNote').hasBespokeShape,
        isFalse,
      );
    });

    test('sorts by order, then name', () {
      const a = ClinicalNoteTypeDefinition(
        code: 'a',
        name: 'Zed',
        sortOrder: 10,
      );
      const b = ClinicalNoteTypeDefinition(
        code: 'b',
        name: 'Alpha',
        sortOrder: 20,
      );
      const c = ClinicalNoteTypeDefinition(
        code: 'c',
        name: 'Beta',
        sortOrder: 20,
      );
      final sorted = [c, b, a]..sort(ClinicalNoteTypeDefinition.compare);
      expect(sorted.map((t) => t.code), ['a', 'b', 'c']);
    });
  });

  group('groupedNoteTypes', () {
    test(
      'seeded categories first, in order, then invented ones, then other',
      () {
        const types = [
          ClinicalNoteTypeDefinition(code: 'u', name: 'U'),
          ClinicalNoteTypeDefinition(
            code: 'p',
            name: 'P',
            category: 'progress',
          ),
          ClinicalNoteTypeDefinition(code: 'z', name: 'Z', category: 'zoo'),
          ClinicalNoteTypeDefinition(
            code: 'a',
            name: 'A',
            category: 'assessment',
          ),
        ];
        final groups = groupedNoteTypes(types);
        expect(groups.map((g) => g.key), [
          'assessment',
          'progress',
          'other',
          'zoo',
        ]);
        expect(groups.last.value.single.code, 'z');
        expect(
          groups[2].value.single.code,
          'u',
          reason: 'no category reads as other',
        );
      },
    );
  });

  group('MockDatabaseService catalogue', () {
    test(
      'is seeded as the migrations seed it: eight active, six inactive, '
      'and the trauma assessment (20261231700000)',
      () async {
        final db = MockDatabaseService();
        final types = await db.getClinicalNoteTypesStream().first;
        expect(types.length, 15);
        expect(types.where((t) => t.active).length, 9);
        expect(types.map((t) => t.code), contains('traumaAssessment'));
        expect(types.first.code, 'initialAssessment');
      },
    );

    test('adds a type, and refuses a second with the same code', () async {
      final db = MockDatabaseService();
      final id = await db.addClinicalNoteType(
        const ClinicalNoteTypeDefinition(
          code: 'handoverNote',
          name: 'Handover',
        ),
      );
      expect(id, isNotEmpty);
      expect(
        () => db.addClinicalNoteType(
          const ClinicalNoteTypeDefinition(code: 'handoverNote', name: 'Again'),
        ),
        throwsA(isA<StateError>()),
      );
      final types = await db.getClinicalNoteTypesStream().first;
      expect(types.any((t) => t.code == 'handoverNote'), isTrue);
    });

    test('updates a type in place', () async {
      final db = MockDatabaseService();
      final before = (await db.getClinicalNoteTypesStream().first).firstWhere(
        (t) => t.code == 'transferNote',
      );
      await db.updateClinicalNoteType(
        before.copyWith(active: true, name: 'Transfer'),
      );
      final after = (await db.getClinicalNoteTypesStream().first).firstWhere(
        (t) => t.code == 'transferNote',
      );
      expect(after.active, isTrue);
      expect(after.name, 'Transfer');
      expect(after.id, before.id);
    });
  });

  group('NoteTypeDialog', () {
    Future<ClinicalNoteTypeDefinition?> open(
      WidgetTester tester, {
      ClinicalNoteTypeDefinition? existing,
      Set<String> taken = const {},
      required Future<void> Function() drive,
    }) async {
      ClinicalNoteTypeDefinition? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<ClinicalNoteTypeDefinition>(
                  context: context,
                  builder: (_) =>
                      NoteTypeDialog(existing: existing, takenCodes: taken),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await drive();
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('adds a type from a code and a name', (tester) async {
      final result = await open(
        tester,
        drive: () async {
          await tester.enterText(
            find.byKey(const Key('nt-code')),
            'handoverNote',
          );
          await tester.enterText(
            find.byKey(const Key('nt-name')),
            'Handover Note',
          );
          await tester.tap(find.byKey(const Key('nt-cosign')));
          await tester.pump();
          await tester.tap(find.byKey(const Key('nt-save')));
        },
      );
      expect(result, isNotNull);
      expect(result!.code, 'handoverNote');
      expect(result.name, 'Handover Note');
      expect(result.requiresCosign, isTrue);
      expect(result.active, isTrue);
      expect(result.id, isEmpty);
    });

    testWidgets('refuses a code that is not lowerCamelCase or already taken', (
      tester,
    ) async {
      final result = await open(
        tester,
        taken: {'transferNote'},
        drive: () async {
          await tester.enterText(find.byKey(const Key('nt-code')), 'Transfer');
          await tester.enterText(find.byKey(const Key('nt-name')), 'T');
          await tester.tap(find.byKey(const Key('nt-save')));
          await tester.pump();
          expect(find.byKey(const Key('nt-error')), findsOneWidget);

          await tester.enterText(
            find.byKey(const Key('nt-code')),
            'transferNote',
          );
          await tester.tap(find.byKey(const Key('nt-save')));
          await tester.pump();
          expect(find.textContaining('already exists'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
        },
      );
      expect(result, isNull);
    });

    testWidgets('an edit keeps the id and cannot change the code', (
      tester,
    ) async {
      const existing = ClinicalNoteTypeDefinition(
        id: 'nt_9',
        code: 'transferNote',
        name: 'Transfer Note',
        category: 'discharge',
        active: false,
        sortOrder: 140,
      );
      final result = await open(
        tester,
        existing: existing,
        drive: () async {
          final codeField = tester.widget<TextField>(
            find.byKey(const Key('nt-code')),
          );
          expect(codeField.enabled, isFalse);
          await tester.enterText(
            find.byKey(const Key('nt-name')),
            'Transfer Summary',
          );
          await tester.tap(find.byKey(const Key('nt-save')));
        },
      );
      expect(result, isNotNull);
      expect(result!.id, 'nt_9');
      expect(result.code, 'transferNote');
      expect(result.name, 'Transfer Summary');
      expect(result.active, isFalse, reason: 'an edit does not reactivate');
      expect(result.sortOrder, 140);
    });
  });
}
