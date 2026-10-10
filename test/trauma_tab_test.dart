// The admission's Trauma tab reads the same records the ER wrote
// (docs/trauma-assessment-design.md, phase 5): this visit's surveys and
// injuries to record and edit, and, read-only, what the ER visit the
// patient came from found.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/primary_survey.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/trauma_tab.dart';

final _t0 = DateTime(2026, 10, 10, 9);

void main() {
  setUp(Get.reset);
  tearDown(() {
    AppToast.clearAll();
    Get.reset();
  });

  testWidgets(
    "shows the ER visit's surveys and injuries, read-only, under the admission's",
    (tester) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Dr. Haddad',
        email: 'd@x.org',
        role: 'doctor',
      );
      auth.rolesMap.assignAll({
        for (final r in MockAuthService.mockRoles) r.id: r,
      });
      auth.rolesLoaded.value = true;

      final er = ClinicalService(
        id: 'er1',
        patientId: 'p1',
        type: ServiceType.er,
        timestamp: _t0,
        anatomicalInjuries: const [
          AnatomicalInjury(id: 'i1', bodyRegion: 'Left thigh', finding: 'GSW'),
        ],
      );
      final admission = ClinicalService(
        id: 'adm1',
        patientId: 'p1',
        type: ServiceType.admission,
        timestamp: _t0.add(const Duration(hours: 3)),
        parentEncounterId: 'er1',
      );
      await tester.runAsync(() async {
        await db.addEncounter(er);
        await db.addEncounter(admission);
        await db.recordPrimarySurvey(
          PrimarySurvey(
            id: 's1',
            patientId: 'p1',
            encounterId: 'er1',
            surveyedAt: _t0.add(const Duration(minutes: 10)),
            airway: SurveyAirway.patent,
          ),
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: TraumaTab(
              patient: Patient(
                id: 'p1',
                name: 'Test Patient',
                dateOfBirth: DateTime(1990),
                nationalId: 'N1',
                gender: Gender.male,
                phoneNumbers: const [],
                createdAt: _t0,
                updatedAt: _t0,
              ),
              encounter: admission,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }

      expect(
        find.byKey(const Key('trauma-tab-came-from-surveys')),
        findsOneWidget,
      );
      expect(find.text('Primary surveys in the ER'), findsOneWidget);
      expect(find.text('Injuries found in the ER (1)'), findsOneWidget);
      // The admission's own list is editable; the ER visit's is read here.
      expect(
        find.byKey(const ValueKey('injury-list-edit-adm1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('injury-list-edit-er1')), findsNothing);
    },
  );
}
