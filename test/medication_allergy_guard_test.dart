import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';

/// The controller is the backstop behind the form: an order that matches
/// the allergy record is refused unless it carries a reason, the reason is
/// written to the order's trail, and the nurse is told again at the bedside.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final t0 = DateTime(2026, 9, 24, 8);

  MedicationOrder amoxicillin({String? allergyOverrideReason}) => MedicationOrder(
    id: '',
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: 'Amoxicillin',
    medicationName: 'Amoxicillin',
    dose: '500',
    unit: 'mg',
    route: 'PO',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
    course: const MedicationCourse(kind: CourseKind.duration, durationDays: 5),
    startAt: t0,
    createdAt: t0,
    updatedAt: t0,
    allergyOverrideReason: allergyOverrideReason,
  );

  late MockDatabaseService db;
  late MedicationController ctrl;

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    ctrl = MedicationController(
      allergyProfile: () => PatientAllergyProfile(entries: [
        PatientAllergy(
          id: 'pa1',
          patientId: 'p1',
          allergenCode: 'penicillins',
          substance: 'Penicillins',
          reactions: const [AllergyReaction.anaphylaxis],
          criticality: AllergyCriticality.high,
          recordedAt: t0,
        ),
        PatientAllergy(id: 'pa2', patientId: 'p1', allergenCode: 'latex', substance: 'Latex', recordedAt: t0),
      ]),
    );
  });

  tearDown(() => ctrl.onClose());

  test('prescribing against the record is refused without a reason', () async {
    await expectLater(
      ctrl.prescribeMedication(amoxicillin()),
      throwsA(isA<AllergyConflictException>().having((e) => e.documentedAnaphylaxis, 'anaphylaxis', isTrue)),
    );
    expect(await db.getMedicationOrdersForEncounterOnce('e1'), isEmpty);
  });

  test('a reason lets it through and lands on the order trail', () async {
    final id = await ctrl.prescribeMedication(
      amoxicillin(allergyOverrideReason: 'Tolerated on the last admission'),
    );
    final trail = await db.getMedicationOrderActionsStream(id).first;
    final override = trail.where((a) => a.actionType == MedicationOrderActionType.allergyOverride);
    expect(override, hasLength(1));
    expect(override.single.reason, 'Tolerated on the last admission');
    expect(override.single.notes, contains('Penicillins (stop)'));
  });

  test('a controller with no patient behind it checks nothing', () async {
    final bare = MedicationController();
    addTearDown(bare.onClose);
    expect(bare.allergyConflicts(amoxicillin()), isEmpty);
    await bare.prescribeMedication(amoxicillin());
  });

  test('giving the dose asks again, and records the second reason on the MAR', () async {
    // Bound first: the mock's streams report changes, not a starting state.
    ctrl.bindEncounter(patientId: 'p1', encounterId: 'e1');
    final id = await ctrl.prescribeMedication(
      amoxicillin(allergyOverrideReason: 'Tolerated on the last admission'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(ctrl.orders.map((o) => o.id), contains(id));

    Future<String> give({bool overrideAllergy = false, String? reason}) => ctrl.recordAdministration(
      medicationOrderId: id,
      patientId: 'p1',
      encounterId: 'e1',
      doseGiven: '500',
      administeredDoseUnit: 'mg',
      routeUsed: 'PO',
      status: AdministrationStatus.given,
      overrideAllergy: overrideAllergy,
      overrideAllergyReason: reason,
    );

    await expectLater(give(), throwsA(isA<AllergyConflictException>()));
    await expectLater(give(overrideAllergy: true), throwsA(isA<ArgumentError>()));

    final marId = await give(overrideAllergy: true, reason: 'Doctor confirmed at the bedside');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final mar = ctrl.administrations.firstWhere((m) => m.id == marId);
    expect(mar.notes, contains('ALLERGY OVERRIDDEN'));
    expect(mar.notes, contains('Doctor confirmed at the bedside'));
    final trail = await db.getMedicationOrderActionsStream(id).first;
    expect(
      trail.where((a) => a.actionType == MedicationOrderActionType.allergyOverride),
      hasLength(2),
      reason: 'one for the prescriber, one for the nurse',
    );
  });
}
