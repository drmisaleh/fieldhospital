import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/draft_persistence.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/workspace_tab_memory.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/models/workspace_tab.dart';

/// Stage 2 of docs/patient-tabs-design.md. Tabs are derived from the router
/// location, so these tests drive [TabsController.syncLocation] the way the
/// shell does and assert on the resulting strip.
void main() {
  late List<String> navigated;
  late List<String> notices;

  /// Patient the chart-session registry is pointed at, newest last. `null`
  /// entries mean "no chart focused".
  late List<String?> focused;
  late List<String> released;

  /// Charts reported as holding in-progress form input.
  late Set<String> unsaved;
  late TabsController tabs;

  /// Tab handles are opaque, so tests address a chart by whose it is.
  String idOf(String patientId) =>
      tabs.tabs.firstWhere((t) => t.patientId == patientId).id;

  /// A fresh store per test: open charts are kept on the device, and one
  /// test's strip must not come back in the next.
  late InMemoryDraftPersistence store;

  TabsController newController() => TabsController(
    navigate: navigated.add,
    notify: (title, _) => notices.add(title),
    focusSession: focused.add,
    releaseSession: released.add,
    hasUnsavedWork: unsaved.contains,
  )..onInit();

  setUp(() {
    store = InMemoryDraftPersistence();
    DraftPersistence.instance = store;
    navigated = [];
    notices = [];
    focused = [];
    released = [];
    unsaved = <String>{};
    tabs = TabsController(
      navigate: navigated.add,
      notify: (title, _) => notices.add(title),
      focusSession: focused.add,
      releaseSession: released.add,
      hasUnsavedWork: unsaved.contains,
    );
  });

  group('deriving tabs from the location', () {
    test('a patient location opens and focuses one tab', () {
      tabs.syncLocation('/patients/p1');

      expect(tabs.tabs, hasLength(1));
      expect(tabs.tabs.single.patientId, 'p1');
      expect(tabs.activeId.value, idOf('p1'));
    });

    test('workspace screens open no tab', () {
      for (final location in const ['/dashboard', '/patients', '/er-portal']) {
        tabs.syncLocation(location);
      }
      expect(tabs.tabs, isEmpty);
      expect(tabs.activeId.value, isNull);
    });

    test('leaving a chart for a portal keeps the tab but focuses nothing', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/er-portal');

      expect(tabs.tabs, hasLength(1));
      expect(tabs.activeId.value, isNull);
    });

    test('reaching the same patient by another route reuses the tab', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p1/timeline');
      tabs.syncLocation('/er-portal/e9/patient/p1');

      expect(tabs.tabs, hasLength(1), reason: 'one patient, one chart');
      expect(tabs.tabs.single.location, '/er-portal/e9/patient/p1');
    });

    test('different patients get different tabs', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');

      expect(tabs.tabs.map((t) => t.patientId), ['p1', 'p2']);
      expect(tabs.activeId.value, idOf('p2'));
    });

    test(
      'an encounter-only tab is upgraded when a route names the patient',
      () {
        tabs.syncLocation('/encounters/e1');
        expect(tabs.tabs.single.patientId, isNull);

        tabs.syncLocation('/encounters/e1?patientId=p1');
        expect(tabs.tabs.single.patientId, 'p1');
      },
    );

    test('navigating within a tab records history', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p1/timeline');
      tabs.syncLocation('/patients/p1/encounter/e1');

      final tab = tabs.tabs.single;
      expect(tab.location, '/patients/p1/encounter/e1');
      expect(tab.history, ['/patients/p1', '/patients/p1/timeline']);
    });

    test('re-syncing the same location does not grow history', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p1');

      expect(tabs.tabs.single.history, isEmpty);
    });

    test('re-syncing a settled location writes nothing at all', () {
      // syncLocation runs from a post-frame callback on every build, so any
      // unconditional write here would rebuild the shell, re-fire the
      // callback and spin. The tab object must be left untouched.
      tabs.syncLocation('/patients/p1');
      final settled = tabs.tabs.single;

      for (var i = 0; i < 5; i++) {
        tabs.syncLocation('/patients/p1');
      }

      expect(
        identical(tabs.tabs.single, settled),
        isTrue,
        reason: 'a settled sync must not replace the tab',
      );
    });
  });

  group('activate', () {
    test('focuses the tab and navigates to where it was left', () {
      tabs.syncLocation('/patients/p1/timeline');
      tabs.syncLocation('/patients/p2');
      navigated.clear();

      tabs.activate(idOf('p1'));

      expect(tabs.activeId.value, idOf('p1'));
      expect(navigated, ['/patients/p1/timeline']);
    });

    test('activating the already-focused tab does not re-navigate', () {
      tabs.syncLocation('/patients/p1');
      navigated.clear();

      tabs.activate(idOf('p1'));

      expect(navigated, isEmpty);
    });

    test('an unknown tab is ignored', () {
      tabs.activate('nope');
      expect(tabs.activeId.value, isNull);
      expect(navigated, isEmpty);
    });
  });

  group('close', () {
    test('closing the focused tab focuses the one that takes its place', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      tabs.syncLocation('/patients/p3');
      tabs.activate(idOf('p2'));
      navigated.clear();

      tabs.close(idOf('p2'));

      expect(tabs.tabs.map((t) => t.patientId), ['p1', 'p3']);
      expect(tabs.activeId.value, idOf('p3'));
      expect(navigated, ['/patients/p3']);
    });

    test('closing the last tab returns to the patient directory', () {
      tabs.syncLocation('/patients/p1');
      navigated.clear();

      tabs.close(idOf('p1'));

      expect(tabs.tabs, isEmpty);
      expect(tabs.activeId.value, isNull);
      expect(navigated, ['/patients']);
    });

    test('closing a background tab leaves focus alone', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      navigated.clear();

      tabs.close(idOf('p1'));

      expect(tabs.activeId.value, idOf('p2'));
      expect(navigated, isEmpty, reason: 'focus did not move');
    });

    test('closeAll spares pinned and dirty charts', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      tabs.syncLocation('/patients/p3');
      tabs.togglePinned(idOf('p1'));
      tabs.setDirty(idOf('p2'), true);

      tabs.closeAll();

      expect(tabs.tabs.map((t) => t.patientId), ['p1', 'p2']);
    });
  });

  group('capacity', () {
    void openCharts(int count) {
      for (var i = 0; i < count; i++) {
        tabs.syncLocation('/patients/p$i');
      }
    }

    test('evicts the least recently active chart at the cap', () {
      openCharts(TabsController.maxTabs);
      // p0 is the oldest; touching p1 makes p0 strictly least-recent.
      tabs.syncLocation('/patients/p1');

      tabs.syncLocation('/patients/newcomer');

      expect(tabs.tabs, hasLength(TabsController.maxTabs));
      expect(tabs.tabs.map((t) => t.patientId), isNot(contains('p0')));
      expect(tabs.tabs.map((t) => t.patientId), contains('newcomer'));
    });

    test('never evicts unsaved work, and says so instead', () {
      openCharts(TabsController.maxTabs);
      for (final tab in [...tabs.tabs]) {
        tabs.setDirty(tab.id, true);
      }

      tabs.syncLocation('/patients/newcomer');

      expect(tabs.tabs, hasLength(TabsController.maxTabs));
      expect(tabs.tabs.map((t) => t.patientId), isNot(contains('newcomer')));
      expect(notices, ['Too many open charts']);
    });

    test('never evicts a pinned chart', () {
      openCharts(TabsController.maxTabs);
      tabs.togglePinned(idOf('p0'));
      tabs.syncLocation('/patients/newcomer');

      expect(tabs.tabs.map((t) => t.patientId), contains('p0'));
      expect(tabs.tabs.map((t) => t.patientId), contains('newcomer'));
    });
  });

  group('moveToIndex', () {
    test('a tab ends up at the index asked for, moving right', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      tabs.syncLocation('/patients/p3');

      tabs.moveToIndex(idOf('p1'), 2);

      expect(tabs.tabs.map((t) => t.patientId), ['p2', 'p3', 'p1']);
    });

    test('and moving left', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      tabs.syncLocation('/patients/p3');

      tabs.moveToIndex(idOf('p3'), 0);

      expect(tabs.tabs.map((t) => t.patientId), ['p3', 'p1', 'p2']);
    });

    test('ignores a no-op, an unknown tab, or an out-of-range index', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');

      tabs.moveToIndex(idOf('p1'), 0);
      tabs.moveToIndex('nope', 1);
      tabs.moveToIndex(idOf('p1'), 99);

      expect(tabs.tabs.map((t) => t.patientId), [
        'p2',
        'p1',
      ], reason: 'only the clamped move applied');
    });

    test('reordering never loses or duplicates a tab', () {
      for (final p in ['p1', 'p2', 'p3', 'p4']) {
        tabs.syncLocation('/patients/$p');
      }

      tabs.moveToIndex(idOf('p4'), 0);
      tabs.moveToIndex(idOf('p2'), 3);

      expect(tabs.tabs.map((t) => t.patientId).toSet(), {
        'p1',
        'p2',
        'p3',
        'p4',
      });
      expect(tabs.tabs, hasLength(4));
    });
  });

  group('per-tab back navigation', () {
    test('steps back through the tab own history', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p1/timeline');
      navigated.clear();

      expect(tabs.goBackWithin(idOf('p1')), isTrue);

      expect(tabs.tabs.single.location, '/patients/p1');
      expect(tabs.tabs.single.history, isEmpty);
      expect(navigated, ['/patients/p1']);
    });

    test('reports false when the tab has no history left', () {
      tabs.syncLocation('/patients/p1');
      expect(tabs.goBackWithin(idOf('p1')), isFalse);
      expect(navigated, isEmpty);
    });

    test('switching encounter chart tabs is remembered but not a back step', () {
      // The chart's tab lives in the URL now. The workspace tab should return
      // to the tab the clinician left on, without every tab looked at becoming
      // a step to walk back through.
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/encounters/e1?patientId=p1');
      tabs.syncLocation('/encounters/e1/medications?patientId=p1');
      tabs.syncLocation('/encounters/e1/orders?patientId=p1');

      final tab = tabs.tabs.single;
      expect(tab.location, '/encounters/e1/orders?patientId=p1');
      expect(tab.history, ['/patients/p1']);
    });

    test('leaving the chart for another screen is still a back step', () {
      tabs.syncLocation('/encounters/e1/medications?patientId=p1');
      tabs.syncLocation('/patients/p1');

      expect(tabs.tabs.single.history, [
        '/encounters/e1/medications?patientId=p1',
      ]);
    });

    test('opening the plan form from the chart is a back step', () {
      tabs.syncLocation('/encounters/e1/orders?patientId=p1');
      tabs.syncLocation('/encounters/e1/plan?section=laboratory');
      // Moving between the form's sections is not.
      tabs.syncLocation('/encounters/e1/plan?section=radiology');

      final tab = tabs.tabs.single;
      expect(tab.location, '/encounters/e1/plan?section=radiology');
      expect(tab.history, ['/encounters/e1/orders?patientId=p1']);
    });
  });

  group('per-patient accent colour', () {
    test('is stable for a patient and differs between patients', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');

      final first = tabs.tabs[0];
      final second = tabs.tabs[1];

      expect(first.accent, first.copyWith().accent, reason: 'stable');
      expect(first.accent, isNot(second.accent));
    });
  });

  group('chart session wiring', () {
    test('opening a chart focuses its session', () {
      tabs.syncLocation('/patients/p1');
      expect(focused, ['p1']);
    });

    test(
      'leaving for a portal focuses nothing, so shims read an empty session',
      () {
        tabs.syncLocation('/patients/p1');
        tabs.syncLocation('/dashboard');

        expect(focused, ['p1', null]);
      },
    );

    test('switching charts re-points the session', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      tabs.activate(idOf('p1'));

      expect(focused, ['p1', 'p2', 'p1']);
    });

    test('closing a chart releases its session', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');

      tabs.close(idOf('p1'));

      expect(released, ['p1']);
    });

    test('an evicted chart releases its session too', () {
      for (var i = 0; i < TabsController.maxTabs; i++) {
        tabs.syncLocation('/patients/p$i');
      }
      tabs.syncLocation('/patients/p1');
      released.clear();

      tabs.syncLocation('/patients/newcomer');

      expect(released, [
        'p0',
      ], reason: 'the evicted chart must not leak streams');
    });

    test('a session is kept while another tab still shows that patient', () {
      // Two encounters of one patient collapse into a single chart, but if a
      // second tab ever does share a patient, closing one must not cancel the
      // streams the other is still reading.
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/encounters/e9');
      // Teach the encounter tab that it belongs to p1 as well.
      tabs.tabs[1] = tabs.tabs[1].copyWith(patientId: 'p1');
      released.clear();

      tabs.close(tabs.tabs[1].id);

      expect(released, isEmpty);
    });

    test('an encounter tab focuses its session once it learns the patient', () {
      tabs.syncLocation('/encounters/e1');
      expect(focused, [null], reason: 'no patient known yet');

      tabs.syncLocation('/encounters/e1?patientId=p1');
      expect(focused, [null, 'p1']);
    });

    test('closing the last chart focuses nothing', () {
      tabs.syncLocation('/patients/p1');
      focused.clear();

      tabs.close(idOf('p1'));

      expect(focused, [null]);
    });
  });

  group('unsaved form drafts protect a chart', () {
    test('a chart with a draft counts as dirty', () {
      tabs.syncLocation('/patients/p1');
      expect(tabs.isDirty(tabs.tabs.single), isFalse);

      unsaved.add('p1');

      expect(tabs.isDirty(tabs.tabs.single), isTrue);
    });

    test('a chart with a draft is never evicted', () {
      for (var i = 0; i < TabsController.maxTabs; i++) {
        tabs.syncLocation('/patients/p$i');
      }
      // p0 is least recently active and would normally go first.
      unsaved.add('p0');
      tabs.syncLocation('/patients/p1');

      tabs.syncLocation('/patients/newcomer');

      expect(
        tabs.tabs.map((t) => t.patientId),
        contains('p0'),
        reason: 'a half-written note must not be evicted',
      );
    });

    test('closeAll spares a chart holding a draft', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      unsaved.add('p2');

      tabs.closeAll();

      expect(tabs.tabs.map((t) => t.patientId), ['p2']);
    });

    test(
      'every chart holding a draft blocks a new one rather than evicting',
      () {
        for (var i = 0; i < TabsController.maxTabs; i++) {
          tabs.syncLocation('/patients/p$i');
          unsaved.add('p$i');
        }

        tabs.syncLocation('/patients/newcomer');

        expect(tabs.tabs.map((t) => t.patientId), isNot(contains('newcomer')));
        expect(notices, ['Too many open charts']);
      },
    );
  });

  group('record tabs', () {
    test('a dossier opens its own tab', () {
      tabs.syncLocation('/dossier/s1');

      final tab = tabs.tabs.single;
      expect(tab.kind, TabKind.surgery);
      expect(tab.recordId, 's1');
      expect(tabs.activeId.value, tab.id);
    });

    test('the same dossier reached by either path reuses one tab', () {
      tabs.syncLocation('/dossier/s1');
      tabs.syncLocation('/ot-portal/dossier/s1');

      expect(tabs.tabs, hasLength(1));
      expect(tabs.tabs.single.location, '/ot-portal/dossier/s1');
    });

    test('different dossiers get different tabs', () {
      tabs.syncLocation('/dossier/s1');
      tabs.syncLocation('/dossier/s2');

      expect(tabs.tabs.map((t) => t.recordId), ['s1', 's2']);
    });

    test('a dossier does not fold into its patient chart tab', () {
      // Both belong to one patient, but they are different tasks — a surgeon
      // in the dossier, a clinician in the chart.
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/dossier/s1');
      tabs.tabs[1] = tabs.tabs[1].copyWith(patientId: 'p1');

      tabs.syncLocation('/patients/p1');

      expect(
        tabs.tabs,
        hasLength(2),
        reason: 'the chart tab is reused, not the dossier',
      );
      expect(tabs.tabs.first.kind, TabKind.patient);
      expect(tabs.tabs.last.kind, TabKind.surgery);
    });

    test(
      'closing a dossier keeps the session its patient chart still uses',
      () {
        tabs.syncLocation('/patients/p1');
        tabs.syncLocation('/dossier/s1');
        tabs.tabs[1] = tabs.tabs[1].copyWith(patientId: 'p1');
        released.clear();

        tabs.close(tabs.tabs[1].id);

        expect(
          released,
          isEmpty,
          reason: 'the chart tab is still reading that patient',
        );
      },
    );

    test('lab and radiology requests each open a tab', () {
      tabs.syncLocation('/lab-portal/r1');
      tabs.syncLocation('/radiology-portal/r2');

      expect(tabs.tabs.map((t) => t.kind), [
        TabKind.labRequest,
        TabKind.radiologyRequest,
      ]);
    });

    test('a portal itself opens no tab and focuses nothing', () {
      tabs.syncLocation('/dossier/s1');
      tabs.syncLocation('/ot-portal');

      expect(tabs.tabs, hasLength(1), reason: 'the dossier stays open');
      expect(tabs.activeId.value, isNull, reason: 'the portal is not a tab');
    });

    test('record tabs count against the cap like any other', () {
      for (var i = 0; i < TabsController.maxTabs; i++) {
        tabs.syncLocation('/dossier/s$i');
      }
      tabs.syncLocation('/dossier/s1');

      tabs.syncLocation('/dossier/newcomer');

      expect(tabs.tabs, hasLength(TabsController.maxTabs));
      expect(tabs.tabs.map((t) => t.recordId), isNot(contains('s0')));
    });
  });
  group('what was open comes back after a restart', () {
    test('the strip is kept as it changes, and cleared when empty', () {
      final live = newController();
      live.syncLocation('/patients/p1');
      live.syncLocation('/patients/p2');
      expect(WorkspaceTabMemory.load().locations, [
        '/patients/p1',
        '/patients/p2',
      ]);
      expect(WorkspaceTabMemory.load().active, '/patients/p2');

      live.closeAll();
      expect(WorkspaceTabMemory.load().isEmpty, isTrue);
    });

    test(
      'opening on the dashboard puts the charts back and goes to the front one',
      () {
        final before = newController();
        before.syncLocation('/patients/p1');
        before.syncLocation('/patients/p2');
        before.syncLocation('/patients/p1');
        before.togglePinned(before.tabs.first.id);
        navigated.clear();

        // A restart: a new controller, the same device store.
        final after = newController();
        after.syncLocation('/dashboard');

        expect(after.tabs.map((t) => t.patientId), ['p1', 'p2']);
        expect(after.tabs.first.pinned, isTrue);
        expect(after.tabs.last.pinned, isFalse);
        expect(after.active?.patientId, 'p1');
        expect(
          navigated.last,
          '/patients/p1',
          reason: 'back to the front chart',
        );
      },
    );

    test(
      'opening on a chart, as a refresh does, keeps that chart in front',
      () {
        final before = newController();
        before.syncLocation('/patients/p1');
        before.syncLocation('/patients/p2');
        navigated.clear();

        final after = newController();
        after.syncLocation('/patients/p2/timeline');

        expect(after.tabs.map((t) => t.patientId), ['p1', 'p2']);
        expect(after.active?.patientId, 'p2');
        expect(after.active?.location, '/patients/p2/timeline');
        expect(navigated, isEmpty, reason: 'already where it should be');
      },
    );

    test('the memory is consulted once', () {
      newController().syncLocation('/patients/p1');
      final after = newController();
      after.syncLocation('/dashboard');
      after.closeAll();
      after.syncLocation('/dashboard');
      expect(after.tabs, isEmpty);
    });

    test('sign-out forgets it', () async {
      newController().syncLocation('/patients/p1');
      await DraftPersistence.instance.clearAll();
      final after = newController();
      after.syncLocation('/dashboard');
      expect(after.tabs, isEmpty);
      expect(navigated, isEmpty);
    });

    test('a controller told not to remember keeps a bare strip', () {
      newController().syncLocation('/patients/p1');
      final bare = TabsController(
        navigate: navigated.add,
        focusSession: focused.add,
        releaseSession: released.add,
        rememberTabs: false,
      )..onInit();
      bare.syncLocation('/dashboard');
      expect(bare.tabs, isEmpty);
    });
  });

  group('a sign-out empties the strip', () {
    test('every tab goes, pinned and dirty ones included, and nothing navigates', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      tabs.togglePinned(idOf('p1'));
      unsaved.add('p2');
      navigated.clear();
      focused.clear();
      released.clear();

      tabs.clearForSignOut();

      expect(tabs.tabs, isEmpty);
      expect(tabs.activeId.value, isNull);
      // Both chart sessions are released, so their streams stop with the
      // session they belonged to.
      expect(released, unorderedEquals(['p1', 'p2']));
      expect(focused, [null]);
      // The router is already on its way to the login screen; the strip
      // must not fight it by going to the registry.
      expect(navigated, isEmpty);
      expect(notices, isEmpty);
    });

    test('the device forgets the strip, so the next user starts empty', () {
      final remembering = newController();
      remembering.syncLocation('/patients/p1');
      expect(WorkspaceTabMemory.load().locations, ['/patients/p1']);

      remembering.clearForSignOut();

      expect(WorkspaceTabMemory.load().isEmpty, isTrue);
      // The next sign-in opens a chart: only that chart is remembered, not the
      // previous user's set written back on top of it.
      remembering.syncLocation('/patients/p9');
      expect(WorkspaceTabMemory.load().locations, ['/patients/p9']);
    });

    test('an empty strip is a no-op', () {
      tabs.clearForSignOut();
      expect(focused, isEmpty);
      expect(released, isEmpty);
    });
  });
}
