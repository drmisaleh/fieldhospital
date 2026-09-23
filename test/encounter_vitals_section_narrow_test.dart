import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_vitals_section.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// The section used to hold three metric tiles across and a hand-set 215px
/// body at every width, which overflowed on the right as soon as it was given
/// less than about 420px - a chart open on a phone, and soon a card a clinician
/// has deliberately dragged down to half the screen. The tab labels and the
/// grid heading now give way, and the grid reflows to two columns and then one.
void main() {
  late PatientController patientCtrl;

  final patient = Patient(
    id: 'pt-vitals-1',
    name: 'Narrow Width Patient',
    nationalId: '',
    gender: Gender.female,
    dateOfBirth: DateTime(1990, 5, 2),
    phoneNumbers: const [],
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  final encounter = ClinicalService(
    id: 'enc-vitals-1',
    patientId: 'pt-vitals-1',
    type: ServiceType.opd,
    timestamp: DateTime(2026, 1, 1),
  );

  setUp(() {
    Get.reset();
    final db = MockDatabaseService();
    Get.put<AuthService>(MockAuthService());
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
    Get.put<PatientSessionRegistry>(PatientSessionRegistry());
    Get.put<DashboardController>(DashboardController());
    patientCtrl = Get.put<PatientController>(
      PatientController(Get.find<PatientRepository>()),
    );
    patientCtrl.patients.assignAll([patient]);
  });

  tearDown(Get.reset);

  Future<void> pumpAt(WidgetTester tester, double width) async {
    await tester.binding.setSurfaceSize(Size(width, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: PatientScope(
              patientId: patient.id,
              child: EncounterVitalsAnthropometricsSection(
                patient: patient,
                encounter: encounter,
                canEdit: true,
                patientCtrl: patientCtrl,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// How many rows the six vitals tiles ended up on.
  int tileRows(WidgetTester tester) {
    const labels = [
      'Blood Pressure',
      'Heart Rate',
      'Temperature',
      'SpO2 Saturation',
      'Resp. Rate',
      // The sixth tile varies with what was recorded; nothing was, so it is
      // the pain level.
      'Pain Level',
    ];
    return labels
        .map((l) => tester.getTopLeft(find.text(l)).dy.round())
        .toSet()
        .length;
  }

  group('renders without overflowing', () {
    for (final width in const [
      300.0,
      340.0,
      388.0,
      420.0,
      600.0,
      900.0,
      1300.0,
    ]) {
      testWidgets('at ${width.toInt()}px wide', (tester) async {
        await pumpAt(tester, width);
        expect(tester.takeException(), isNull);

        // The other tab holds its own grid and heading, and is only laid out
        // once it is shown.
        await tester.tap(find.text('Growth & Body'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('a wide card is the layout it always was', (tester) async {
    await pumpAt(tester, 1300);

    expect(
      tileRows(tester),
      2,
      reason: 'six tiles, three across, is the full-width design',
    );
    expect(
      tester.getSize(find.byType(TabBarView)).height,
      215,
      reason: 'the body height the section was hand-set to',
    );
  });

  testWidgets('a narrow card reflows instead of squeezing', (tester) async {
    await pumpAt(tester, 388);
    expect(tileRows(tester), 3, reason: 'two columns at phone width');

    await pumpAt(tester, 300);
    expect(tileRows(tester), 6, reason: 'one column at a third of a screen');
  });
}
