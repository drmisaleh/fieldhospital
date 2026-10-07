import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/prescription_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// The prescribing form checks the drug against the allergy record of the
/// patient it was opened for, and that patient is found by id: a dialog
/// sits above the workspace with no PatientScope over it, and "whichever
/// chart is focused" is another patient whenever the form was reached from
/// a search result or a notification.
void main() {
  const amoxicillin = DrugProduct(
    id: 'dp_amx',
    genericName: 'Amoxicillin',
    form: DrugForm.capsule,
    strength: '500 mg',
    doseUnit: 'mg',
    routes: ['PO'],
    dispensingUnit: 'capsule',
  );

  Patient patient(String id, {String? allergies}) {
    final now = DateTime(2026, 9, 24);
    return Patient(
      id: id,
      name: 'Patient $id',
      dateOfBirth: DateTime(1990),
      nationalId: 'NID-$id',
      gender: Gender.female,
      phoneNumbers: const [],
      allergies: allergies,
      createdAt: now,
      updatedAt: now,
    );
  }

  late PatientSessionRegistry registry;
  late MockDatabaseService db;

  /// Penicillin anaphylaxis on [patientId]'s record, where the chart's
  /// session will find it.
  Future<void> penicillinAllergy(WidgetTester tester, String patientId) => tester.runAsync(
        () => db.addPatientAllergy(PatientAllergy(
          patientId: patientId,
          allergenCode: 'penicillins',
          substance: '',
          reactions: const [AllergyReaction.anaphylaxis],
          criticality: AllergyCriticality.high,
          recordedAt: DateTime(2026, 9, 24),
        )),
      );

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
    registry = Get.put(PatientSessionRegistry());
  });

  /// How often, chosen: a prescription has no frequency until one is.
  Future<void> chooseFrequency(WidgetTester tester, [String label = 'Once a day']) async {
    final field = find.byKey(const Key('rx-frequency'));
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<List<MedicationOrder>> pumpForm(WidgetTester tester, {required String patientId}) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final submitted = <MedicationOrder>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrescriptionFormDialog(
            patientId: patientId,
            encounterId: 'e-$patientId',
            planId: 'plan1',
            drugProducts: const [amoxicillin],
            onSubmit: submitted.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rx-name')), 'amox');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('drug-option-dp_amx')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rx-days')), '7');
    await tester.pumpAndSettle();
    await chooseFrequency(tester);
    return submitted;
  }

  testWidgets('a drug on the allergy record is not prescribed without a reason', (tester) async {
    PatientScope.sessionFor('pB').selectedPatient.value = patient('pB');
    await penicillinAllergy(tester, 'pB');
    final submitted = await pumpForm(tester, patientId: 'pB');
    expect(find.byKey(const Key('prescribe-allergy-banner')), findsOneWidget,
        reason: 'the prescriber is told as the drug is picked');

    await tester.tap(find.byKey(const Key('save-prescription')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('allergy-override-dialog')), findsOneWidget);
    expect(find.textContaining('Anaphylaxis is documented'), findsOneWidget);

    await tester.tap(find.byKey(const Key('allergy-override-cancel')));
    await tester.pumpAndSettle();
    expect(submitted, isEmpty, reason: 'cancelling the override prescribes nothing');

    // A typed reason lets it through and travels with the order.
    await tester.tap(find.byKey(const Key('save-prescription')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('allergy-override-confirm')));
    await tester.pumpAndSettle();
    expect(submitted, isEmpty, reason: 'an empty reason is not a reason');
    await tester.enterText(find.byKey(const Key('allergy-override-reason')), 'ok');
    await tester.tap(find.byKey(const Key('allergy-override-confirm')));
    await tester.pumpAndSettle();
    expect(submitted, isEmpty, reason: 'a hard stop needs a reason that says something');
    await tester.enterText(find.byKey(const Key('allergy-override-reason')), 'Tolerated on the last admission');
    await tester.tap(find.byKey(const Key('allergy-override-confirm')));
    await tester.pumpAndSettle();
    expect(submitted.single.allergyOverrideReason, 'Tolerated on the last admission');
    expect(submitted.single.toMap()['allergyOverrideReason'], 'Tolerated on the last admission',
        reason: 'the reason travels on the order row, where the database gate reads it');
  });

  testWidgets('the record checked is the patient the form is for, not the focused chart', (tester) async {
    // Patient A has the allergy and is the focused chart; the form is for B.
    PatientScope.sessionFor('pA').selectedPatient.value = patient('pA');
    await penicillinAllergy(tester, 'pA');
    PatientScope.sessionFor('pB').selectedPatient.value = patient('pB');
    registry.focus('pA');

    final submitted = await pumpForm(tester, patientId: 'pB');
    await tester.tap(find.byKey(const Key('save-prescription')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('allergy-override-dialog')), findsNothing);
    expect(submitted, hasLength(1));
  });
}
