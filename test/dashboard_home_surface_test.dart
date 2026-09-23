// The dashboard home is the second surface, and it exists to check a claim the
// first one could not: that the framework is a framework.
//
// Its payload is one controller where the encounter chart's is nine fields
// including two callbacks; nothing on it is pinned or non-removable where two of
// the chart's widgets are; every widget on it is permission-gated where none of
// the chart's are. If the core only fitted the chart, it would show here.
//
// So the invariants below are asserted against BOTH registries through the same
// generic code, rather than twice against two bespoke ones.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/dashboard_view.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/dashboard_home_widgets.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/overview/encounter_overview_widgets.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_grid_packing.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_reconciliation.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/widgets/surface_grid.dart';

void main() {
  final registry = DashboardHomeWidgets.instance;

  setUp(() {
    Get.reset();
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<AuthService>(MockAuthService());
    Get.put<PatientRepository>(PatientRepository(db));
    Get.put<AuthController>(AuthController(AuthRepository(MockAuthService())));
    Get.put<DashboardController>(DashboardController());
  });

  tearDown(Get.reset);

  group('the dashboard home surface', () {
    test('reproduces the layout the hardcoded grids produced', () {
      // Four daily tiles of three columns each, then three monthly totals of
      // four — which is the four-up row and the three-up row it replaces.
      expect(registry.universalDefault.map((p) => p.widgetId), [
        'opd_visits_today',
        'er_visits_today',
        'daycare_today',
        'inpatient_movements',
        'opd_visits_month',
        'er_visits_month',
        'admissions_month',
      ]);

      final rows = packRows(registry.universalDefault, kSurfaceColumns);
      expect(rows.map((r) => r.placements.length), [4, 3],
          reason: 'four across, then three across');
      expect(rows.every((r) => r.slack == 0), isTrue,
          reason: 'and no dead space in either row');
    });

    test('nothing on it is pinned or non-removable', () {
      // Unlike the chart. A clinician hiding a monthly OPD total loses a number
      // they can go and look up; hiding an allergy list is a different kind of
      // loss, and that difference is what those flags are for.
      expect(registry.pinnedMeta, isNull);
      expect(registry.nonRemovableMetas, isEmpty);
    });

    test('every widget is permission-gated', () {
      // The opposite of the chart, where none are. A dashboard tile summarising
      // a portal should not be visible to someone who cannot open that portal.
      for (final w in registry.widgets) {
        expect(w.isGated, isTrue, reason: '${w.id} should require a permission');
      }
    });

    testWidgets('it renders through the same grid the chart uses',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1300, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SurfaceGrid<DashboardHomeArgs>(
              registry: registry,
              args: DashboardHomeArgs(
                  dashCtrl: Get.find<DashboardController>()),
              placements: registry.universalDefault,
              // No AuthController is registered, so the real gate would hide
              // everything; these tests are about the surface, not the gate,
              // which surface_grid_read_mode_test covers.
              isPermitted: (_) => true,
            ),
          ),
        ),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
      // The titles the cards always drew, unchanged — which is the point of this
      // stage: the arrangement moved, the cards did not.
      expect(find.text('OPD Visits'), findsOneWidget);
      expect(find.text('Monthly Admissions'), findsOneWidget);
    });

    testWidgets('the whole surface lays out at phone width', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: SurfaceGrid<DashboardHomeArgs>(
              registry: registry,
              args: DashboardHomeArgs(
                  dashCtrl: Get.find<DashboardController>()),
              placements: registry.universalDefault,
              isPermitted: (_) => true,
            ),
          ),
        ),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull,
          reason: 'every tile stacks full width and none overflows');
    });

    testWidgets('every body renders on a row it shares', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1300, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final w in registry.widgets) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SurfaceGrid<DashboardHomeArgs>(
                registry: registry,
                args: DashboardHomeArgs(
                    dashCtrl: Get.find<DashboardController>()),
                placements: [
                  SurfacePlacement(
                      widgetId: w.id, colSpan: 6, rowSpan: w.defaultRowSpan),
                  const SurfacePlacement(
                      widgetId: 'admissions_month', colSpan: 6, rowSpan: 2),
                ],
                isPermitted: (_) => true,
              ),
            ),
          ),
        ));
        await tester.pump();
        expect(tester.takeException(), isNull,
            reason: '${w.id} must render on a row it shares');
      }
    });
  });

  group('the dashboard page', _pageTests);

  group('both surfaces satisfy the same invariants', () {
    // Deliberately a loop over SurfaceRegistryMeta rather than two copies: the
    // point is that these hold for a surface the core has never heard of.
    final surfaces = <SurfaceRegistryMeta>[
      EncounterOverviewWidgets.instance,
      DashboardHomeWidgets.instance,
    ];

    for (final s in surfaces) {
      group(s.surfaceKey, () {
        test('widget ids are unique', () {
          final ids = s.metas.map((m) => m.id).toList();
          expect(ids.toSet().length, ids.length);
        });

        test('the universal default places every non-repeatable widget once',
            () {
          final placed = s.universalDefault.map((p) => p.widgetId).toList();
          for (final m in s.metas.where((m) => !m.repeatable)) {
            expect(placed.where((id) => id == m.id).length, 1,
                reason: '${m.id} on ${s.surfaceKey}');
          }
        });

        test('every default respects each widget\'s span limits', () {
          final defaults = {
            'universal': s.universalDefault,
            ...s.roleDefaults,
          };
          defaults.forEach((name, placements) {
            for (final p in placements) {
              final m = s.metaById(p.widgetId);
              expect(m, isNotNull, reason: '$name names ${p.widgetId}');
              expect(p.colSpan, inInclusiveRange(m!.minColSpan, m.maxColSpan),
                  reason: '$name / ${p.widgetId}');
              expect(p.rowSpan, inInclusiveRange(m.minRowSpan, m.maxRowSpan),
                  reason: '$name / ${p.widgetId}');
            }
          });
        });

        test('an unknown role resolves to the universal default', () {
          expect(s.defaultFor('a_role_invented_at_runtime'),
              same(s.universalDefault));
        });

        test('reconciling a fresh layout is stable and announces nothing', () {
          final first = reconcileSurfaceLayout(
              registry: s, roleDefault: s.defaultFor(null), saved: null);
          final second = reconcileSurfaceLayout(
              registry: s,
              roleDefault: s.defaultFor(null),
              saved: first.layout);

          expect(second.newWidgetIds, isEmpty);
          expect(second.changed, isFalse);
        });

        test('every default includes whatever must never be absent', () {
          final required = s.nonRemovableMetas.map((m) => m.id).toSet();
          final defaults = {
            'universal': s.universalDefault,
            ...s.roleDefaults,
          };
          defaults.forEach((name, placements) {
            expect(placements.map((p) => p.widgetId).toSet(),
                containsAll(required),
                reason: '$name on ${s.surfaceKey}');
          });
        });
      });
    }

    test('each surface has its own key', () {
      final keys = surfaces.map((s) => s.surfaceKey).toList();
      expect(keys.toSet().length, keys.length,
          reason: 'two surfaces sharing a key would share a saved row');
    });
  });
}

