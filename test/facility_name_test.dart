// The facility has a name (hospital_settings.facility_name): "Field
// Hospital" until whoever configures the facility sets it, read once a user
// signs in, remembered on the device, and shown in Settings where the
// configurer changes it and nobody else does.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fieldhospital/data/repositories/auth_repository.dart';
import 'package:fieldhospital/data/services/auth_service.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/data/services/device_settings.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/dashboard/widgets/facility_name_panel.dart';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  group('FacilityIdentity', () {
    test('is "Field Hospital" when nothing is registered', () {
      expect(FacilityIdentity.currentName, 'Field Hospital');
      expect(FacilityIdentity.defaultName, 'Field Hospital');
    });

    test('reads the name a user signs in to, and remembers it on the device', () async {
      SharedPreferences.setMockInitialValues({});
      final device = Get.put(DeviceSettings());
      await device.load();
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      await db.setFacilityName('Riverside District Hospital');

      final facility = Get.put(FacilityIdentity());
      expect(facility.name.value, 'Field Hospital');

      await auth.login('admin@fieldhospital.local', 'pw');
      await Future<void>.delayed(Duration.zero);
      expect(facility.name.value, 'Riverside District Hospital');
      expect(FacilityIdentity.currentName, 'Riverside District Hospital');
      expect(device.facilityName.value, 'Riverside District Hospital');
    });

    test('a device that has signed in before shows the remembered name before anyone signs in', () async {
      SharedPreferences.setMockInitialValues({'facility.name': 'Hilltop Clinic'});
      final device = Get.put(DeviceSettings());
      final facility = Get.put(FacilityIdentity());
      expect(facility.name.value, 'Field Hospital');
      await device.load();
      expect(facility.name.value, 'Hilltop Clinic');
    });

    test('rename writes through and refuses an empty name', () async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final facility = Get.put(FacilityIdentity());
      await facility.rename('  Hilltop Clinic ');
      expect(await db.getFacilityName(), 'Hilltop Clinic');
      expect(facility.name.value, 'Hilltop Clinic');
      expect(() => facility.rename('   '), throwsStateError);
      expect(() => facility.rename('x' * 81), throwsStateError);
    });
  });

  group('FacilityNamePanel', () {
    Future<void> pump(WidgetTester tester, String role) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      Get.put<DatabaseService>(MockDatabaseService());
      final mockAuth = MockAuthService();
      Get.put<AuthService>(mockAuth);
      final auth = Get.put(AuthController(AuthRepository(mockAuth)));
      // The permission matrix decides who sees Change, as in settings_page_test.
      await tester.runAsync(() async {
        await mockAuth.login('$role@fieldhospital.local', 'pw');
        await auth.loadRolesCache();
      });
      Get.put(FacilityIdentity());
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(body: SingleChildScrollView(child: FacilityNamePanel())),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    testWidgets('shows the name; whoever configures the facility changes it', (tester) async {
      await pump(tester, 'admin');
      expect(find.byKey(const Key('facility-name')), findsOneWidget);
      expect(find.text('Field Hospital'), findsOneWidget);

      await tester.tap(find.byKey(const Key('facility-name-change')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('facility-name-field')), 'Riverside District Hospital');
      await tester.tap(find.byKey(const Key('facility-name-save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Riverside District Hospital'), findsOneWidget);
      expect(await Get.find<DatabaseService>().getFacilityName(), 'Riverside District Hospital');
      expect(FacilityIdentity.currentName, 'Riverside District Hospital');
    });

    testWidgets('a nurse reads it and finds no Change', (tester) async {
      await pump(tester, 'nurse');
      expect(find.text('Field Hospital'), findsOneWidget);
      expect(find.byKey(const Key('facility-name-change')), findsNothing);
    });
  });
}
