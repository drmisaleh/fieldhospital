// A specimen has a number, given when it is drawn - or received, if the
// laboratory drew it - and afresh when it is redrawn; it is printed on the
// tube and the bench sheet; and a result is filed only for a specimen the
// laboratory has (20261221200008). The mock numbers and refuses as
// advance_lab_specimen and record_lab_results do.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_specimen_print.dart';

LabActionOrder order({String status = 'requested'}) => LabActionOrder(
      id: '',
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: DateTime(2026, 10, 8, 8),
      updatedAt: DateTime(2026, 10, 8, 8),
      status: status,
      tests: const ['K'],
    );

void main() {
  // The label fonts are read from the asset bundle.
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockDatabaseService db;
  setUp(() {
    Get.reset();
    db = MockDatabaseService();
  });
  tearDown(Get.reset);

  Future<LabActionOrder> current(String id) async =>
      (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == id);

  final number = RegExp(r'^L\d{6}-\d{4}$');

  test('a specimen is numbered when drawn, and afresh when redrawn', () async {
    final id = await db.addLabRequest(order());
    expect((await current(id)).accessionNumber, isNull);

    await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.collected);
    final first = (await current(id)).accessionNumber;
    expect(first, matches(number));

    await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.received);
    expect((await current(id)).accessionNumber, first, reason: 'the same tube');

    await db.rejectLabSpecimen(labRequestId: id, reason: 'hemolyzed');
    await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.collected);
    final redrawn = await current(id);
    expect(redrawn.accessionNumber, isNot(first));
    expect(redrawn.rejectionHistory.single['accessionNumber'], first);
  });

  test('one the laboratory drew itself is numbered when it arrives', () async {
    final id = await db.addLabRequest(order(status: 'collected'));
    await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.received);
    expect((await current(id)).accessionNumber, matches(number));
  });

  test('a result waits for a specimen the laboratory has', () async {
    final id = await db.addLabRequest(order());
    final o = await current(id);
    await expectLater(
      db.recordLabResults(order: o.copyWith(testResults: {'K': '4.1'}), results: const []),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('drawn or received'))),
    );
  });

  group('printed', () {
    final item = LabWorklist.build(
      requests: [order(status: 'collected').copyWith(id: 'o1', accessionNumber: 'L261008-0042')],
      patientNames: {'p1': 'Amina Yusuf'},
      now: DateTime(2026, 10, 8, 9),
    ).single;
    final patient = Patient(
      id: 'p1',
      name: 'Amina Yusuf',
      dateOfBirth: DateTime(1990, 5, 1),
      nationalId: '',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    test('the second identifier is the date of birth and sex, never the name alone', () {
      expect(labPatientIdentifier(patient), 'DOB 1 May 1990 · F');
      expect(labPatientIdentifier(null), isEmpty);
    });

    test('a tube and the bench sheet carry the record number the wristband does', () {
      expect(
        labPatientIdentifiers(patient.copyWith(mrn: '10000011')),
        'MRN 10000011 · DOB 1 May 1990 · F',
      );
      // Not yet on this device: no placeholder on the tube.
      expect(labPatientIdentifiers(patient), 'DOB 1 May 1990 · F');
      expect(labPatientIdentifiers(null), isEmpty);
    });

    test('a tube label and a bench sheet are documents, not a message about Ctrl+P', () async {
      final label = await labTubeLabelsPdf([item], patients: {'p1': patient});
      expect(String.fromCharCodes(label.take(4)), '%PDF');
      final sheet = await labBenchSheetPdf(
        [item],
        printedAt: DateTime(2026, 10, 8, 9),
        section: 'All benches',
        patients: {'p1': patient},
      );
      expect(String.fromCharCodes(sheet.take(4)), '%PDF');
    });
  });
}
