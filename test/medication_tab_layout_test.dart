import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_medications_tab.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// The ward's Medication tab: one header row (the view, Add, Change), three
/// views where there were four tabs with six more inside one, and the
/// prescriptions folded to a line under the chart. It has to fit a phone and
/// 200% text without overflowing, and draw from the theme in the dark.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  final now = DateTime.now();
  MedicationOrder order(
    String id, {
    MedicationOrderKind kind = MedicationOrderKind.administered,
    String route = 'IV',
    MedicationSchedule schedule = const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
  }) =>
      MedicationOrder(
        id: id,
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: id,
        medicationName: id,
        dose: '1',
        unit: 'g',
        route: route,
        schedule: schedule,
        course: const MedicationCourse(kind: CourseKind.duration, durationDays: 7),
        startAt: now.subtract(const Duration(hours: 1)),
        createdAt: now,
        updatedAt: now,
        orderKind: kind,
        supplySource: kind == MedicationOrderKind.prescription ? PrescriptionSupply.pharmacy : null,
      );

  final patient = Patient(
    id: 'p1',
    name: 'Amina',
    dateOfBirth: DateTime(1990),
    nationalId: 'N1',
    gender: Gender.female,
    phoneNumbers: const [],
    createdAt: now,
    updatedAt: now,
  );
  final admission = ClinicalService(id: 'e1', patientId: 'p1', type: ServiceType.admission, timestamp: now);

  Future<void> pumpTab(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double textScale = 1,
    ThemeData? theme,
  }) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: PatientScope(
            patientId: 'p1',
            child: EncounterMedicationsTab(patient: patient, encounter: admission, canEdit: true),
          ),
        ),
      ),
    ));
    // After the chart has bound the encounter, which starts it empty.
    await tester.pump(const Duration(milliseconds: 100));
    PatientScope.medicationsFor('p1').orders.assignAll([
      order('Ceftriaxone'),
      order('Metronidazole'),
      order('Morphine', schedule: const MedicationSchedule(kind: ScheduleKind.prn, minIntervalMinutes: 240)),
      order('Adrenaline', schedule: const MedicationSchedule(kind: ScheduleKind.oneTime)),
      order('Amoxicillin', kind: MedicationOrderKind.prescription, route: 'PO'),
    ]);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('one header row: three views, Add and Change, no wall of buttons', (tester) async {
    await pumpTab(tester);
    expect(find.text('Chart'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.byKey(const Key('mar-add')), findsOneWidget);
    expect(find.byKey(const Key('mar-change')), findsOneWidget);
    for (final gone in ['ADJUST', 'HOLD', 'RESUME', 'STOP', '24-Hour eMAR Matrix Board', 'Action-Oriented View']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }

    await tester.tap(find.byKey(const Key('mar-change')));
    await tester.pumpAndSettle();
    for (final action in ['Adjust', 'Hold', 'Resume', 'Stop']) {
      expect(find.widgetWithText(PopupMenuItem<String>, action), findsOneWidget, reason: action);
    }
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await unmount(tester);
  });

  testWidgets('Due and History are single lists, not more tabs', (tester) async {
    await pumpTab(tester);
    await tester.tap(find.textContaining('Due'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mar-due')), findsOneWidget);
    expect(find.textContaining('Due now'), findsOneWidget);
    expect(find.textContaining('Next 6 hours'), findsOneWidget);
    // The view switch is the one tab bar: Due has no tabs of its own.
    expect(find.byType(TabBar), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mar-history')), findsOneWidget);
    expect(find.textContaining('Doses charted'), findsOneWidget);
    expect(find.text('Stopped and completed orders'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('prescriptions fold to one line under the chart until opened', (tester) async {
    await pumpTab(tester);
    expect(find.textContaining('1 current'), findsOneWidget);
    expect(find.byKey(const ValueKey('prescription-Amoxicillin')), findsNothing);

    await tester.tap(find.byKey(const Key('prescriptions-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('prescription-Amoxicillin')), findsOneWidget);
    await unmount(tester);
  });

  for (final (label, size, scale) in [
    ('a phone', const Size(360, 740), 1.0),
    ('a phone at 200% text', const Size(360, 740), 2.0),
    ('a laptop at 200% text', const Size(1280, 800), 2.0),
  ]) {
    testWidgets('fits $label without overflowing', (tester) async {
      final old = FlutterError.onError;
      final errors = <FlutterErrorDetails>[];
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = old);
      await pumpTab(tester, size: size, textScale: scale);
      for (final view in ['Due', 'History', 'Chart']) {
        await tester.tap(find.textContaining(view).first);
        await tester.pumpAndSettle();
      }
      FlutterError.onError = old;
      for (final d in errors) {
        debugPrint(d.toString());
      }
      expect(errors, isEmpty);
      await unmount(tester);
    });
  }

  testWidgets('draws its surfaces from the theme in the dark', (tester) async {
    await pumpTab(tester, theme: AppTheme.darkTheme);
    final panel = tester.widget<Container>(find.byKey(const Key('prescriptions-panel')));
    final decoration = panel.decoration! as BoxDecoration;
    expect(decoration.color, AppColors.dark.card);
    expect(decoration.color, isNot(Colors.white));
    await unmount(tester);
  });
}
