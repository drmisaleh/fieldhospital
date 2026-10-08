// A laboratory order's specimen, result, call-back and check are written by
// the functions that record them. A save straight from the app - the lab
// form's draft, from a copy loaded before any of them changed - keeps them
// as they are, and cannot complete the order (guard_lab_order,
// 20261221200002). The mock keeps them as the database does.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

void main() {
  late MockDatabaseService db;

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
  });
  tearDown(Get.reset);

  Future<LabActionOrder> current() async =>
      (await db.getLabRequestsForPatientStream('p9').first).single;

  Future<LabActionOrder> place(String status) async {
    await db.addLabRequest(LabActionOrder(
      id: '',
      patientId: 'p9',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      status: status,
      tests: const ['K'],
    ));
    return current();
  }

  test('a draft saved from an old copy keeps the result and the call-back', () async {
    final loaded = await place('received');
    await db.recordLabResults(
      order: loaded.copyWith(testResults: {'K': '6.9'}),
      results: [
        LabResult(
          id: '',
          actionId: loaded.id,
          patientId: 'p9',
          encounterId: 'e1',
          componentId: 'cmp_k',
          componentCode: 'k',
          componentName: 'Potassium',
          numericValue: 6.9,
          textValue: '6.9',
          flag: LabResultFlag.criticalHigh,
          reportedAt: DateTime.now(),
          createdAt: DateTime.now(),
        ),
      ],
    );
    await db.recordLabCriticalCallback(
      labRequestId: loaded.id,
      recipientName: 'Dr Haddad',
      readBackConfirmed: true,
    );

    // The form opened before any of that, and saves a draft from its copy.
    await db.updateLabRequest(loaded.copyWith(
      draft: LabResultDraft(values: const {'K': '7.0'}, savedAt: DateTime.now()),
    ));

    final kept = await current();
    expect(kept.isCompleted, isTrue, reason: 'the old copy said received');
    expect(kept.testResults, {'K': '6.9'});
    expect(kept.criticalCallbackTo, 'Dr Haddad');
    expect(kept.secondCheckDue, isTrue);
    expect(kept.draft?.values, {'K': '7.0'}, reason: 'the draft itself is the app\'s to save');
  });

  test('an order is not completed by a save from the app', () async {
    final open = await place('received');
    await expectLater(
      db.updateLabRequest(open.copyWith(status: 'completed', completedAt: DateTime.now())),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('completed by its results'))),
    );
    expect((await current()).isCompleted, isFalse);
  });

  test('a stale status is not written back', () async {
    final loaded = await place('collected');
    await db.advanceLabSpecimen(labRequestId: loaded.id, to: LabSpecimenStage.received);
    await db.updateLabRequest(loaded.copyWith(clinicalNotes: 'Fasting'));
    final kept = await current();
    expect(kept.status, 'received');
    expect(kept.clinicalNotes, 'Fasting');
  });
}
