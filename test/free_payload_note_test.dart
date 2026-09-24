import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_authorship.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_copy_forward.dart';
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

const template = [
  NoteSectionSpec('reasonForTransfer', 'Reason for Transfer'),
  NoteSectionSpec('conditionAtTransfer', 'Condition at Transfer'),
  NoteSectionSpec('outstandingTasks', 'Outstanding Tasks'),
];

ClinicalEntry transfer({String id = 't1', Map<String, dynamic>? payload}) =>
    ClinicalEntry(
      id: id,
      encounterId: 'e1',
      patientId: 'p1',
      type: ClinicalEntryType.genericNote,
      typeCode: 'transferNote',
      authorId: author.id,
      authorName: author.name,
      authorRole: author.role,
      createdAt: DateTime(2026, 9, 25, 9),
      freePayload:
          payload ??
          {
            'reasonForTransfer': 'Needs a CT scanner.',
            'conditionAtTransfer': 'Stable, GCS 15.',
            'outstandingTasks': '',
          },
    );

void main() {
  setUp(Get.reset);

  group('1. a catalogue-only note stores its sections under its code', () {
    test('through its map, with no generic-note key', () {
      final map = transfer().toMap();
      expect(map['type'], 'transferNote');
      expect(map.containsKey('genericNote'), isFalse);
      expect(map['transferNote'], {
        'reasonForTransfer': 'Needs a CT scanner.',
        'conditionAtTransfer': 'Stable, GCS 15.',
        'outstandingTasks': '',
      });

      final restored = ClinicalEntry.fromMap(map);
      expect(restored.hasCatalogueOnlyType, isTrue);
      expect(restored.typeCode, 'transferNote');
      expect(restored.payload['reasonForTransfer'], 'Needs a CT scanner.');
      expect(restored.payload.keys, [
        'reasonForTransfer',
        'conditionAtTransfer',
        'outstandingTasks',
      ]);
    });

    test('a note written before it had a free payload still reads', () {
      // Under the generic key, as the previous build stored it.
      final restored = ClinicalEntry.fromMap({
        'id': 't0',
        'encounterId': 'e1',
        'patientId': 'p1',
        'type': 'transferNote',
        'authorId': 'u1',
        'authorName': 'Dr A',
        'authorRole': 'doctor',
        'createdAt': '2026-09-24T09:00:00Z',
        'genericNote': {'title': 'Transfer', 'content': 'Stable for transfer.'},
      });
      expect(restored.typeCode, 'transferNote');
      expect(restored.payload['content'], 'Stable for transfer.');
      expect(restored.genericNote?.title, 'Transfer');
    });

    test('readers of a generic note see the sections as headed prose', () {
      final note = transfer();
      final content = note.genericNote!.content;
      expect(content, contains('## Reason For Transfer\nNeeds a CT scanner.'));
      expect(content, contains('## Condition At Transfer'));
      expect(
        content,
        isNot(contains('Outstanding')),
        reason: 'empty sections are skipped',
      );
      expect(note.entryTitle, 'Generic Note', reason: 'no title section');
    });

    test('a legacy spelling of a built-in code is not a catalogue type', () {
      final restored = ClinicalEntry.fromMap({
        'id': 'g1',
        'encounterId': 'e1',
        'patientId': 'p1',
        'type': 'generic_note',
        'authorId': 'u1',
        'authorName': 'Dr A',
        'authorRole': 'doctor',
        'createdAt': '2026-09-24T09:00:00Z',
        'genericNote': {'title': 'x', 'content': 'y'},
      });
      expect(restored.hasCatalogueOnlyType, isFalse);
      expect(restored.typeCode, 'genericNote');
      expect(restored.genericNote?.content, 'y');
      expect(ClinicalEntryType.isKnownCode('transferNote'), isFalse);
      expect(ClinicalEntryType.isKnownCode('clinicalProgress'), isTrue);
    });
  });

  group('2. the composer shows a catalogue-only note by its template', () {
    test('in template order, with keys the template forgot appended', () {
      final sections = composerSectionsFor(
        transfer(
          payload: {'outstandingTasks': 'Chase bloods.', 'oldField': 'kept'},
        ),
        template: template,
      );
      expect(sections.map((s) => s.key), [
        'reasonForTransfer',
        'conditionAtTransfer',
        'outstandingTasks',
        'oldField',
      ]);
      expect(sections.first.title, 'Reason for Transfer');
    });

    test('without a template, what the note holds', () {
      expect(composerSectionsFor(transfer()).map((s) => s.key), [
        'reasonForTransfer',
        'conditionAtTransfer',
        'outstandingTasks',
      ]);
    });

    test('a blank draft has every template section, empty', () {
      final draft = blankNoteDraft(
        type: ClinicalEntryType.genericNote,
        typeCode: 'transferNote',
        sections: template,
        encounterId: 'e1',
        patientId: 'p1',
        author: author,
      )!;
      expect(draft.hasCatalogueOnlyType, isTrue);
      expect(draft.payload, {
        'reasonForTransfer': '',
        'conditionAtTransfer': '',
        'outstandingTasks': '',
      });
      expect(draft.genericNote?.content, isEmpty);
    });
  });

  group('3. the sections survive the note\'s lifecycle', () {
    test('a checkpoint keeps every section and the code', () async {
      final db = MockDatabaseService();
      await db.addClinicalEntry(transfer());
      final c = ClinicalNoteComposerController(
        database: db,
        note: transfer(),
        checkpointDelay: Duration.zero,
      )..onInit();
      addTearDown(c.onClose);

      c.onNarrativeTyped('outstandingTasks', 'Chase the CT report.');
      await c.checkpointNow();

      final stored = (await db.getClinicalEntriesStream('e1').first).firstWhere(
        (e) => e.id == 't1',
      );
      expect(stored.typeCode, 'transferNote');
      expect(stored.payload['reasonForTransfer'], 'Needs a CT scanner.');
      expect(stored.payload['outstandingTasks'], 'Chase the CT report.');
    });

    test('copying forward keeps the code and the chosen sections', () {
      final draft = ClinicalNoteCopyForward.from(
        source: transfer(),
        sections: {'reasonForTransfer'},
        newId: 't2',
      );
      expect(draft.draft.typeCode, 'transferNote');
      expect(draft.draft.payload['reasonForTransfer'], 'Needs a CT scanner.');
      expect(draft.draft.payload.containsKey('conditionAtTransfer'), isFalse);
    });
  });
}
