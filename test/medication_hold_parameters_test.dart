// "Hold if systolic BP < 90": an order's hold parameters are read against
// the latest vitals when the dose is due, and a dose given although one is
// met needs a reason (record_medication_administration, 20261219200003).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/administer_medication_dialog.dart';

void main() {
  setUp(Get.reset);

  final now = DateTime.now();
  final bisoprolol = MedicationOrder(
    id: 'o1',
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: 'Bisoprolol',
    medicationName: 'Bisoprolol',
    dose: '5',
    unit: 'mg',
    route: 'PO',
    schedule: const MedicationSchedule(
      kind: ScheduleKind.fixedInterval,
      intervalHours: 24,
      holdParameters: [
        HoldParameter(vital: 'sbp', op: '<', value: 90),
        HoldParameter(vital: 'hr', op: '<', value: 55),
      ],
    ),
    startAt: now.subtract(const Duration(hours: 1)),
    createdAt: now,
    updatedAt: now,
  );

  // The vitals form records glucose in mg/dL and the two are compared
  // number to number: a hold labelled mmol/L ("< 4") never fired against a
  // reading of 54 (20261225100001).
  group('a blood glucose hold', () {
    test('is in mg/dL, the unit the reading is in', () {
      expect(const HoldParameter(vital: 'glucose', op: '<', value: 72).label, 'Hold if Blood glucose < 72 mg/dL');
      expect(const HoldParameter(vital: 'glucose', op: '<', value: 72).isMetBy(54), isTrue);
    });

    test('in mmol/L is refused, with what it is in mg/dL', () {
      expect(HoldParameter.problemWith('glucose', 4), 'Blood glucose is in mg/dL: 4 mmol/L is 72 mg/dL.');
      expect(HoldParameter.problemWith('glucose', 700), isNotNull);
      expect(HoldParameter.problemWith('glucose', 70), isNull);
      expect(HoldParameter.problemWith('sbp', 4), isNull, reason: 'only glucose has two units');
    });
  });

  test('they travel with the schedule', () {
    final back = MedicationSchedule.fromMap(bisoprolol.schedule.toMap());
    expect(back.holdParameters.map((h) => h.label),
        ['Hold if Systolic BP < 90 mmHg', 'Hold if Heart rate < 55 /min']);
  });

  testWidgets('a parameter met asks why the dose is given', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    await tester.runAsync(() => db.addVitalEntry(VitalEntry(
          id: '',
          patientId: 'p1',
          encounterId: 'e1',
          timestamp: now.subtract(const Duration(minutes: 20)),
          bloodPressure: '84/50',
          heartRate: 72,
        )));
    final patients = Get.put(PatientController(PatientRepository(db)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    expect(patients.allVitals.any((v) => v.patientId == 'p1'), isTrue);
    final reasons = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdministerMedicationDialog(
          order: bisoprolol,
          onDocumented: ({
            required AdministrationStatus status,
            required String doseGiven,
            required String routeUsed,
            String? administeredBy,
            String? administeredById,
            String? witnessId,
            String? witnessAttestationId,
            String? injectionSite,
            String? prnReason,
            String? preDoseAssessment,
            String? holdParameterReason,
            String? earlyReason,
            DateTime? actualTime,
            String? reasonNotGiven,
            String? notes,
            bool overrideHold = false,
            String? overrideReason,
          }) async {
            reasons.add(holdParameterReason);
            return true;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('latest 84 mmHg'), findsOneWidget);
    expect(find.textContaining('- MET'), findsOneWidget, reason: 'the heart rate is not met');

    final finalize = find.text('Finalize Administration');
    await tester.ensureVisible(finalize);
    await tester.tap(finalize);
    await tester.pumpAndSettle();
    expect(reasons, isEmpty);
    expect(find.text('Hold the dose, or say why it is given'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('administer-hold-param-reason')), 'Cardiology asked to give');
    await tester.ensureVisible(finalize);
    await tester.tap(finalize);
    await tester.pumpAndSettle();
    expect(reasons.single, 'Cardiology asked to give');
  });
}