/// The dashboard home page itself, not just its registry.
///
/// Worth its own group because moving that surface onto the grid restructured
/// `_MetricsDashboardTab`'s build method — it became stateful, gained a Stack so
/// the Done control can sit against the viewport, and lost two hardcoded
/// `GridView.count` blocks. A mistake in that restructuring compiles perfectly
/// well and only shows up as a layout exception, which nothing else here would
/// catch: no test pumped this page before.
void _pageTests() {
  testWidgets('the dashboard page still lays out', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(GetMaterialApp(home: DashboardView.overview()));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('it renders the metric tiles through the surface',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(GetMaterialApp(home: DashboardView.overview()));
    await tester.pump();

    expect(find.byType(SurfaceGrid<DashboardHomeArgs>), findsOneWidget);
    // The two fixed section headings the grids used to sit under are gone: the
    // order is the clinician's now, so a heading asserting where things are
    // would be a lie.
    expect(find.textContaining('Daily Stats'), findsNothing);
    expect(find.text('Monthly Cumulative Volume'), findsNothing);
  });

  testWidgets('it lays out on a tablet-width screen too', (tester) async {
    // 760 rather than phone width. Below about 500 the page overflows by ~89px
    // in its greeting and census chrome — the part of this screen the surface
    // did not touch, and which the old hardcoded grids never exercised either
    // because they collapsed to a single column there. The surface itself is
    // clean at 420, which `the dashboard home surface` group above covers by
    // pumping it on its own. Tracked separately rather than fixed here.
    await tester.binding.setSurfaceSize(const Size(760, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(GetMaterialApp(home: DashboardView.overview()));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
