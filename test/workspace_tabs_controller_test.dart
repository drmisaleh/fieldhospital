import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';

/// Stage 2 of docs/patient-tabs-design.md. Tabs are derived from the router
/// location, so these tests drive [TabsController.syncLocation] the way the
/// shell does and assert on the resulting strip.
void main() {
  late List<String> navigated;
  late List<String> notices;
  late TabsController tabs;

  /// Tab handles are opaque, so tests address a chart by whose it is.
  String idOf(String patientId) =>
      tabs.tabs.firstWhere((t) => t.patientId == patientId).id;

  setUp(() {
    navigated = [];
    notices = [];
    tabs = TabsController(
      navigate: navigated.add,
      notify: (title, _) => notices.add(title),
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

    test('an encounter-only tab is upgraded when a route names the patient', () {
      tabs.syncLocation('/encounters/e1');
      expect(tabs.tabs.single.patientId, isNull);

      tabs.syncLocation('/encounters/e1?patientId=p1');
      expect(tabs.tabs.single.patientId, 'p1');
    });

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

  group('reorder', () {
    test('moves a chart to the requested slot', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');
      tabs.syncLocation('/patients/p3');

      tabs.reorder(0, 2);

      expect(tabs.tabs.map((t) => t.patientId), ['p2', 'p3', 'p1']);
    });

    test('ignores a no-op or out-of-range move', () {
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2');

      tabs.reorder(0, 0);
      tabs.reorder(9, 0);

      expect(tabs.tabs.map((t) => t.patientId), ['p1', 'p2']);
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
}
