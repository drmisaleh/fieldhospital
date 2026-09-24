// A chart opened straight on an encounter binds its streams before it knows
// which patient — and therefore which session — it belongs to.
//
// The workspace wraps a chart in a PatientScope only once the encounter list
// resolves the patient, so the first bind lands in whichever session is
// focused. When the scope arrives the subtree rebuilds and binds again, and
// the guard has to let it: keying on the encounter id alone made that rebuild
// return early, leaving the notes bound to one session while the tab read
// another. The notes tab showed nothing until a different encounter was
// opened.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_controller.dart';

const _author = '11111111-1111-4111-8111-111111111111';

ClinicalEntry note(String id, String encounterId, String patientId) =>
    ClinicalEntry(
      id: id,
      encounterId: encounterId,
      patientId: patientId,
      type: ClinicalEntryType.genericNote,
      authorId: _author,
      authorName: 'Dr Real',
      authorRole: 'doctor',
      status: ClinicalNoteStatus.draft,
      createdAt: DateTime(2026, 9, 24, 9),
      genericNote: GenericNoteData(title: 'Note', content: 'Seen on ward.'),
    );

void main() {
  late MockDatabaseService db;
  late PatientRepository repo;

  setUp(() async {
    db = MockDatabaseService();
    repo = PatientRepository(db);
    Get.put<PatientRepository>(repo);
    await db.addClinicalEntry(note('n1', 'enc-a', 'p1'));
  });

  tearDown(Get.reset);

  PatientSessionController sessionFor(String patientId) =>
      PatientSessionController(patientId: patientId, repo: repo)..onInit();

  /// Lets the bound stream deliver.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  test('the session bound first receives the notes', () async {
    final focused = sessionFor('focused');
    addTearDown(focused.onClose);

    focused.bindEncounterClinicalEntries('enc-a');
    await settle();

    expect(focused.selectedEncounterClinicalEntries, isNotEmpty);
  });

  test(
    'the same encounter can be bound again into a different session',
    () async {
      // This is the rebuild the guard used to swallow: same encounter, new
      // session, because the PatientScope has just appeared.
      final focused = sessionFor('focused');
      final real = sessionFor('p1');
      addTearDown(() {
        focused.onClose();
        real.onClose();
      });

      focused.bindEncounterClinicalEntries('enc-a');
      await settle();

      real.bindEncounterClinicalEntries('enc-a');
      await settle();

      expect(
        real.selectedEncounterClinicalEntries,
        isNotEmpty,
        reason: 'the session the tab actually reads must receive the notes',
      );
      // The first session keeps what it had; sessions do not share state.
      expect(focused.selectedEncounterClinicalEntries, isNotEmpty);
    },
  );

  test('re-binding the same encounter in one session is a no-op', () async {
    // The guard still has to stop a rebuild from tearing down a live stream
    // and re-subscribing on every frame.
    final session = sessionFor('p1');
    addTearDown(session.onClose);

    session.bindEncounterClinicalEntries('enc-a');
    await settle();
    final first = session.selectedEncounterClinicalEntries.length;

    session.bindEncounterClinicalEntries('enc-a');
    await settle();

    expect(session.selectedEncounterClinicalEntries.length, first);
  });
}
