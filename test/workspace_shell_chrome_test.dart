import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/views/workspace_shell.dart';

/// As of Stage 2 the sidebar and tab strip render on every authenticated
/// route. The *header* — greeting, palette trigger, Schedule Visit — stays
/// exclusive to dashboard sections, because detail and form screens supply
/// their own AppBar and would otherwise show two stacked titles.
/// See docs/patient-tabs-design.md.
void main() {
  group('WorkspaceShell.hasHeader', () {
    test('dashboard sections carry the chrome', () {
      for (final location in const [
        Routes.DASHBOARD,
        Routes.PATIENTS,
        Routes.OPD_PORTAL,
        Routes.ER_PORTAL,
        Routes.OT_PORTAL,
        Routes.INPATIENT_PORTAL,
        Routes.SETTINGS,
        Routes.LAB_PORTAL,
        Routes.RADIOLOGY_PORTAL,
        Routes.USER_MANAGEMENT,
      ]) {
        expect(
          WorkspaceShell.hasHeader(location),
          isTrue,
          reason: '$location is a dashboard section and shows the header',
        );
      }
    });

    test('detail and form screens supply their own AppBar instead', () {
      for (final location in const [
        '/patients/p1',
        '/patients/p1/timeline',
        '/patients/p1/encounter/e1',
        '/patients/p1/encounter/e1/vital',
        '/encounters/e1',
        '/encounter/e1/anthropometric',
        '/dossier/s1',
        '/ot-portal/dossier/s1',
        '/er-portal/e1',
        '/er-portal/e1/patient/p1',
        '/profile',
        '/login',
      ]) {
        expect(
          WorkspaceShell.hasHeader(location),
          isFalse,
          reason: '$location renders its own Scaffold/AppBar',
        );
      }
    });

    test('/er-portal with an encounterId renders a detail view, not the portal', () {
      // Mirrors the conditional pageBuilder for Routes.ER_PORTAL in AppRouter:
      // the query parameter swaps the portal out for EncounterDetailView.
      expect(WorkspaceShell.hasHeader(Routes.ER_PORTAL), isTrue);
      expect(
        WorkspaceShell.hasHeader('${Routes.ER_PORTAL}?encounterId=e1'),
        isFalse,
      );
      // An empty value is not a real selection, so the portal still shows.
      expect(
        WorkspaceShell.hasHeader('${Routes.ER_PORTAL}?encounterId='),
        isTrue,
      );
    });

    test('unrelated query parameters do not suppress the header', () {
      expect(WorkspaceShell.hasHeader('${Routes.PATIENTS}?q=ahmed'), isTrue);
    });
  });

  group('WorkspaceShell.sectionIndexForLocation', () {
    test('maps each section to the sidebar index it highlights', () {
      expect(WorkspaceShell.sectionIndexForLocation(Routes.DASHBOARD), 0);
      expect(WorkspaceShell.sectionIndexForLocation(Routes.PATIENTS), 1);
      expect(WorkspaceShell.sectionIndexForLocation(Routes.SETTINGS), 6);
      expect(WorkspaceShell.sectionIndexForLocation(Routes.USER_MANAGEMENT), 9);
    });

    test('ignores query parameters when resolving the section', () {
      expect(
        WorkspaceShell.sectionIndexForLocation('${Routes.ER_PORTAL}?encounterId=e1'),
        3,
      );
    });

    test('returns null for non-section locations', () {
      expect(WorkspaceShell.sectionIndexForLocation('/patients/p1'), isNull);
      expect(WorkspaceShell.sectionIndexForLocation('/dossier/s1'), isNull);
    });
  });
}
