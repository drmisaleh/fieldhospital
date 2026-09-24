import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/note_type_catalog_panel.dart';

void main() {
  group('1. a key is made from a title', () {
    test('lowerCamelCase of the words, unique against what is taken', () {
      expect(
        NoteSectionSpec.keyFromTitle('Reason for Transfer'),
        'reasonForTransfer',
      );
      expect(NoteSectionSpec.keyFromTitle('  plan  '), 'plan');
      expect(NoteSectionSpec.keyFromTitle('Post-op Plan'), 'postOpPlan');
      expect(NoteSectionSpec.keyFromTitle('***'), 'section');
      expect(NoteSectionSpec.keyFromTitle('24h Review'), 'section24hReview');
      expect(
        NoteSectionSpec.keyFromTitle('Plan', taken: {'plan', 'plan2'}),
        'plan3',
      );
      for (final title in [
        'Reason for Transfer',
        'Post-op Plan',
        '24h Review',
      ]) {
        expect(
          ClinicalNoteTypeDefinition.codeShape.hasMatch(
            NoteSectionSpec.keyFromTitle(title),
          ),
          isTrue,
          reason: title,
        );
      }
    });
  });

  group('2. the required fields of a shape', () {
    test('are the ones its own editors write into', () {
      expect(NoteSectionSpec.requiredFor(ClinicalEntryType.fullHxEx), {
        'chiefComplaint',
        'hpi',
        'rosNarrative',
        'physicalExamNarrative',
      });
      expect(
        NoteSectionSpec.requiredFor(ClinicalEntryType.clinicalProgress),
        isEmpty,
      );
      for (final type in ClinicalEntryType.values) {
        final shape = NoteSectionSpec.builtInFor(
          type,
        ).map((s) => s.key).toSet();
        expect(
          shape.containsAll(NoteSectionSpec.requiredFor(type)),
          isTrue,
          reason: '${type.name} requires a key it does not have',
        );
      }
    });
  });

  group('3. the sections editor', () {
    Future<ClinicalNoteTypeDefinition?> open(
      WidgetTester tester, {
      ClinicalNoteTypeDefinition? existing,
      required Future<void> Function() drive,
    }) async {
      tester.view.physicalSize = const Size(1000, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      ClinicalNoteTypeDefinition? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<ClinicalNoteTypeDefinition>(
                  context: context,
                  builder: (_) => NoteTypeDialog(existing: existing),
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

    Future<void> tapKey(WidgetTester tester, Key key) async {
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
    }

    ClinicalNoteTypeDefinition seededType(String code) =>
        ClinicalNoteTypeDefinition.seeded().firstWhere((t) => t.code == code);

    testWidgets('retitling a built-in field keeps its key', (tester) async {
      final result = await open(
        tester,
        existing: seededType('clinicalProgress'),
        drive: () async {
          // Row 2 is "Assessment".
          await tester.enterText(
            find.byKey(const Key('nt-section-title-2')),
            'Impression',
          );
          await tester.enterText(
            find.byKey(const Key('nt-section-hint-2')),
            'Working diagnosis',
          );
          await tapKey(tester, const Key('nt-save'));
        },
      );
      final sections = result!.sections;
      expect(sections.map((s) => s.key), [
        'subjective',
        'objective',
        'assessment',
        'plan',
        'patientCondition',
      ]);
      expect(sections[2].title, 'Impression');
      expect(sections[2].hint, 'Working diagnosis');
    });

    testWidgets('a field can be hidden, reordered, and shown again', (
      tester,
    ) async {
      final result = await open(
        tester,
        existing: seededType('clinicalProgress'),
        drive: () async {
          // Hide "Patient Condition" (row 4), move "Plan" (row 3) to the top.
          await tapKey(tester, const Key('nt-section-remove-4'));
          expect(find.byKey(const Key('nt-section-title-4')), findsNothing);
          await tapKey(tester, const Key('nt-section-up-3'));
          await tapKey(tester, const Key('nt-section-up-2'));
          await tapKey(tester, const Key('nt-section-up-1'));
          // Show it again from the hidden-field menu.
          await tapKey(tester, const Key('nt-section-restore'));
          await tester.tap(find.text('Patient Condition').last);
          await tester.pumpAndSettle();
          await tapKey(tester, const Key('nt-save'));
        },
      );
      expect(result!.sections.map((s) => s.key), [
        'plan',
        'subjective',
        'objective',
        'assessment',
        'patientCondition',
      ]);
    });

    testWidgets('a required field has no hide button', (tester) async {
      await open(
        tester,
        existing: seededType('fullHxEx'),
        drive: () async {
          // Rows: 0 chiefComplaint (required), 1 hpi (required),
          // 2 pastMedicalHistory (optional).
          expect(find.byKey(const Key('nt-section-remove-0')), findsNothing);
          expect(find.byKey(const Key('nt-section-remove-1')), findsNothing);
          expect(find.byKey(const Key('nt-section-remove-2')), findsOneWidget);
          expect(find.textContaining('hpi · required'), findsOneWidget);
          await tapKey(tester, const Key('nt-save'));
        },
      );
    });

    testWidgets('a new type gets its own sections, keyed from their titles', (
      tester,
    ) async {
      final result = await open(
        tester,
        drive: () async {
          await tester.enterText(
            find.byKey(const Key('nt-code')),
            'transferNote',
          );
          await tester.enterText(
            find.byKey(const Key('nt-name')),
            'Transfer Note',
          );
          // Starts with the generic narrative; add two of its own, one with
          // a title already taken so its key gets a suffix.
          await tapKey(tester, const Key('nt-section-add'));
          await tapKey(tester, const Key('nt-section-add'));
          await tester.enterText(
            find.byKey(const Key('nt-section-title-1')),
            'Reason for Transfer',
          );
          await tester.enterText(
            find.byKey(const Key('nt-section-title-2')),
            'Note',
          );
          await tapKey(tester, const Key('nt-save'));
        },
      );
      expect(result!.sections.map((s) => '${s.key}=${s.title}'), [
        'content=Note',
        'reasonForTransfer=Reason for Transfer',
        'note=Note',
      ]);
    });

    testWidgets('an untitled section or none at all is refused', (
      tester,
    ) async {
      final result = await open(
        tester,
        drive: () async {
          await tester.enterText(
            find.byKey(const Key('nt-code')),
            'handoverNote',
          );
          await tester.enterText(find.byKey(const Key('nt-name')), 'Handover');
          await tapKey(tester, const Key('nt-section-add'));
          await tapKey(tester, const Key('nt-save'));
          expect(find.text('Every section needs a title.'), findsOneWidget);
          await tapKey(tester, const Key('nt-section-remove-1'));
          await tapKey(tester, const Key('nt-section-remove-0'));
          await tapKey(tester, const Key('nt-save'));
          expect(
            find.text('A note type needs at least one section.'),
            findsOneWidget,
          );
          await tester.tap(find.text('Cancel'));
        },
      );
      expect(result, isNull);
    });
  });
}
