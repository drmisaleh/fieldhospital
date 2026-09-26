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

  test('the filter and search come back, per patient', () {
    expect(NotesListMemory.loadFilter('p1'), NotesListMemory.defaultFilter);
    expect(NotesListMemory.loadSearch('p1'), '');

    NotesListMemory.saveView('p1', filter: 'drafts', search: 'wound');
    expect(NotesListMemory.loadFilter('p1'), 'drafts');
    expect(NotesListMemory.loadSearch('p1'), 'wound');
    expect(NotesListMemory.loadFilter('p2'), NotesListMemory.defaultFilter);
  });

  test('saving the view keeps the open encounters, and the reverse', () {
    NotesListMemory.save('p1', {'e1', 'e3'});
    NotesListMemory.saveView('p1', filter: 'nursing', search: '');
    expect(NotesListMemory.load('p1', 'e2'), {'e1', 'e3'});

    NotesListMemory.save('p1', {'e5'});
    expect(NotesListMemory.loadFilter('p1'), 'nursing');
  });

  test('the open note comes back, and clearing it is remembered too', () {
    expect(NotesListMemory.loadSelected('p1'), isNull);
    NotesListMemory.saveView('p1', filter: 'all', search: '', selected: 'n1');
    expect(NotesListMemory.loadSelected('p1'), 'n1');
    NotesListMemory.saveView('p1', filter: 'all', search: '', selected: null);
    expect(NotesListMemory.loadSelected('p1'), isNull);
  });

  test('the scroll positions come back, and bad values read as the top', () {
    expect(NotesListMemory.loadListScroll('p1'), 0);
    expect(NotesListMemory.loadReaderScroll('p1'), 0);
    NotesListMemory.saveView(
      'p1',
      filter: 'all',
      search: '',
      selected: 'n1',
      listScroll: 240,
      readerScroll: 1080.5,
    );
    expect(NotesListMemory.loadListScroll('p1'), 240);
    expect(NotesListMemory.loadReaderScroll('p1'), 1080.5);

    store.write(NotesListMemory.scopeFor('p1'), {
      'view': {'listScroll': -5, 'readerScroll': 'far'},
    });
    expect(NotesListMemory.loadListScroll('p1'), 0);
    expect(NotesListMemory.loadReaderScroll('p1'), 0);
  });

  test('an empty filter reads as the default', () {
    NotesListMemory.saveView('p1', filter: '', search: 'x');
    expect(NotesListMemory.loadFilter('p1'), NotesListMemory.defaultFilter);
    expect(NotesListMemory.loadSearch('p1'), 'x');
  });

  test('a value of the wrong shape reads as the default', () {
    store.write(NotesListMemory.scopeFor('p1'), {
      'expanded': {'encounters': 'e1,e3'},
    });
    expect(NotesListMemory.load('p1', 'e2'), {'e2'});
  });
}
