// The inpatient portal's ward station: each bed tile names the visit's
// primary diagnosis in full - never a surgery's note, an OPD clinic or
// "Under Evaluation" - and the tiles grow with what they hold. A RenderFlex
// overflow is reported to the test as an exception.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/models/ward_board.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/inpatient_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/ward_handover_print.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

const _longDx = 'Open fracture of the left tibia and fibula with a contaminated wound, '
    'awaiting second-look debridement';

DiagnosisModel _dx(String id, String encounterId, String name,
        {bool primary = false, DateTime? at, String patientId = 'p1'}) =>
    DiagnosisModel(
      id: id,
      patientId: patientId,
      encounterId: encounterId,
      scope: DiagnosisScope.encounter,
      diagnosisName: name,
      stage: DiagnosisStage.working,
      status: DiagnosisClinicalStatus.active,
      isPrimary: primary,
      diagnosedById: 'u1',
      diagnosedByName: 'Dr Omar',
      createdAt: at ?? DateTime(2026, 10, 8),
      updatedAt: at ?? DateTime(2026, 10, 8),
    );

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  test('the primary diagnosis in force, else the newest in force', () {
    final older = _dx('a', 'e1', 'Cellulitis', primary: true, at: DateTime(2026, 10, 1));
    final newer = _dx('b', 'e1', 'Sepsis', at: DateTime(2026, 10, 5));
    final resolved = DiagnosisModel(
      id: 'c',
      patientId: 'p1',
      encounterId: 'e1',
      scope: DiagnosisScope.encounter,
      diagnosisName: 'Resolved',
      stage: DiagnosisStage.working,
      status: DiagnosisClinicalStatus.resolved,
      isPrimary: true,
      diagnosedById: 'u1',
      diagnosedByName: 'Dr Omar',
      createdAt: DateTime(2026, 10, 7),
      updatedAt: DateTime(2026, 10, 7),
    );
    expect(WardBoard.primaryDiagnosis([older, newer, resolved])?.diagnosisName, 'Cellulitis');
    expect(WardBoard.primaryDiagnosis([newer, resolved])?.diagnosisName, 'Sepsis');
    expect(WardBoard.primaryDiagnosis([resolved]), isNull);
  });

  late String admissionId;

  Future<void> pumpWard(
    WidgetTester tester, {
    double scale = 1.0,
    Size size = const Size(1200, 2400),
    String as = 'admin@icrc-hospital.org',
    bool onShift = false,
    bool census = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final auth = MockAuthService();
    Get.put<AuthService>(auth);
    final authController = Get.put<AuthController>(AuthController(AuthRepository(auth)));
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);

    late String wardId;
    await tester.runAsync(() async {
      await auth.login(as, 'pw');
      await authController.loadRolesCache();
      final ward = (await db.getWardsStream().first).firstWhere((w) => w.isActive);
      wardId = ward.id;
      // The roster has the user on this ward's shift now.
      if (onShift) db.myCurrentWardIds = [ward.id];
      final patients = await db.getPatientsOnce();
      final id = await db.addEncounter(ClinicalService(
        id: '',
        patientId: patients.last.id,
        type: ServiceType.admission,
        timestamp: DateTime.now().subtract(const Duration(days: 2)),
        wardId: ward.id,
        bedNumber: '${ward.capacity}',
      ));
      admissionId = id;
      // An hourly drug started three hours ago, never given: doses owed.
      final start = DateTime.now().subtract(const Duration(hours: 3));
      await db.createMedicationOrder(MedicationOrder(
        id: 'q1h',
        patientId: patients.last.id,
        encounterId: id,
        planId: '',
        medicationId: 'ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '1',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 1),
        course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
        startAt: start,
        createdAt: start,
        updatedAt: start,
        status: MedicationOrderStatus.active,
      ));
      await db.addDiagnosis(_dx('d1', id, _longDx, primary: true, patientId: patients.last.id));
      await db.addVitalEntry(VitalEntry(
        id: '',
        patientId: patients.last.id,
        encounterId: id,
        timestamp: DateTime.now().subtract(const Duration(hours: 1)),
        spo2: 82,
        respiratoryRate: 30,
      ));
    });

    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());

    final router = GoRouter(
        initialLocation: census ? '${Routes.INPATIENT_PORTAL}?view=all' : '${Routes.INPATIENT_PORTAL}?wardId=$wardId',
        routes: [
      GoRoute(path: Routes.INPATIENT_PORTAL, builder: (_, _) => const Scaffold(body: InpatientPortalTab())),
    ]);
    await tester.pumpWidget(MaterialApp.router(
      theme: AppTheme.lightTheme,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('a nurse off shift, with no ward on their profile, sees no ward', (tester) async {
    await pumpWard(tester, as: 'nurse@icrc-hospital.org');
    expect(tester.takeException(), isNull);
    expect(find.text('No Ward Assigned'), findsOneWidget);
    expect(find.text('Dx: $_longDx'), findsNothing);
  });

  testWidgets("a nurse on a ward's shift now sees that ward", (tester) async {
    await pumpWard(tester, as: 'nurse@icrc-hospital.org', onShift: true);
    expect(tester.takeException(), isNull);
    expect(find.text('No Ward Assigned'), findsNothing);
    expect(find.text('Dx: $_longDx'), findsOneWidget);
  });

  testWidgets('a bed names its primary diagnosis in full', (tester) async {
    await pumpWard(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Dx: $_longDx'), findsOneWidget);
    expect(find.textContaining('Under Evaluation'), findsNothing);
  });

  testWidgets('the patient list names the attending and shows the latest vitals, critical in red', (tester) async {
    await pumpWard(tester);
    await tester.tap(find.text('Patient List'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.byKey(Key('ward-attending-$admissionId')), findsOneWidget);
    expect(find.textContaining('Created By'), findsNothing);
    expect(find.textContaining('SpO2 82%'), findsWidgets);
    expect(find.text('CRITICAL VITALS'), findsNothing, reason: 'the list card, not the tile');
  });

  testWidgets('each ward action is offered to whoever may take it', (tester) async {
    await pumpWard(tester);
    await tester.tap(find.text('Patient List'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(Key('ward-action-vitals-$admissionId')), findsOneWidget);
    expect(find.byKey(Key('ward-action-move-$admissionId')), findsOneWidget);
    expect(find.byKey(Key('ward-action-discharge-$admissionId')), findsOneWidget);
  });

  testWidgets("the tasks tab lists the ward's doses owed, each given from its chart", (tester) async {
    await pumpWard(tester);
    await tester.tap(find.textContaining('Nursing Tasks'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('ward-doses-due')), findsOneWidget);
    expect(find.textContaining('Ceftriaxone 1'), findsWidgets);
    expect(find.text('Give'), findsWidgets);
  });

  test("a patient's handover is built from the chart, nothing invented", () {
    final now = DateTime(2026, 10, 8, 12);
    final adm = ClinicalService(
      id: 'a',
      patientId: 'p1',
      type: ServiceType.admission,
      timestamp: now.subtract(const Duration(days: 3)),
      admissionDateTime: now.subtract(const Duration(days: 3)),
      bedNumber: '7',
    );
    final sbar = WardBoard.sbar(
      admission: adm,
      diagnosis: 'Sepsis, source unclear',
      attending: 'Dr Omar',
      latest: VitalEntry(id: 'v', patientId: 'p1', encounterId: 'a', timestamp: now.subtract(const Duration(hours: 1)), spo2: 82),
      dosesDue: 2,
      now: now,
      time: (t) => '${t.hour.toString().padLeft(2, '0')}:00',
    );
    expect(sbar.situation, startsWith('Bed 7 · Unknown patient.'));
    expect(sbar.background, contains('Sepsis, source unclear'));
    expect(sbar.background, contains('3 days'));
    expect(sbar.background, contains('Attending: Dr Omar'));
    expect(sbar.assessment, contains('Vitals at 11:00'));
    expect(sbar.assessment, contains('Critical'));
    expect(sbar.recommendation, contains('No obs ordered'));
    expect(sbar.recommendation, contains('2 doses due'));
    expect('${sbar.situation}${sbar.recommendation}', isNot(contains('Monitoring plan active')));
  });

  test('a handover note is kept with who wrote it, and an empty one is refused', () async {
    final db = MockDatabaseService();
    final ward = (await db.getWardsStream().first).firstWhere((w) => w.isActive);
    await db.addWardHandover(wardId: ward.id, note: '  Bed 4 febrile overnight  ');
    await expectLater(db.addWardHandover(wardId: ward.id, note: '   '), throwsStateError);
    final notes = await db.getWardHandoversStream(ward.id).first;
    expect(notes.single.note, 'Bed 4 febrile overnight');
  });

  test('the handover sheet is a document, not a message about printing', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = await wardHandoverPdf(
      ward: 'Medical Ward',
      entries: [
        (
          patient: 'Amina Yusuf',
          sbar: const WardSbar(situation: 'S', background: 'B', assessment: 'A', recommendation: 'R'),
        ),
      ],
      printedAt: DateTime(2026, 10, 8, 7),
    );
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  testWidgets('the handover tab keeps a note and shows each patient by SBAR', (tester) async {
    await pumpWard(tester);
    await tester.tap(find.textContaining('Shift Handover'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.byKey(Key('ward-sbar-$admissionId')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ward-handover-note')), 'Quiet night; bed 30 needs cultures.');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('ward-handover-save')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Quiet night; bed 30 needs cultures.'), findsOneWidget);
  });

  // Every tab of the ward station, and the census, at twice the text size on
  // a phone and on a tablet: nothing overflows. A RenderFlex overflow is an
  // exception the test sees.
  for (final (name, size) in [('phone', Size(390, 2400)), ('tablet', Size(820, 2400))]) {
    testWidgets('the ward station holds at 200% text on a $name', (tester) async {
      await pumpWard(tester, scale: 2.0, size: size);
      expect(tester.takeException(), isNull, reason: 'bed grid');

      await tester.tap(find.textContaining('Patient List'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'patient list');

      for (final tab in ['Nursing Tasks', 'Ward Stock', 'Shift Handover']) {
        await tester.tap(find.textContaining(tab).first);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: tab);
      }
    });

    testWidgets('the hospital census holds at 200% text on a $name', (tester) async {
      await pumpWard(tester, scale: 2.0, size: size, census: true);
      expect(tester.takeException(), isNull);
      expect(find.text('Ward Capacity & Occupancy Matrix'), findsOneWidget);
    });
  }
}
