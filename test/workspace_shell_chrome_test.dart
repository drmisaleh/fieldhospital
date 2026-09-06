import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/views/workspace_shell.dart';

/// Stage 1 of the multi-patient tabs work moved the sidebar/header into a
/// ShellRoute that now wraps *every* authenticated route. `hasChrome` is what
/// preserves the pre-existing look: dashboard sections keep the chrome, detail
/// and form screens stay full-bleed and supply their own Scaffold/AppBar.
///
/// Stage 2 deletes this predicate and renders chrome everywhere (a tab strip is
/// only useful if it stays visible while a patient is open), so these tests
/// exist to pin the Stage 1 behavior until that switch is deliberate.
/// See docs/patient-tabs-design.md.
void main() {
  group('WorkspaceShell.hasChrome', () {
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
          WorkspaceShell.hasChrome(location),
          isTrue,
          reason: '$location is a dashboard section and had chrome before Stage 1',
        );
      }
    });

    test('detail and form screens stay full-bleed', () {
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
          WorkspaceShell.hasChrome(location),
          isFalse,
          reason: '$location renders its own Scaffold/AppBar',
        );
      }
    });

    test('/er-portal with an encounterId renders a detail view, not the portal', () {
      // Mirrors the conditional pageBuilder for Routes.ER_PORTAL in AppRouter:
      // the query parameter swaps the portal out for EncounterDetailView.
      expect(WorkspaceShell.hasChrome(Routes.ER_PORTAL), isTrue);
      expect(
        WorkspaceShell.hasChrome('${Routes.ER_PORTAL}?encounterId=e1'),
        isFalse,
      );
      // An empty value is not a real selection, so the portal still shows.
      expect(
        WorkspaceShell.hasChrome('${Routes.ER_PORTAL}?encounterId='),
        isTrue,
      );
    });

    test('unrelated query parameters do not suppress the chrome', () {
      expect(WorkspaceShell.hasChrome('${Routes.PATIENTS}?q=ahmed'), isTrue);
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
