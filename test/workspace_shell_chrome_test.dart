import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/views/workspace_shell.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/tab_strip.dart';

/// The workspace chrome: one sidebar and one tab strip, on every
/// authenticated route.
///
/// There used to be two chrome rows. Dashboard sections got a header - a
/// greeting, the palette trigger and Schedule Visit - while detail screens
/// got the tab strip carrying the palette instead, because a header there
/// would stack two titles above their own AppBar. `WorkspaceShell.hasHeader`
/// decided between them, and these tests covered that decision.
///
/// The header is gone: the palette and the mobile menu button moved into the
/// tab strip, which now renders everywhere, and Schedule Visit lives in the
/// ER and OPD portals that actually use it. So there is no longer a decision
/// to test, and the tests that covered it are gone with it. What remains is
/// the sidebar selection map and the strip itself.
///
/// The one invariant those tests also guarded - that an encounterId on the ER
/// portal takes you to the chart rather than the portal - is now defended in
/// encounter_route_canonicalisation_test.dart, where the router's redirect
/// can be called directly.
///
/// See docs/patient-tabs-design.md.
void main() {
  group('WorkspaceShell.sectionIndexForLocation', () {
    test('maps each section to the sidebar index it highlights', () {
      expect(WorkspaceShell.sectionIndexForLocation(Routes.DASHBOARD), 0);
      expect(WorkspaceShell.sectionIndexForLocation(Routes.PATIENTS), 1);
      expect(WorkspaceShell.sectionIndexForLocation(Routes.SETTINGS), 6);
      expect(WorkspaceShell.sectionIndexForLocation(Routes.USER_MANAGEMENT), 9);
      expect(
        WorkspaceShell.sectionIndexForLocation(Routes.PATHWAYS_PORTAL),
        13,
      );
    });

    test('every portal in the sidebar can be highlighted', () {
      // A section missing from the map renders without a sidebar selection,
      // which reads as "you are nowhere".
      for (final route in const [
        Routes.DASHBOARD,
        Routes.PATIENTS,
        Routes.OPD_PORTAL,
        Routes.ER_PORTAL,
        Routes.OT_PORTAL,
        Routes.INPATIENT_PORTAL,
        Routes.PATHWAYS_PORTAL,
        Routes.SETTINGS,
        Routes.LAB_PORTAL,
        Routes.RADIOLOGY_PORTAL,
        Routes.PHARMACY_PORTAL,
        Routes.USER_MANAGEMENT,
        Routes.ROSTER,
      ]) {
        expect(
          WorkspaceShell.sectionIndexForLocation(route),
          isNotNull,
          reason: '$route is a dashboard section and must be selectable',
        );
      }
    });

    test('the sidebar indices are unique', () {
      // Two sections sharing an index highlight each other.
      const sections = [
        Routes.DASHBOARD,
        Routes.PATIENTS,
        Routes.OPD_PORTAL,
        Routes.ER_PORTAL,
        Routes.OT_PORTAL,
        Routes.INPATIENT_PORTAL,
        Routes.PATHWAYS_PORTAL,
        Routes.SETTINGS,
        Routes.LAB_PORTAL,
        Routes.RADIOLOGY_PORTAL,
        Routes.PHARMACY_PORTAL,
        Routes.USER_MANAGEMENT,
      ];
      final indices = sections
          .map(WorkspaceShell.sectionIndexForLocation)
          .toList();
      expect(indices.toSet(), hasLength(indices.length));
    });

    test('ignores query parameters when resolving the section', () {
      expect(
        WorkspaceShell.sectionIndexForLocation(
          '${Routes.ER_PORTAL}?encounterId=e1',
        ),
        3,
      );
    });

    test('returns null for non-section locations', () {
      expect(WorkspaceShell.sectionIndexForLocation('/patients/p1'), isNull);
      expect(WorkspaceShell.sectionIndexForLocation('/dossier/s1'), isNull);
    });
  });

  group('TabStrip mobile drawer trigger button', () {
    setUp(() {
      Get.put(TabsController(rememberTabs: false));
    });
    tearDown(Get.reset);

    testWidgets('renders mobile menu button when showMenuButton is true', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TabStrip(showMenuButton: true))),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('mobile-tab-strip-menu-button')),
        findsOneWidget,
      );
    });

    testWidgets(
      'does not render mobile menu button when showMenuButton is false',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: TabStrip(showMenuButton: false)),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('mobile-tab-strip-menu-button')),
          findsNothing,
        );
      },
    );

    testWidgets('tapping mobile menu button opens the Scaffold drawer', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            drawer: Drawer(child: Text('Sidebar Drawer Content')),
            body: TabStrip(showMenuButton: true),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Sidebar Drawer Content'), findsNothing);

      await tester.tap(find.byKey(const Key('mobile-tab-strip-menu-button')));
      await tester.pumpAndSettle();

      expect(find.text('Sidebar Drawer Content'), findsOneWidget);
    });
  });
}
