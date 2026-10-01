// Opening the Patient Directory and opening a patient's chart are
// permissions, and every way into a chart asks the second one.
//
// The chart gate lives in the workspace shell rather than on each route, so
// what is worth pinning down is the question it asks of a location: every
// spelling of a patient or encounter answers view_patient_chart, and nothing
// else does — a lab request or a dossier keeps its own gate, and a portal
// must stay open to the people working it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/views/workspace_shell.dart';
import 'package:icrc_fieldhospital/ui/widgets/authorized.dart';

void main() {
  test('both are on the roles screen, and they are two permissions', () {
    final codes = AppPermissions.all.map((p) => p.code).toSet();
    expect(codes, contains(AppPermissions.accessPatientDirectory));
    expect(codes, contains(AppPermissions.viewPatientChart));
    expect(
      AppPermissions.accessPatientDirectory,
      isNot(AppPermissions.viewPatientChart),
    );
  });

  test('the directory is gated as a section', () {
    expect(
      AppRouter.sectionPermissionFor(Routes.PATIENTS),
      AppPermissions.accessPatientDirectory,
    );
  });

  group('every location that opens a chart asks for view_patient_chart', () {
    for (final location in [
      '/patients/p1',
      '/patients/p1/timeline',
      '/patients/p1/encounters/new',
      '/patients/p1/anthropometric',
      '/encounters/e1',
      '/encounters/e1/medications',
      '/encounters/e1/vital',
      '/encounters/e1/plan?section=laboratory',
      '/encounters/e1/anthropometric?patientId=p1',
      '/mci-portal/e1',
      '/mci-portal/e1/charts',
    ]) {
      test(location, () {
        expect(
          WorkspaceShell.chartPermissionFor(location),
          AppPermissions.viewPatientChart,
        );
      });
    }
  });

  group('and nothing else does', () {
    for (final location in [
      Routes.DASHBOARD,
      Routes.PATIENTS,
      '${Routes.PATIENTS}?q=ahmed',
      Routes.LAB_PORTAL,
      '/lab-portal/r1',
      '/radiology-portal/r1',
      '/dossier/s1',
      Routes.MCI_PORTAL,
    ]) {
      test(location, () {
        expect(WorkspaceShell.chartPermissionFor(location), isNull);
      });
    }
  });

  group('the offline role matrix', () {
    final roles = {for (final r in MockAuthService.mockRoles) r.id: r};

    test('clinical roles hold both', () {
      for (final id in [
        'admin',
        'doctor',
        'surgeon',
        'anesthetist',
        'nurse',
        'pharmacist',
        'physiotherapist',
        'mhpssCounsellor',
      ]) {
        expect(
          roles[id]!.hasPermission(AppPermissions.viewPatientChart),
          isTrue,
          reason: '$id lost the chart',
        );
        expect(
          roles[id]!.hasPermission(AppPermissions.accessPatientDirectory),
          isTrue,
          reason: '$id lost the directory',
        );
      }
    });

    test('bench roles hold neither', () {
      for (final id in ['labTech', 'xrayTech']) {
        expect(roles[id]!.hasPermission(AppPermissions.viewPatientChart),
            isFalse);
        expect(roles[id]!.hasPermission(AppPermissions.accessPatientDirectory),
            isFalse);
      }
    });
  });

  testWidgets('without it, a chart shows the not-authorized screen', (
    tester,
  ) async {
    addTearDown(Get.reset);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Test Technician',
      email: 't@x.org',
      role: 'labTech',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(auth.permissionsReady, isTrue, reason: 'roles did not load');

    await tester.pumpWidget(
      MaterialApp(
        home: Authorized.page(
          permission: WorkspaceShell.chartPermissionFor('/encounters/e1')!,
          child: const Text('the chart'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('You do not have permission to open this screen.'),
        findsOneWidget);
    expect(find.text('the chart'), findsNothing);
  });
}
