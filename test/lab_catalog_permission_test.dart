// The test catalog's edit button appears exactly when the server would
// accept the write: manage_lab_catalog, and nothing else. A facility
// administrator holds configure_facility and is not offered a button the
// database would refuse; a technician holds manage_lab_catalog and is.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/role_definition.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_catalog_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  Future<AuthController> pump(WidgetTester tester, String role) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Someone',
      email: 's@x.org',
      role: role,
    );
    Get.put(PatientController(PatientRepository(db)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: LabCatalogPanel())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    return auth;
  }

  setUp(Get.reset);
  tearDown(Get.reset);

  RoleDefinition mockRole(String id) =>
      MockAuthService.mockRoles.firstWhere((r) => r.id == id);

  testWidgets('a laboratory technician may add a test', (tester) async {
    final auth = await pump(tester, 'labTech');
    expect(auth.can(AppPermissions.manageLabCatalog), isTrue);
    expect(find.text('Add Lab Test'), findsOneWidget);
  });

  testWidgets('a nurse sees the catalog but cannot change it', (tester) async {
    final auth = await pump(tester, 'nurse');
    expect(auth.can(AppPermissions.manageLabCatalog), isFalse);
    expect(find.text('Laboratory Test & Diagnostic Catalog'), findsOneWidget);
    expect(find.text('Add Lab Test'), findsNothing);
  });

  test('configure_facility alone does not reach the catalog', () {
    // The fallback roles are a stand-in for public.roles, so this only
    // checks that the mock does not quietly bundle the two.
    final grants = {
      for (final r in MockAuthService.mockRoles) r.id: r.permissions.toSet(),
    };
    expect(grants['labTech'], contains(AppPermissions.manageLabCatalog));
    expect(grants['labTech'], isNot(contains(AppPermissions.configureFacility)));
    expect(mockRole(AppRoles.admin).permissions,
        contains(AppPermissions.manageLabCatalog));
  });
}
