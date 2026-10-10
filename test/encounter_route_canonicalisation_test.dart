import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module_record.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/widgets/authorized.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/clinical_plan_form_view.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/encounter_form_view.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/models/workspace_tab.dart';

/// One screen had many URLs. An encounter chart alone was reachable as
/// `/encounter/:id`, `/encounters/:id`, `/encounter-details?encounterId=`,
/// `/er-portal/:id`, `/er-portal/:parent/patient/:patient/encounter/:id`,
/// `/patients/:patient/encounter/:id` and `/patients/:patient?encounterId=`,
/// each with its own `/vital` and `/anthropometric` children. Every one
/// rendered the same view, so the duplication was invisible - until a deep
/// link had to be stored outside the app. `notifications.action_route` is
/// written by a database trigger and read however long afterwards, so it has
/// to name a spelling that will still be there.
///
/// [AppLinks] is now the only producer of those locations and the router
/// redirects every legacy spelling onto it. These tests cover the builder and
/// the shape of the route table rather than pumping the router, which would
/// need Supabase, auth and the permission matrix to build a single page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppLinks', () {
    test('builds the canonical encounter chart', () {
      expect(AppLinks.encounter('e1'), equals('/encounters/e1'));
      expect(AppLinks.encounterVitals('e1'), equals('/encounters/e1/vital'));
      expect(
        AppLinks.encounterAnthropometrics('e1'),
        equals('/encounters/e1/anthropometric'),
      );
    });

    test('builds the MCI encounter chart link with trailing slash', () {
      expect(AppLinks.mciEncounter('e1'), equals('/mci-portal/e1/'));
      expect(
        AppLinks.mciEncounter('e1', tab: EncounterTab.orders),
        equals('/mci-portal/e1/orders'),
      );
      expect(AppLinks.mciEncounter(null), equals(Routes.MCI_PORTAL));
    });

    test('builds the canonical patient chart', () {
      expect(AppLinks.patient('p1'), equals('/patients/p1'));
      expect(
        AppLinks.newEncounter('p1'),
        equals('/patients/p1/encounters/new'),
      );
    });

    test('an existing visit is edited at its own address', () {
      // Not the new-visit form with the visit passed alongside: that address
      // could not say which visit, so a tab switch reopened it blank.
      expect(AppLinks.editEncounter('e1'), equals('/encounters/e1/edit'));
      expect(AppLinks.editEncounter(null), equals(AppLinks.dashboard));
      expect(
        LocationSubject.parse(AppLinks.editEncounter('e1')).encounterId,
        'e1',
      );
      // Its own screen, not another view of the chart: a step back.
      expect(
        AppLinks.screenOf('/encounters/e1/edit'),
        isNot(AppLinks.screenOf('/encounters/e1')),
      );
    });

    test('carries context as a query parameter', () {
      // The ER encounter a clinician came from used to be a path segment, so
      // it only survived on the one deeply-nested spelling that had a slot
      // for it. As a query parameter it rides along on every link.
      expect(
        AppLinks.patient('p1', parentEncounterId: 'e0'),
        equals('/patients/p1?parentEncounterId=e0'),
      );
      expect(
        AppLinks.encounter('e1', parentEncounterId: 'e0'),
        equals('/encounters/e1?parentEncounterId=e0'),
      );
      expect(
        AppLinks.encounterAnthropometrics('e1', patientId: 'p1'),
        equals('/encounters/e1/anthropometric?patientId=p1'),
      );
    });

    test('omits context that was not supplied', () {
      // Otherwise a bare link picks up a trailing `?parentEncounterId=`, which
      // is a different string for the same destination - exactly the kind of
      // near-duplicate this change exists to remove.
      expect(
        AppLinks.patient('p1', parentEncounterId: null),
        equals('/patients/p1'),
      );
      expect(
        AppLinks.patient('p1', parentEncounterId: ''),
        equals('/patients/p1'),
      );
    });

    test('a clinical entry is written on the encounter\'s notes tab', () {
      // The per-type form is gone; the composer lives on the notes tab.
      expect(
        AppLinks.clinicalEntry(encounterId: 'e1'),
        equals('/encounters/e1/notes'),
      );
      expect(AppLinks.clinicalEntry(encounterId: null), equals('/dashboard'));
    });

    test('names the record that owns anthropometrics', () {
      // The screen belongs to an encounter when there is one; the patient-wide
      // growth history is the case with no encounter in hand.
      expect(
        AppLinks.patientAnthropometrics('p1', encounterId: 'e1'),
        equals('/encounters/e1/anthropometric?patientId=p1'),
      );
      expect(
        AppLinks.patientAnthropometrics('p1'),
        equals('/patients/p1/anthropometric'),
      );
    });

    test('falls back when nothing is named', () {
      // Reachable from the old query-string spellings, where the parameter was
      // optional. Landing on a chart for no one would be worse than landing
      // somewhere that lets the clinician choose.
      expect(AppLinks.encounter(null), equals(Routes.DASHBOARD));
      expect(AppLinks.encounter(''), equals(Routes.DASHBOARD));
      expect(AppLinks.patient(null), equals(Routes.PATIENTS));
      expect(AppLinks.patient(''), equals(Routes.PATIENTS));
    });
  });

  group('the route table', () {
    final routes = _allRoutes();

    /// Every spelling that used to render a screen of its own. Each must now
    /// redirect: a route that still builds a page is a second home for the
    /// same record, with its own history entry and its own pageKey.
    const legacy = [
      // encounter chart
      '/encounter/:encounterId',
      '/encounter-details/:encounterId',
      '/encounter-details',
      '/encounters',
      '/er-portal/:encounterId',
      '/er-portal/:erEncounterId/patient/:patientId/encounter/:encounterId',
      '/patients/:patientId/encounter/:encounterId',
      // patient chart
      '/er-portal/:encounterId/patient/:patientId',
      '/patient-timeline',
      // the timeline screen is retired; the patient page lists encounters
      '/patients/:patientId/timeline',
      // vitals
      '/encounter/:encounterId/vital',
      '/encounter-details/:encounterId/vital',
      '/er-portal/:encounterId/vital',
      '/er-portal/:erEncounterId/patient/:patientId/encounter/:encounterId/vital',
      '/er-portal/:erEncounterId/patient/:patientId/vital',
      '/patients/:patientId/encounter/:encounterId/vital',
      // anthropometrics
      '/anthropometric',
      '/encounter/:encounterId/anthropometric',
      '/encounter-details/:encounterId/anthropometric',
      '/er-portal/:encounterId/anthropometric',
      '/er-portal/:erEncounterId/patient/:patientId/encounter/:encounterId/anthropometric',
      '/er-portal/:erEncounterId/patient/:patientId/anthropometric',
      '/patients/:patientId/encounter/:encounterId/anthropometric',
      // clinical entry: the per-type form is gone, the composer is on the
      // notes tab
      '/patients/:patientId/encounter/:encounterId/entry',
      Routes.CLINICAL_ENTRY_FORM,
    ];

    for (final path in legacy) {
      test('$path redirects rather than renders', () {
        final route = routes[path];
        expect(route, isNotNull, reason: 'no route declared for $path');
        expect(
          route!.redirect,
          isNotNull,
          reason: '$path is a legacy spelling and must redirect',
        );
        expect(
          route.pageBuilder ?? route.builder,
          isNull,
          reason:
              '$path renders a screen; it should redirect to the '
              'canonical location instead',
        );
      });
    }

    /// The canonical locations, which are the only ones allowed to render.
    const canonical = [
      '/encounters/:encounterId',
      '/encounters/:encounterId/vital',
      '/encounters/:encounterId/anthropometric',
      '/patients/:patientId',
      '/patients/:patientId/anthropometric',
    ];

    for (final path in canonical) {
      test('$path renders', () {
        final route = routes[path];
        expect(route, isNotNull, reason: 'no route declared for $path');
        expect(route!.pageBuilder ?? route.builder, isNotNull);
      });
    }

    test('every route either renders or redirects', () {
      for (final entry in routes.entries) {
        final route = entry.value;
        expect(
          route.pageBuilder ?? route.builder ?? route.redirect,
          isNotNull,
          reason: '${entry.key} does nothing',
        );
      }
    });
  });

  group('the canonical form still scopes a tab', () {
    // Redirecting to a location the workspace could not read would trade a
    // cosmetic inconsistency for a broken tab strip.
    test('an encounter link names the encounter', () {
      final subject = LocationSubject.parse(AppLinks.encounter('e1'));
      expect(subject.encounterId, equals('e1'));
      expect(subject.kind, equals(TabKind.encounter));
    });

    test('sub-routes name it too', () {
      expect(
        LocationSubject.parse(AppLinks.encounterVitals('e1')).encounterId,
        equals('e1'),
      );
      expect(
        LocationSubject.parse(
          AppLinks.encounterAnthropometrics('e1', patientId: 'p1'),
        ).encounterId,
        equals('e1'),
      );
    });

    test('an MCI encounter link under mci-portal names the encounter', () {
      final subject = LocationSubject.parse('/mci-portal/e1/');
      expect(subject.encounterId, equals('e1'));
      expect(subject.kind, equals(TabKind.encounter));

      final subjectNoSlash = LocationSubject.parse('/mci-portal/e1');
      expect(subjectNoSlash.encounterId, equals('e1'));
      expect(subjectNoSlash.kind, equals(TabKind.encounter));

      // The board itself is the MCI portal's tab, not an encounter.
      final portalSubject = LocationSubject.parse('/mci-portal');
      expect(portalSubject.kind, equals(TabKind.portal));
      expect(portalSubject.encounterId, isNull);
    });

    test(
      'a patient link names the patient, not the encounter it came from',
      () {
        // `parentEncounterId` is a breadcrumb, not the subject: reading it as
        // one would file the patient's chart under the ER visit's tab.
        final subject = LocationSubject.parse(
          AppLinks.patient('p1', parentEncounterId: 'e0'),
        );
        expect(subject.patientId, equals('p1'));
        expect(subject.encounterId, isNull);
        expect(subject.kind, equals(TabKind.patient));
      },
    );

    test('the legacy spellings resolve to the same subject', () {
      // Kept parseable on purpose: a link stored before this change, or one in
      // a browser bookmark, still reaches the right chart via the redirect.
      for (final legacy in [
        '/encounter/e1',
        '/encounter-details/e1',
        '/encounter-details?encounterId=e1',
        '/encounters/e1',
        '/patients/p1/encounter/e1',
      ]) {
        expect(
          LocationSubject.parse(legacy).encounterId,
          equals('e1'),
          reason: legacy,
        );
      }
    });
  });

  group('encounter chart tabs', () {
    final config = AppRouter.router.configuration;
    final routes = _allRoutes();
    String fullPathOf(String location) =>
        config.findMatch(Uri.parse(location)).fullPath;

    test('every tab has a slug of its own that round-trips', () {
      final slugs = EncounterTab.values.map((t) => t.slug).toList();
      expect(slugs.toSet(), hasLength(slugs.length));
      for (final tab in EncounterTab.values) {
        expect(EncounterTab.fromSlug(tab.slug), tab);
      }
      expect(EncounterTab.fromSlug('nonsense'), isNull);
      expect(EncounterTab.fromSlug(null), isNull);
    });

    test('no slug collides with a chart sub-route or the tab-strip parser', () {
      // `vital`/`anthropometric` are real screens under the same prefix; the
      // rest are words LocationSubject reads as "an id follows".
      const reserved = {
        'vital', 'anthropometric', 'new', 'entry', //
        'patients', 'patient', 'encounter', 'encounters', 'encounter-details',
        'er-end-visit', 'er-portal', 'dossier', 'ot-portal', 'lab-portal',
        'radiology-portal',
      };
      for (final tab in EncounterTab.values) {
        expect(reserved, isNot(contains(tab.slug)), reason: tab.name);
      }
    });

    test('links name the tab, and the default tab has no segment', () {
      expect(
        AppLinks.encounter('e1', tab: EncounterTab.overview),
        '/encounters/e1',
      );
      expect(
        AppLinks.encounter('e1', tab: EncounterTab.medications),
        '/encounters/e1/medications',
      );
      expect(
        AppLinks.encounter(
          'e1',
          tab: EncounterTab.charts,
          parentEncounterId: 'e0',
        ),
        '/encounters/e1/charts?parentEncounterId=e0',
      );
    });

    test('the tab route does not shadow the chart sub-routes', () {
      // go_router takes the first route that matches, so `:tab` declared
      // before `/vital` would swallow it and render the chart instead of the
      // vitals form. This asks the real router which route wins.
      expect(fullPathOf('/encounters/e1'), '/encounters/:encounterId');
      expect(
        fullPathOf('/encounters/e1/medications'),
        '/encounters/:encounterId/:tab',
      );
      expect(
        fullPathOf('/encounters/e1/vital'),
        '/encounters/:encounterId/vital',
      );
      expect(
        fullPathOf('/encounters/e1/anthropometric'),
        '/encounters/:encounterId/anthropometric',
      );
    });

    /// `/er-portal?encounterId=` used to render a chart in the portal's own
    /// history slot, and the workspace shell had a special case to suppress
    /// its header for exactly that location. The shell's header is gone and
    /// the special case with it, so the invariant is defended here instead:
    /// the query parameter must still take the clinician to the chart.
    testWidgets('an encounterId on the ER portal goes to the chart', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final route = routes[Routes.ER_PORTAL]!;

      String? redirectOf(String location) =>
          route.redirect!(context, _stateFor(config, location)) as String?;

      expect(redirectOf(Routes.ER_PORTAL), isNull,
          reason: 'the bare portal renders itself');
      expect(redirectOf('${Routes.ER_PORTAL}?encounterId=e1'), '/encounters/e1');
      expect(redirectOf('${Routes.ER_PORTAL}?encounterId='), isNull,
          reason: 'an empty value is not a selection, so the portal stays');
    });

    testWidgets('the default and unknown tabs redirect to the bare chart', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final route = routes['/encounters/:encounterId/:tab']!;

      String? redirectOf(String location) =>
          route.redirect!(context, _stateFor(config, location)) as String?;

      expect(redirectOf('/encounters/e1/medications'), isNull);
      expect(redirectOf('/encounters/e1/disposition'), isNull);
      expect(redirectOf('/encounters/e1/overview'), '/encounters/e1');
      expect(redirectOf('/encounters/e1/no-such-tab'), '/encounters/e1');

      // A name shaped like a module key may be a module an administrator
      // added: kept until the catalogue says otherwise, then redirected.
      expect(redirectOf('/encounters/e1/nonsense'), isNull);
      ClinicalModuleCatalog.load(const [
        ClinicalModuleRecord(key: 'wound_care', name: 'Wound care'),
      ]);
      addTearDown(ClinicalModuleCatalog.reset);
      expect(redirectOf('/encounters/e1/wound_care'), isNull);
      expect(redirectOf('/encounters/e1/nonsense'), '/encounters/e1');
      expect(
        redirectOf('/encounters/e1/overview?parentEncounterId=e0'),
        '/encounters/e1?parentEncounterId=e0',
      );
    });

    testWidgets(
      'every tab is the same page, so switching does not rebuild it',
      (tester) async {
        await tester.pumpWidget(const SizedBox());
        final context = tester.element(find.byType(SizedBox));

        Page<dynamic> pageFor(String location) {
          final state = _stateFor(config, location);
          return routes[state.fullPath]!.pageBuilder!(context, state);
        }

        final bare = pageFor('/encounters/e1');
        final charts = pageFor('/encounters/e1/charts');
        expect(
          charts.key,
          bare.key,
          reason: 'a different key would tear the chart down on a tab click',
        );

        // The chart a location resolves to is now chosen at build time from
        // the encounter's service, so the page holds the dispatcher rather
        // than a view. What the route still owes is the tab, threaded intact.
        EncounterChartDispatcher chartOf(Page<dynamic> page) =>
            (page as NoTransitionPage).child as EncounterChartDispatcher;
        expect(chartOf(bare).tab.tab, EncounterTab.overview);
        expect(chartOf(charts).tab.tab, EncounterTab.charts);

        // Naming a tab does not ask for the full chart: an ER or clinic
        // visit opens it beside its board. Only a tab of an MCI casualty
        // does, whose rapid mode is the full chart's. The `view=full` switch
        // is gone; an old link that still carries it is the board.
        expect(chartOf(charts).forceFullChart, isFalse);
        expect(chartOf(bare).forceFullChart, isFalse);
        expect(
          chartOf(pageFor('/encounters/e1?view=full')).forceFullChart,
          isFalse,
        );
        expect(
          chartOf(pageFor('/encounters/e1/orders?view=full')).forceFullChart,
          isFalse,
        );
        expect(chartOf(pageFor('/mci-portal/e1/orders')).forceFullChart, isTrue);
        expect(chartOf(pageFor('/mci-portal/e1')).forceFullChart, isFalse);
      },
    );

    test('a tab location still scopes the workspace tab to the encounter', () {
      final subject = LocationSubject.parse('/encounters/e1/medications');
      expect(subject.encounterId, 'e1');
      expect(subject.kind, TabKind.encounter);
    });

    test('withoutEncounterTab strips only a chart tab', () {
      expect(
        AppLinks.withoutEncounterTab('/encounters/e1/orders?patientId=p1'),
        '/encounters/e1?patientId=p1',
      );
      expect(AppLinks.withoutEncounterTab('/encounters/e1'), '/encounters/e1');
      expect(
        AppLinks.withoutEncounterTab('/encounters/e1/vital'),
        '/encounters/e1/vital',
      );
      expect(
        AppLinks.withoutEncounterTab('/patients/p1/timeline'),
        '/patients/p1/timeline',
      );
    });
  });

  _editFormRoute();

  group('the clinical plan form', () {
    final config = AppRouter.router.configuration;
    final routes = _allRoutes();

    test('has a location of its own under the encounter', () {
      expect(AppLinks.encounterPlan('e1'), '/encounters/e1/plan');
      expect(
        AppLinks.encounterPlan(
          'e1',
          section: ActionCategory.disposition,
          type: PlanType.dispositionPlan,
        ),
        '/encounters/e1/plan?section=disposition&type=dispositionPlan',
      );
      expect(AppLinks.encounterPlan(null), Routes.DASHBOARD);
    });

    test('is its own route, not read as a chart tab', () {
      // `:tab` would otherwise claim `plan`, fail to find such a tab and
      // redirect the clinician to the chart's Overview.
      expect(EncounterTab.fromSlug('plan'), isNull);
      expect(
        config.findMatch(Uri.parse('/encounters/e1/plan')).fullPath,
        '/encounters/:encounterId/plan',
      );
      final route = routes['/encounters/:encounterId/plan'];
      expect(route?.pageBuilder, isNotNull);
    });

    testWidgets('every section is the same page, so switching keeps the form', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));

      Page<dynamic> pageFor(String location) {
        final state = _stateFor(config, location);
        return routes[state.fullPath]!.pageBuilder!(context, state);
      }

      ClinicalPlanFormView viewOf(Page<dynamic> page) =>
          ((page as NoTransitionPage).child as Authorized).child
              as ClinicalPlanFormView;

      final labs = pageFor('/encounters/e1/plan?section=laboratory');
      final discharge = pageFor(
        '/encounters/e1/plan?section=disposition&type=dispositionPlan',
      );
      expect(
        discharge.key,
        labs.key,
        reason: 'a new key would rebuild the form and drop its state',
      );
      expect(
        pageFor('/encounters/e2/plan').key,
        isNot(labs.key),
        reason: 'another encounter is another plan',
      );

      expect(viewOf(labs).section, ActionCategory.laboratory);
      expect(viewOf(discharge).section, ActionCategory.disposition);
      expect(viewOf(discharge).type, PlanType.dispositionPlan);
      // No section, or one the app does not know: the form's default.
      expect(
        viewOf(pageFor('/encounters/e1/plan')).section,
        ActionCategory.laboratory,
      );
      expect(
        viewOf(pageFor('/encounters/e1/plan?section=nonsense')).section,
        ActionCategory.laboratory,
      );
    });

    test('scopes the workspace tab to its encounter', () {
      expect(
        LocationSubject.parse(
          '/encounters/e1/plan?section=radiology',
        ).encounterId,
        'e1',
      );
    });

    test('its section is a view of one screen, like a chart tab', () {
      expect(
        AppLinks.screenOf('/encounters/e1/plan?section=radiology&type=custom'),
        '/encounters/e1/plan?type=custom',
      );
      expect(
        AppLinks.screenOf('/encounters/e1/plan?section=radiology'),
        '/encounters/e1/plan',
      );
      expect(AppLinks.screenOf('/encounters/e1/orders'), '/encounters/e1');
      expect(
        AppLinks.screenOf('/patients/p1?section=x'),
        '/patients/p1?section=x',
      );
    });

    testWidgets('is gated on createClinicalPlan', (tester) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final state = _stateFor(config, '/encounters/e1/plan');
      final page = routes[state.fullPath]!.pageBuilder!(context, state);

      final gate = (page as NoTransitionPage).child;
      expect(gate, isA<Authorized>(),
          reason: 'a typed or shared link must not skip the permission');
      expect((gate as Authorized).permission, AppPermissions.createClinicalPlan);
      expect(gate.asPage, isTrue,
          reason: 'a denial should say so, not render an empty page');
    });

    testWidgets('without it, the link shows the not-authorized screen', (
      tester,
    ) async {
      addTearDown(Get.reset);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      // Nurses may not create plans in the offline role matrix.
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Test Nurse',
        email: 'n@x.org',
        role: 'nurse',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(auth.permissionsReady, isTrue, reason: 'roles did not load');

      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final state = _stateFor(config, '/encounters/e1/plan?section=radiology');
      final page = routes[state.fullPath]!.pageBuilder!(context, state);
      await tester.pumpWidget(
        MaterialApp(home: (page as NoTransitionPage).child),
      );
      await tester.pump();

      expect(find.text('You do not have permission to open this screen.'),
          findsOneWidget);
      expect(find.byType(ClinicalPlanFormView), findsNothing);
    });

    test('is a place, not a chart tab', () {
      // So going chart -> plan form is a step back through the workspace tab,
      // unlike moving between the chart's own tabs.
      expect(
        AppLinks.withoutEncounterTab('/encounters/e1/plan'),
        '/encounters/e1/plan',
      );
    });
  });
}

