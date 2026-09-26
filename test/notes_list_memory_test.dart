import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/draft_persistence.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/notes/encounter_notes_tab.dart';

/// Which encounters the notes list had open comes back next time, per
/// patient, and goes with the rest of the device's patient traces on
/// sign-out.
void main() {
  late InMemoryDraftPersistence store;

  setUp(() {
    store = InMemoryDraftPersistence();
    DraftPersistence.instance = store;
  });

  test('a chart never opened here shows only the current encounter', () {
    expect(NotesListMemory.load('p1', 'e2'), {'e2'});
  });

  test('what was left open comes back, even without the current one', () {
    NotesListMemory.save('p1', {'e1', 'e3'});
    expect(NotesListMemory.load('p1', 'e2'), {'e1', 'e3'});
  });

  test('it is per patient', () {
    NotesListMemory.save('p1', {'e1'});
    expect(NotesListMemory.load('p2', 'e9'), {'e9'});
  });

  test('it lives beside the form drafts, not inside them', () {
    NotesListMemory.save('p1', {'e1'});
    expect(store.read('p1'), isEmpty, reason: 'the form-draft scope is p1');
    expect(store.read(NotesListMemory.scopeFor('p1')), isNotEmpty);
  });

  test('sign-out forgets it', () async {
    NotesListMemory.save('p1', {'e1', 'e3'});
    await DraftPersistence.instance.clearAll();
    expect(NotesListMemory.load('p1', 'e2'), {'e2'});
  });

  test('a value of the wrong shape reads as the default', () {
    store.write(NotesListMemory.scopeFor('p1'), {
      'expanded': {'encounters': 'e1,e3'},
    });
    expect(NotesListMemory.load('p1', 'e2'), {'e2'});
  });
}
