// A note written from scratch has to reach the server.
//
// The notes tab opens a blank draft with id: '', and every checkpoint called
// updateClinicalEntry. That asked Postgres for the row whose uuid is '', which
// is a syntax error rather than an empty result — so the first save of every
// new note failed, and the composer told the clinician it was keeping their
// text on the device. They had written a note that was going nowhere.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';

ClinicalEntry draft({String id = ''}) => ClinicalEntry(
  id: id,
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.genericNote,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'doctor',
  status: ClinicalNoteStatus.draft,
  createdAt: DateTime(2026, 9, 24, 9),
  genericNote: GenericNoteData(title: 'Note', content: ''),
);

/// Counts which call the controller actually made.
class _CountingDatabase extends MockDatabaseService {
  int inserts = 0;
  int updates = 0;

  @override
  Future<String> addClinicalEntry(ClinicalEntry entry) async {
    inserts++;
    return super.addClinicalEntry(entry);
  }

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    // The real service refuses this, because `id = ''` is not a uuid.
    if (entry.id.isEmpty) {
      throw ArgumentError('Cannot update a note that has never been saved');
    }
    updates++;
    return super.updateClinicalEntry(entry);
  }
}

void main() {
  late _CountingDatabase db;

  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  ClinicalNoteComposerController controllerFor(ClinicalEntry n) {
    final c = ClinicalNoteComposerController(
      database: db,
      note: n,
      checkpointDelay: const Duration(milliseconds: 20),
    );
    c.onInit();
    return c;
  }

  test('a note with no id is inserted, not updated', () async {
    db = _CountingDatabase();
    final c = controllerFor(draft());

    c.onNarrativeTyped('content', 'Patient seen on the ward.');
    await c.checkpointNow();

    expect(c.status.value, ComposerStatus.saved);
    expect(db.inserts, 1);
    expect(db.updates, 0);
    expect(c.errorMessage.value, isNull);
  });

  test('the id it comes back with is adopted', () async {
    db = _CountingDatabase();
    final c = controllerFor(draft());

    c.onNarrativeTyped('content', 'First line.');
    await c.checkpointNow();

    expect(c.note.id, isNotEmpty, reason: 'the assigned id must be kept');
  });

  test('the second save edits the note rather than duplicating it', () async {
    db = _CountingDatabase();
    final c = controllerFor(draft());

    c.onNarrativeTyped('content', 'First line.');
    await c.checkpointNow();

    c.onNarrativeTyped('content', 'First line. Second line.');
    await c.checkpointNow();

    // Without adopting the id, this would be a second insert — a note
    // duplicated once per save.
    expect(db.inserts, 1);
    expect(db.updates, 1);
  });

  test('a note that already has an id is still updated', () async {
    db = _CountingDatabase();
    await db.addClinicalEntry(draft(id: 'n1'));
    db.inserts = 0;

    final c = controllerFor(draft(id: 'n1'));
    c.onNarrativeTyped('content', 'Edited.');
    await c.checkpointNow();

    expect(db.inserts, 0);
    expect(db.updates, 1);
  });
}
