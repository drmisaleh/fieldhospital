import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module_record.dart';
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
    EncounterTabMemory.save('e1', const ChartTab(EncounterTab.notes));
    EncounterTabMemory.save('e2', const ChartTab(EncounterTab.medications));
    expect(EncounterTabMemory.load('e1')?.tab, EncounterTab.notes);
    expect(EncounterTabMemory.load('e2')?.tab, EncounterTab.medications);
    expect(EncounterTabMemory.load('e3'), isNull);
  });

  test('it is stored by slug, so a renamed enum value does not break it', () {
    EncounterTabMemory.save('e1', const ChartTab(EncounterTab.physiotherapy));
    expect(
      store.read(EncounterTabMemory.scopeFor('e1'))['tab']?['slug'],
      'physio',
    );
    expect(EncounterTabMemory.load('e1')?.tab, EncounterTab.physiotherapy);
  });

  test("a module's page comes back while the module exists here", () {
    ClinicalModuleCatalog.load(const [
      ClinicalModuleRecord(key: 'wound_care', name: 'Wound care'),
    ]);
    addTearDown(ClinicalModuleCatalog.reset);
    final page = ChartTab.fromSlug('wound_care')!;
    EncounterTabMemory.save('e1', page);
    expect(EncounterTabMemory.load('e1'), page);

    ClinicalModuleCatalog.reset();
    expect(EncounterTabMemory.load('e1'), isNull,
        reason: 'a module nobody here describes has no page to go back to');
  });

  test('a slug no tab has reads as none', () {
    store.write(EncounterTabMemory.scopeFor('e1'), {
      'tab': {'slug': 'gone'},
    });
    expect(EncounterTabMemory.load('e1'), isNull);
  });

  test('the timeline scroll comes back, beside the tab', () {
    expect(EncounterTabMemory.loadTimelineScroll('e1'), 0);
    EncounterTabMemory.save('e1', const ChartTab(EncounterTab.timeline));
    EncounterTabMemory.saveTimelineScroll('e1', 640);
    expect(EncounterTabMemory.loadTimelineScroll('e1'), 640);
    expect(
      EncounterTabMemory.load('e1')?.tab,
      EncounterTab.timeline,
      reason: 'saving one keeps the other',
    );

    EncounterTabMemory.save('e1', const ChartTab(EncounterTab.notes));
    expect(EncounterTabMemory.loadTimelineScroll('e1'), 640);
    expect(EncounterTabMemory.loadTimelineScroll('e2'), 0);
  });

  test('the timeline filter comes back, and keeps the scroll beside it', () {
    expect(
      EncounterTabMemory.loadTimelineFilter('e1'),
      EncounterTabMemory.defaultTimelineFilter,
    );
    EncounterTabMemory.saveTimelineScroll('e1', 640);
    EncounterTabMemory.saveTimelineFilter('e1', 'notes');
    expect(EncounterTabMemory.loadTimelineFilter('e1'), 'notes');
    expect(
      EncounterTabMemory.loadTimelineScroll('e1'),
      640,
      reason: 'a form is merged, not replaced',
    );
    EncounterTabMemory.saveTimelineScroll('e1', 10);
    expect(EncounterTabMemory.loadTimelineFilter('e1'), 'notes');
    expect(
      EncounterTabMemory.loadTimelineFilter('e2'),
      EncounterTabMemory.defaultTimelineFilter,
    );
  });

  test('a bad timeline offset reads as the top', () {
    store.write(EncounterTabMemory.scopeFor('e1'), {
      'timeline': {'scroll': -1},
    });
    expect(EncounterTabMemory.loadTimelineScroll('e1'), 0);
  });

  test('sign-out forgets it', () async {
    EncounterTabMemory.save('e1', const ChartTab(EncounterTab.charts));
    await DraftPersistence.instance.clearAll();
    expect(EncounterTabMemory.load('e1'), isNull);
  });
}
