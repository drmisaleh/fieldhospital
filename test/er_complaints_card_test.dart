// A visit's complaints on the ER chart (20261231300000): a correction
// recomposes the line and adds the modules the new complaints add, never one
// a clinician took off and never on a closed visit; a complaint's modules are
// offered as chips on the chart, MHPSS among them; and the card shows the
// complaints, a confidential one marked, and corrects them.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/presenting_complaint.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_complaints_card.dart';

class _SignedIn extends MockAuthService {
  @override
  UserProfile? get currentUser => UserProfile(
    uid: 'u1',
    name: 'Doctor',
    email: 'd@x.org',
    role: AppRoles.admin,
  );
}

ClinicalService _visit(String patientId) => ClinicalService(
  id: '',
  patientId: patientId,
  type: ServiceType.er,
  timestamp: DateTime.now(),
  triageLevel: ErTriageLevel.urgent,
);

Patient _patient() => Patient(
  id: 'p1',
  name: 'Test',
  dateOfBirth: DateTime(1990),
  nationalId: 'X',
  gender: Gender.male,
  phoneNumbers: const [],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  late MockDatabaseService db;
  setUp(() {
    Get.put<AuthService>(_SignedIn());
    db = MockDatabaseService();
  });
  tearDown(() {
    AppToast.clearAll();
    Get.reset();
  });

  Future<ClinicalService> stored(String id) async =>
      (await db.getEncountersStream('p1').first).firstWhere((e) => e.id == id);

  group('correcting a visit\'s complaints', () {
    test('recomposes the line and adds what the new complaint adds', () async {
      final id = await db.startErVisit(
        visit: _visit('p1'),
        complaints: const [EncounterComplaint(code: 'SYS_FEVER')],
      );
      final line = await db.setEncounterComplaints(
        id,
        const [EncounterComplaint(code: 'ENV_BURN', detail: 'both hands')],
        addModules: const [ClinicalModule.burns],
      );
      expect(line, 'Thermal burn (both hands)');
      final visit = await stored(id);
      expect(visit.chiefComplaint, line);
      expect(visit.modules, contains(ClinicalModule.burns));
      expect(
        (await db.getEncounterComplaintsStream(id).first).single.code,
        'ENV_BURN',
      );
    });

    test('never puts back a module a clinician took off', () async {
      final id = await db.startErVisit(visit: _visit('p1'));
      final enc = await stored(id);
      await db.setEncounterModules(
        id,
        enc.modules ?? const [],
        {...enc.moduleSources, 'trauma': ModuleSource.removed},
        const {},
      );
      await db.setEncounterComplaints(
        id,
        const [EncounterComplaint(code: 'TRAU_GSW')],
        addModules: const [ClinicalModule.trauma],
      );
      expect(
        (await stored(id)).modules ?? const [],
        isNot(contains(ClinicalModule.trauma)),
      );
    });

    test('a closed visit is not changed', () async {
      final id = await db.startErVisit(visit: _visit('p1'));
      await db.patchEncounter(id, {
        'dischargeDateTime': DateTime.now().toIso8601String(),
      });
      expect(
        () => db.setEncounterComplaints(id, const [
          EncounterComplaint(code: 'SYS_FEVER'),
        ]),
        throwsStateError,
      );
    });
  });

  test(
    'a complaint\'s modules are offered on the chart, MHPSS among them',
    () async {
      final ctrl = Get.put(PatientController(PatientRepository(db)));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final visit = ClinicalService(
        id: 'e1',
        patientId: 'p1',
        type: ServiceType.er,
        timestamp: DateTime.now(),
        modules: const [],
      );
      expect(
        ctrl.suggestedModulesFor(visit, _patient()),
        isNot(contains(ClinicalModule.mhpss)),
      );
      expect(
        ctrl.suggestedModulesFor(
          visit,
          _patient(),
          complaintCodes: const ['NEUR_SUICIDE'],
        ),
        contains(ClinicalModule.mhpss),
      );
      // Trauma the desk unticked is offered again.
      expect(
        ctrl.suggestedModulesFor(
          visit,
          _patient(),
          complaintCodes: const ['TRAU_GSW'],
        ),
        contains(ClinicalModule.trauma),
      );
    },
  );

  group('the card', () {
    Future<String> pump(
      WidgetTester tester, {
      Size size = const Size(1000, 1200),
      double scale = 1.0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Doctor',
        email: 'd@x.org',
        role: AppRoles.admin,
      );
      Get.put<DatabaseService>(db);
      Get.put(PatientController(PatientRepository(db)));
      final id = (await tester.runAsync(
        () => db.startErVisit(
          visit: _visit('p1'),
          complaints: const [
            EncounterComplaint(code: 'TRAU_GSW', detail: 'L thigh'),
            EncounterComplaint(code: 'TRAU_SV'),
          ],
        ),
      ))!;
      final visit = (await tester.runAsync(() => stored(id)))!;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ErComplaintsCard(
                encounter: visit,
                patient: _patient(),
                canEdit: true,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      return id;
    }

    testWidgets(
      'shows the complaints, the main one first, a confidential one marked',
      (tester) async {
        await pump(tester);
        expect(find.text('Gunshot wound'), findsOneWidget);
        expect(find.text('L thigh'), findsOneWidget);
        expect(find.text('Sexual violence'), findsOneWidget);
        expect(find.text('Confidential'), findsOneWidget);
        expect(find.text('Main'), findsOneWidget);
      },
    );

    testWidgets('a correction is saved', (tester) async {
      final id = await pump(tester);
      await tester.tap(find.byKey(const Key('er-complaints-edit')));
      await tester.pump(const Duration(milliseconds: 300));
      // Make the second complaint the main one.
      await tester.tap(
        find
            .byKey(const ValueKey('complaint-picked-TRAU_SV'))
            .hitTestable()
            .first,
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('er-complaints-save')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final rows = (await tester.runAsync(
        () => db.getEncounterComplaintsStream(id).first,
      ))!;
      expect(rows.map((c) => c.code), ['TRAU_SV', 'TRAU_GSW']);
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await pump(tester, size: const Size(360, 800), scale: 2.0);
      expect(tester.takeException(), isNull);
    });
  });
}
