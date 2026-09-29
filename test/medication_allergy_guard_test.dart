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
  // Two hours ago, on the hour. A bound controller completes a course once it
  // has run out, so a fixed date here stopped these orders being active five
  // days after it; relative to now, the course is running whenever this runs.
  final now = DateTime.now();
  final t0 = DateTime(now.year, now.month, now.day, now.hour)
      .subtract(const Duration(hours: 2));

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

  setUp(() async {
    Get.reset();
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    // On the record in the database, which checks every order itself; the
    // controller, with no chart loaded, fetches the same rows.
    await db.addPatientAllergy(PatientAllergy(
      patientId: 'p1',
      allergenCode: 'penicillins',
      substance: '',
      reactions: const [AllergyReaction.anaphylaxis],
      criticality: AllergyCriticality.high,
      recordedAt: t0,
    ));
    await db.addPatientAllergy(PatientAllergy(patientId: 'p1', allergenCode: 'latex', substance: '', recordedAt: t0));
    ctrl = MedicationController(allergyProfile: () => null);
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
    expect(override.single.notes, contains('Penicillins (hardStop)'),
        reason: 'written once, by the database gate, not by the app');
  });

  test('a controller with no patient behind it checks nothing, and the database still does', () async {
    final bare = MedicationController();
    addTearDown(bare.onClose);
    expect(bare.allergyConflicts(amoxicillin()), isEmpty);
    await expectLater(
      bare.prescribeMedication(amoxicillin()),
      throwsA(isA<AllergyConflictException>().having((e) => e.fromServer, 'fromServer', isTrue)),
    );
  });

  test('a regimen change inherits what was accepted; a new allergy asks again', () async {
    ctrl.bindEncounter(patientId: 'p1', encounterId: 'e1');
    final id = await ctrl.prescribeMedication(
      amoxicillin(allergyOverrideReason: 'Tolerated on the last admission'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final original = ctrl.orders.firstWhere((o) => o.id == id);

    // Titrating asks nothing new.
    final v2 = await ctrl.modifyRegimen(
      originalOrderId: id,
      newOrder: original.copyWith(id: '', dose: '1000', version: 2, parentOrderId: id, clearAllergyOverride: true),
      effectiveDate: t0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final trail = await db.getMedicationOrderActionsStream(v2).first;
    expect(trail.where((a) => a.actionType == MedicationOrderActionType.allergyOverride), isEmpty);

    // An allergy recorded since the order was written is asked about.
    await db.addPatientAllergy(PatientAllergy(
      patientId: 'p1',
      allergenCode: 'amoxicillin',
      substance: '',
      reactions: const [AllergyReaction.rash],
      recordedAt: t0,
    ));
    final latest = ctrl.orders.firstWhere((o) => o.id == v2);
    await expectLater(
      ctrl.modifyRegimen(
        originalOrderId: v2,
        newOrder: latest.copyWith(id: '', dose: '500', version: 3, parentOrderId: v2, clearAllergyOverride: true),
        effectiveDate: t0,
      ),
      throwsA(isA<AllergyConflictException>()),
    );
    expect(ctrl.orders.firstWhere((o) => o.id == v2).status, MedicationOrderStatus.active,
        reason: 'a refused change leaves the running order alone');
  });

  test('giving the dose asks again; what the prescriber accepted needs only a confirmation', () async {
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

    await expectLater(
      give(),
      throwsA(isA<AllergyConflictException>()
          .having((e) => e.prescriberReason, 'prescriber reason', 'Tolerated on the last admission')),
    );

    // The nurse confirms; the prescriber's reason goes on the MAR with it.
    final marId = await give(overrideAllergy: true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final mar = ctrl.administrations.firstWhere((m) => m.id == marId);
    expect(mar.notes, contains('ALLERGY ACKNOWLEDGED'));
    expect(mar.notes, contains('Tolerated on the last admission'));
    final trail = await db.getMedicationOrderActionsStream(id).first;
    expect(
      trail.where((a) => a.actionType == MedicationOrderActionType.allergyOverride),
      hasLength(2),
      reason: 'one for the prescriber, one for the nurse',
    );
  });
}
