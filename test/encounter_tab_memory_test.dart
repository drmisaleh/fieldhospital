import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/draft_persistence.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/encounter_tab_memory.dart';

/// Which tab a chart was left on comes back next time, per encounter, and
/// goes with the rest of the device's patient traces on sign-out.
void main() {
  late InMemoryDraftPersistence store;

  setUp(() {
    store = InMemoryDraftPersistence();
    DraftPersistence.instance = store;
  });

  test('a chart never left on a tab here has none to go to', () {
    expect(EncounterTabMemory.load('e1'), isNull);
  });

  test('the tab it was left on comes back, per encounter', () {
    EncounterTabMemory.save('e1', EncounterTab.notes);
    EncounterTabMemory.save('e2', EncounterTab.medications);
    expect(EncounterTabMemory.load('e1'), EncounterTab.notes);
    expect(EncounterTabMemory.load('e2'), EncounterTab.medications);
    expect(EncounterTabMemory.load('e3'), isNull);
  });

  test('it is stored by slug, so a renamed enum value does not break it', () {
    EncounterTabMemory.save('e1', EncounterTab.physiotherapy);
    expect(
      store.read(EncounterTabMemory.scopeFor('e1'))['tab']?['slug'],
      'physio',
    );
    expect(EncounterTabMemory.load('e1'), EncounterTab.physiotherapy);
  });

  test('a slug no tab has reads as none', () {
    store.write(EncounterTabMemory.scopeFor('e1'), {
      'tab': {'slug': 'gone'},
    });
    expect(EncounterTabMemory.load('e1'), isNull);
  });

  test('sign-out forgets it', () async {
    EncounterTabMemory.save('e1', EncounterTab.charts);
    await DraftPersistence.instance.clearAll();
    expect(EncounterTabMemory.load('e1'), isNull);
  });
}
