import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_authorship.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';

final author = ClinicalAuthor.of(
  UserProfile(
    uid: '11111111-1111-1111-1111-111111111111',
    name: 'Dr A',
    email: 'a@example.org',
    role: 'doctor',
  ),
)!;

ClinicalEntry transferNote({String id = 't1'}) => ClinicalEntry(
  id: id,
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.genericNote,
  typeCode: 'transferNote',
  authorId: author.id,
  authorName: author.name,
  authorRole: author.role,
  createdAt: DateTime(2026, 9, 24, 9),
  freePayload: const {'content': 'To the district hospital.'},
);

void main() {
  setUp(Get.reset);

  group('1. a note of an added type keeps its code', () {
    test('through its map', () {
      final map = transferNote().toMap();
      expect(
        map['type'],
        'transferNote',
        reason: 'the row column carries the code',
      );

      final restored = ClinicalEntry.fromMap(map);
      expect(restored.type, ClinicalEntryType.genericNote);
      expect(restored.typeCode, 'transferNote');
      expect(restored.hasCatalogueOnlyType, isTrue);
      expect(restored.payload['content'], 'To the district hospital.');
    });

    test('through the row shape, where the payload sits under the code', () {
      // The row adapter keys the payload by the type column. Before this,
      // a transfer note loaded with no payload at all.
      final restored = ClinicalEntry.fromMap({
        'id': 't1',
        'encounterId': 'e1',
        'patientId': 'p1',
        'type': 'transferNote',
        'authorId': 'u1',
        'authorName': 'Dr A',
        'authorRole': 'doctor',
        'createdAt': '2026-09-24T09:00:00Z',
        'transferNote': {
          'title': 'Transfer',
          'content': 'Stable for transfer.',
        },
      });
      expect(restored.typeCode, 'transferNote');
      expect(restored.payload['content'], 'Stable for transfer.');
    });

    test("a built-in type's code is its own name", () {
      final progress = ClinicalEntry(
        id: 'n1',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.clinicalProgress,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'doctor',
        createdAt: DateTime(2026, 9, 24),
      );
      expect(progress.typeCode, 'clinicalProgress');
      expect(progress.hasCatalogueOnlyType, isFalse);
      expect(
        ClinicalEntry.fromMap(progress.toMap()).typeCode,
        'clinicalProgress',
      );
    });

    test('changing the type resets the code unless one is given', () {
      final asConsult = transferNote().copyWith(
        type: ClinicalEntryType.consultation,
      );
      expect(asConsult.typeCode, 'consultation');
      final renamed = transferNote().copyWith(typeCode: 'handoverNote');
      expect(renamed.typeCode, 'handoverNote');
      expect(renamed.type, ClinicalEntryType.genericNote);
    });

    test('and through a composer checkpoint', () async {
      // Every save rebuilds the note from identity and payload; the code is
      // one more thing that has to be carried across by hand.
      final db = MockDatabaseService();
      await db.addClinicalEntry(transferNote());
      final c = ClinicalNoteComposerController(
        database: db,
        note: transferNote(),
        checkpointDelay: Duration.zero,
      )..onInit();
      addTearDown(c.onClose);

      c.onNarrativeTyped('content', 'Transferred at 14:00.');
      await c.checkpointNow();

      final stored = (await db.getClinicalEntriesStream('e1').first).firstWhere(
        (e) => e.id == 't1',
      );
      expect(stored.typeCode, 'transferNote');
      expect(stored.payload['content'], 'Transferred at 14:00.');
    });
  });

  group('2. the menu offers what the catalogue says', () {
    final catalogue = ClinicalNoteTypeDefinition.seeded();

    test('the composer-authored built-ins, not the records', () {
      final offered = offeredNoteTypes(catalogue, can: (_) => true);
      final codes = offered.map((t) => t.code).toList();
      expect(codes, contains('clinicalProgress'));
      expect(codes, contains('fullHxEx'));
      expect(codes, isNot(contains('diagnosis')));
      expect(codes, isNot(contains('planOrders')));
      expect(codes, isNot(contains('transferNote')), reason: 'seeded inactive');
    });

    test('a type the facility activated, and not one it deactivated', () {
      final edited = [
        for (final t in catalogue)
          if (t.code == 'transferNote')
            t.copyWith(active: true)
          else if (t.code == 'nurseProgress')
            t.copyWith(active: false)
          else
            t,
      ];
      final codes = offeredNoteTypes(
        edited,
        can: (_) => true,
      ).map((t) => t.code);
      expect(codes, contains('transferNote'));
      expect(codes, isNot(contains('nurseProgress')));
    });

    test('a type naming a permission is offered only to its holders', () {
      final gated = [
        for (final t in catalogue)
          if (t.code == 'consultation')
            t.copyWith(allowedPermission: 'enter_consultation')
          else
            t,
      ];
      expect(
        offeredNoteTypes(
          gated,
          can: (p) => p != 'enter_consultation',
        ).map((t) => t.code),
        isNot(contains('consultation')),
      );
      expect(
        offeredNoteTypes(gated, can: (_) => true).map((t) => t.code),
        contains('consultation'),
      );
    });

    test('is in catalogue order', () {
      final offered = offeredNoteTypes(catalogue, can: (_) => true);
      expect(offered.first.code, 'initialAssessment');
      expect(offered.last.code, 'genericNote');
    });
  });

  group('3. a blank draft of an added type', () {
    test('is a generic-shaped note under its own code', () {
      final draft = blankNoteDraft(
        type: ClinicalEntryType.genericNote,
        typeCode: 'transferNote',
        encounterId: 'e1',
        patientId: 'p1',
        author: author,
      )!;
      expect(draft.type, ClinicalEntryType.genericNote);
      expect(draft.typeCode, 'transferNote');
      expect(draft.hasCatalogueOnlyType, isTrue);
      expect(composerSectionsFor(draft).map((s) => s.key), ['content']);
    });

    test('is titled by its type when it has no title of its own', () {
      expect(
        noteTitleOf(transferNote()),
        'Generic Note',
        reason: 'no catalogue loaded: the built-in name',
      );
      final titled = transferNote().copyWith(
        freePayload: const {'title': 'Handover to Kandahar', 'content': ''},
      );
      expect(noteTitleOf(titled), 'Handover to Kandahar');
    });
  });
}