void _editFormRoute() {
  group('editing an existing visit', () {
    final config = AppRouter.router.configuration;
    final routes = _allRoutes();

    test('is its own route, not read as a chart tab', () {
      expect(ChartTab.fromSlug('edit'), isNull);
      expect(
        config.findMatch(Uri.parse('/encounters/e1/edit')).fullPath,
        '/encounters/:encounterId/edit',
      );
    });

    testWidgets('is gated on editEncounter and loads the visit by id', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final state = _stateFor(config, '/encounters/e1/edit');
      final page = routes[state.fullPath]!.pageBuilder!(context, state);

      final gate = (page as NoTransitionPage).child;
      expect(gate, isA<Authorized>());
      expect((gate as Authorized).permission, AppPermissions.editEncounter);
      expect(gate.asPage, isTrue);
      expect(gate.child, isA<EncounterEditView>());
      expect((gate.child as EncounterEditView).encounterId, 'e1');
    });
  });
}

/// Every [GoRoute] in the app, keyed by its declared path.
Map<String, GoRoute> _allRoutes() {
  final found = <String, GoRoute>{};
  void walk(List<RouteBase> routes) {
    for (final route in routes) {
      if (route is GoRoute) found[route.path] = route;
      walk(route.routes);
    }
  }

  walk(AppRouter.router.configuration.routes);
  return found;
}

/// The state the router would hand a route for [location], redirects aside.
GoRouterState _stateFor(RouteConfiguration config, String location) {
  final uri = Uri.parse(location);
  final match = config.findMatch(uri);
  return GoRouterState(
    config,
    uri: uri,
    matchedLocation: uri.path,
    fullPath: match.fullPath,
    pathParameters: match.pathParameters,
    pageKey: const ValueKey<String>('test'),
  );
}
