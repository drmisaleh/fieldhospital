import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_encounter_resuscitation_tab.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_encounter_orders_disposition_tab.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';

/// Records what the tab places outside a plan.
class _PlacedDb extends MockDatabaseService {
  final placed = <List<ClinicalAction>>[];

  @override
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  }) async {
    placed.add(actions);
    return 'list';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late PatientController patientCtrl;

  final testPatient = Patient(
    id: 'pt-mci-101',
    name: 'Unknown Red Casualty 04',
    nationalId: '',
    gender: Gender.male,
    dateOfBirth: DateTime(1995, 1, 1),
    phoneNumbers: const [],
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final testEncounter = ClinicalService(
    id: 'enc-mci-101',
    patientId: 'pt-mci-101',
    mciIncidentId: 'test-incident-uuid-1234',
    casualtyTag: 'MCI-04',
    type: ServiceType.er,
    timestamp: DateTime.now(),
    triageLevel: ErTriageLevel.immediate,
  );

  setUp(() {
    Get.reset();
    final mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
    Get.put<PatientRepository>(PatientRepository(mockDb));

    Get.put<PatientSessionRegistry>(PatientSessionRegistry());
    Get.put<DashboardController>(DashboardController());
    patientCtrl = Get.put<PatientController>(PatientController(Get.find<PatientRepository>()));
    Get.put<MciController>(MciController(db: mockDb, autoStartTimer: false));

    patientCtrl.allEncounters.assignAll([testEncounter]);
    patientCtrl.patients.assignAll([testPatient]);
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('MciEncounterResuscitationTab renders MARCHE, Vitals, and Header', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MciEncounterResuscitationTab(
              patient: testPatient,
              encounter: testEncounter,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Casualty Tag & Acuity badge
    expect(find.text('MCI-04'), findsWidgets);
    expect(find.text('RED — IMMEDIATE'), findsOneWidget);

    // Verify MARCHE Protocol sections
    expect(find.text('Primary Survey (MARCHE / ATLS)'), findsOneWidget);
    expect(find.text('M: Massive Bleeding'), findsOneWidget);
    expect(find.text('A: Airway'), findsOneWidget);
    expect(find.text('R: Respiration'), findsOneWidget);
    expect(find.text('C: Circulation'), findsOneWidget);
    expect(find.text('H: Hypothermia/Neuro'), findsOneWidget);

    // Verify Rapid Vitals Section
    expect(find.text('Rapid Vitals'), findsOneWidget);
    expect(find.text('Record Vitals'), findsOneWidget);
  });

  /// Signs in as [role]: placing an order needs create_clinical_plan.
  Future<void> signInAs(WidgetTester tester, String role) async {
    final auth = Get.put(AuthController(AuthRepository(Get.find<AuthService>())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Test', email: 't@x.org', role: role);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('the stat drugs bring what goes with them', () {
    late _PlacedDb db;

    Future<void> pumpTab(WidgetTester tester) async {
      db = _PlacedDb();
      // In place of setUp's: Get.put keeps an instance already registered.
      Get.replace<DatabaseService>(db);
      await signInAs(tester, 'doctor');
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MciEncounterOrdersDispositionTab(patient: testPatient, encounter: testEncounter),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    MedicationOrder medication(ClinicalAction a) => (a as MedicationActionOrder).toMedicationOrder();

    testWidgets('tranexamic acid within 3 hours: the gram now, and the gram over 8 hours',
        (tester) async {
      await pumpTab(tester);
      await tester.tap(find.text('TXA 1g IV (Tranexamic Acid)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('injury-within')));
      await tester.pumpAndSettle();

      final [loading, infusion] = db.placed.single;
      expect(medication(loading).schedule.kind, ScheduleKind.oneTime);
      expect(medication(loading).dose, '1');
      final eightHours = medication(infusion);
      expect(eightHours.schedule.kind, ScheduleKind.continuous);
      expect(eightHours.schedule.infusionRate, '12.5 mL/hr');
      expect(eightHours.course.kind, CourseKind.duration);
      expect(eightHours.course.durationHours, 8);
      expect(eightHours.status, MedicationOrderStatus.onHold,
          reason: 'held until the nurse starts it, as every new infusion is');
    });

    testWidgets('tranexamic acid more than 3 hours after injury is not given', (tester) async {
      await pumpTab(tester);
      await tester.tap(find.text('TXA 1g IV (Tranexamic Acid)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('injury-beyond')));
      await tester.pumpAndSettle();
      expect(db.placed, isEmpty);
    });

    testWidgets('tranexamic acid with the time of injury not known says so', (tester) async {
      await pumpTab(tester);
      await tester.tap(find.text('TXA 1g IV (Tranexamic Acid)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('injury-unknown')));
      await tester.pumpAndSettle();
      for (final order in db.placed.single) {
        expect(medication(order).instructions, contains('Time of injury not known'));
      }
    });

    testWidgets('tetanus toxoid, with immunoglobulin for a tetanus-prone wound', (tester) async {
      await pumpTab(tester);
      await tester.tap(find.text('Tetanus Toxoid 0.5ml IM'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stat-place-tig')));
      await tester.pumpAndSettle();
      final [toxoid, immunoglobulin] = db.placed.single;
      expect(medication(toxoid).medicationName, 'Tetanus toxoid');
      expect(medication(immunoglobulin).medicationName, 'Tetanus immunoglobulin (human)');
      expect(medication(immunoglobulin).dose, '250');
      expect(medication(immunoglobulin).unit, 'IU');
      expect(medication(immunoglobulin).route, 'IM');
    });
  });

  testWidgets('the ward is not offered stat orders it may not place', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    await signInAs(tester, 'nurse');

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MciEncounterOrdersDispositionTab(
              patient: testPatient,
              encounter: testEncounter,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stat MCI Order Presets (One-Tap)'), findsNothing);
  });

  testWidgets('MciEncounterOrdersDispositionTab renders Stat Presets and Rapid Disposition', (tester) async {
    await signInAs(tester, 'doctor');
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MciEncounterOrdersDispositionTab(
              patient: testPatient,
              encounter: testEncounter,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Stat MCI Presets
    expect(find.text('Stat MCI Order Presets (One-Tap)'), findsOneWidget);
    expect(find.text('TRANSFUSION & FLUIDS'), findsOneWidget);
    expect(find.text('TRAUMA MEDICATIONS'), findsOneWidget);
    expect(find.text('STAT TRAUMA DIAGNOSTICS'), findsOneWidget);

    // Verify Specific Med / Diagnostic Presets
    expect(find.text('MTP Protocol (1:1:1)'), findsOneWidget);
    expect(find.text('TXA 1g IV (Tranexamic Acid)'), findsOneWidget);
    expect(find.text('Cefazolin 2g IV (Open Trauma)'), findsOneWidget);
    expect(find.text('eFAST Ultrasound Scan'), findsOneWidget);

    // Verify Rapid Disposition Section and Buttons
    expect(find.text('Rapid Disposition & Casualty Routing'), findsOneWidget);
    expect(find.text('Operating Theater (OR)'), findsOneWidget);
    expect(find.text('Trauma Resus / ICU'), findsOneWidget);
    expect(find.text('Inpatient Ward'), findsOneWidget);
    expect(find.text('Minor Care / Discharge'), findsOneWidget);
    expect(find.text('Morgue / Deceased'), findsOneWidget);
  });

  testWidgets('MciEncounterResuscitationTab removes Merge / Identify button when patient is already identified or merged', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    // 1. Unidentified patient shows Merge / Identify
    final unidentifiedPatient = testPatient.copyWith(isUnidentified: true);
    patientCtrl.patientsById[testPatient.id] = unidentifiedPatient;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MciEncounterResuscitationTab(
              patient: unidentifiedPatient, // isUnidentified: true, isMerged: false
              encounter: testEncounter,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Merge / Identify'), findsOneWidget);

    // 2. Identified patient (isUnidentified: false) removes Merge / Identify
    final identifiedPatient = testPatient.copyWith(isUnidentified: false);
    patientCtrl.patientsById[testPatient.id] = identifiedPatient;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MciEncounterResuscitationTab(
              patient: identifiedPatient,
              encounter: testEncounter,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Merge / Identify'), findsNothing);

    // 3. Merged patient (isMerged: true) removes Merge / Identify
    final mergedPatient = testPatient.copyWith(
      isMerged: true,
      mergedIntoId: 'target-uuid',
      isUnidentified: false,
    );
    patientCtrl.patientsById[testPatient.id] = mergedPatient;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MciEncounterResuscitationTab(
              patient: mergedPatient,
              encounter: testEncounter,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Merge / Identify'), findsNothing);
  });
}
