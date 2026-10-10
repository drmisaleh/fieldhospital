import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';

ClinicalEntry progress({String subjective = '', String plan = ''}) =>
    ClinicalEntry(
      id: 'n1',
      encounterId: 'e1',
      patientId: 'p1',
      type: ClinicalEntryType.clinicalProgress,
      authorId: 'u1',
      authorName: 'Dr A',
      authorRole: 'Resident',
      createdAt: DateTime(2026, 9, 25, 9),
      clinicalProgress: ClinicalProgressNoteData(
        subjective: subjective,
        objective: '',
        assessment: '',
        plan: plan,
      ),
    );

void main() {
  group('1. a section spec', () {
    test('round-trips, and a missing title falls back to the key', () {
      const spec = NoteSectionSpec('plan', 'Plan', hint: 'What happens next');
      final restored = NoteSectionSpec.fromMap(spec.toMap())!;
      expect(restored.key, 'plan');
      expect(restored.title, 'Plan');
      expect(restored.hint, 'What happens next');

      expect(NoteSectionSpec.fromMap({'key': 'x'})!.title, 'x');
      expect(NoteSectionSpec.fromMap({'title': 'no key'}), isNull);
      expect(NoteSectionSpec.listFrom('not a list'), isEmpty);
    });

    test('a type round-trips its sections through its map', () {
      const type = ClinicalNoteTypeDefinition(
        code: 'transferNote',
        name: 'Transfer Note',
        sections: [
          NoteSectionSpec('reasonForTransfer', 'Reason for Transfer'),
          NoteSectionSpec('outstandingTasks', 'Outstanding Tasks'),
        ],
      );
      final restored = ClinicalNoteTypeDefinition.fromMap(type.toMap());
      expect(restored.sections.map((s) => s.key), [
        'reasonForTransfer',
        'outstandingTasks',
      ]);
    });
  });

  group('2. the built-in shapes are the app\'s own lists', () {
    test('every type has sections, and their keys are payload fields', () {
      for (final type in ClinicalEntryType.values) {
        final shape = NoteSectionSpec.builtInFor(type);
        expect(shape, isNotEmpty, reason: type.name);
        final keys = shape.map((s) => s.key).toList();
        expect(
          keys.toSet().length,
          keys.length,
          reason: '${type.name} repeats',
        );
        for (final key in keys) {
          expect(
            ClinicalNoteTypeDefinition.codeShape.hasMatch(key),
            isTrue,
            reason: '${type.name}.$key',
          );
        }
      }
    });

    test(
      'the seeded catalogue carries them, and a template for every type',
      () {
        for (final t in ClinicalNoteTypeDefinition.seeded()) {
          expect(t.sections, isNotEmpty, reason: t.code);
          if (t.hasBespokeShape) {
            final shape = NoteSectionSpec.builtInFor(
              ClinicalEntryType.fromString(t.code),
            );
            expect(
              t.sections.map((s) => s.key),
              shape.map((s) => s.key),
              reason: '${t.code} is seeded from its shape',
            );
          }
        }
      },
    );
  });

  group('3. the composer follows the template', () {
    test('with no template, the built-in list', () {
      final keys = composerSectionsFor(progress()).map((s) => s.key);
      expect(keys, [
        'subjective',
        'objective',
        'assessment',
        'plan',
        'patientCondition',
      ]);
    });

    test('a template retitles and reorders', () {
      final sections = composerSectionsFor(
        progress(),
        template: const [
          NoteSectionSpec('assessment', 'Impression'),
          NoteSectionSpec('plan', 'Plan', hint: 'Orders and follow-up'),
          NoteSectionSpec('subjective', 'Subjective'),
        ],
      );
      expect(sections.map((s) => s.key), ['assessment', 'plan', 'subjective']);
      expect(sections.first.title, 'Impression');
      expect(sections[1].hint, 'Orders and follow-up');
    });

    test('a hidden field stays hidden only while it is empty', () {
      const template = [NoteSectionSpec('assessment', 'Assessment')];
      expect(
        composerSectionsFor(progress(), template: template).map((s) => s.key),
        ['assessment'],
      );
      // Text a clinician wrote under a section the template no longer
      // lists must not vanish from the screen.
      expect(
        composerSectionsFor(
          progress(plan: 'Home tomorrow.'),
          template: template,
        ).map((s) => s.key),
        ['assessment', 'plan'],
      );
    });

    test('a key the shape cannot store is left out', () {
      // The typed payload class would drop it on the next save; a section
      // that loses what was typed is worse than one that is missing.
      final keys = composerSectionsFor(
        progress(),
        template: const [
          NoteSectionSpec('subjective', 'Subjective'),
          NoteSectionSpec('socialHistory', 'Social History'),
        ],
      ).map((s) => s.key);
      expect(keys, ['subjective']);
    });
  });

  group('4. the migration seeds what the model seeds', () {
    test('every template in the SQL matches the Dart list, key for key', () {
      final sql = File(
        'supabase/migrations/20260925100000_clinical_note_type_sections.sql',
      ).readAsStringSync();
      final pattern = RegExp(
        r"set sections = '(\[[\s\S]*?\])'::jsonb where code = '(\w+)'",
      );
      final fromSql = <String, List<Map<String, dynamic>>>{
        for (final m in pattern.allMatches(sql))
          m.group(2)!: [
            for (final e in jsonDecode(m.group(1)!) as List)
              Map<String, dynamic>.from(e as Map),
          ],
      };
      // The trauma assessment is seeded by its own insert (20261231700000).
      final trauma = RegExp(
        r"\('(traumaAssessment)',[\s\S]*?'(\[[\s\S]*?\])'::jsonb",
      ).firstMatch(File(
        'supabase/migrations/20261231700000_a_trauma_assessment_is_a_note_type.sql',
      ).readAsStringSync())!;
      fromSql[trauma.group(1)!] = [
        for (final e in jsonDecode(trauma.group(2)!) as List)
          Map<String, dynamic>.from(e as Map),
      ];
      final seeded = ClinicalNoteTypeDefinition.seeded();
      expect(fromSql.keys.toSet(), seeded.map((t) => t.code).toSet());
      for (final t in seeded) {
        expect(
          fromSql[t.code]!.map((e) => '${e['key']}=${e['title']}'),
          t.sections.map((s) => '${s.key}=${s.title}'),
          reason: t.code,
        );
      }
    });
  });
}
