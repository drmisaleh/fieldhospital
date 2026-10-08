// A released laboratory result is kept as released: a correction is a new
// result beside it, with a reason, and a critical value or a correction is
// confirmed by a second person in the laboratory (20261221200001). The mock
// refuses what record_lab_results and check_lab_results refuse.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// Whoever the test says is signed in.
class _SignedIn extends MockAuthService {
  UserProfile? who;

  @override
  UserProfile? get currentUser => who;
}

final admin = UserProfile(uid: 'admin1', name: 'Admin', email: 'a@x.org', role: 'admin');
final bench = UserProfile(uid: 'tech9', name: 'Bench', email: 'b@x.org', role: 'labTech');

LabResult potassium(String value, {LabResultFlag flag = LabResultFlag.normal}) => LabResult(
      id: '',
      actionId: '',
      patientId: '',
      encounterId: '',
      // The catalog's potassium judges it (critical at 6.2 and over); the
      // flag the screen sends is not taken.
      componentId: 'cmp_k',
      componentCode: 'k',
      componentName: 'Potassium',
      unit: 'mmol/L',
      numericValue: double.tryParse(value),
      textValue: value,
      flag: flag,
      reportedAt: DateTime.now(),
      createdAt: DateTime.now(),
    );

void main() {
  late MockDatabaseService db;
  late _SignedIn auth;

  setUp(() {
    Get.reset();
    auth = _SignedIn()..who = admin;
    Get.put<AuthService>(auth);
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
  });
  tearDown(Get.reset);

  Future<LabActionOrder> current() async =>
      (await db.getLabRequestsForPatientStream('p9').first).single;

  Future<LabActionOrder> place() async {
    await db.addLabRequest(LabActionOrder(
      id: '',
      patientId: 'p9',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      status: 'received',
      tests: const ['K'],
    ));
    return current();
  }

  Future<bool> record(String value, {LabResultFlag flag = LabResultFlag.normal, String? reason}) async {
    final order = await current();
    return db.recordLabResults(
      order: order.copyWith(testResults: {'K': value}),
      results: [potassium(value, flag: flag)],
      basedOn: order.testResults,
      correctionReason: reason,
    );
  }

  test('a critical value is released at once, and checked by somebody else', () async {
    final order = await place();
    expect(await record('6.9', flag: LabResultFlag.criticalHigh), isTrue);

    final released = await current();
    expect(released.isCompleted, isTrue, reason: 'the ward is not kept waiting');
    expect(released.secondCheckDue, isTrue);
    expect(released.criticalResult, isTrue, reason: 'the worklist finds it from the order');
    expect(released.criticalCallbackPending, isTrue);
    expect((await db.getLabResultsForActionStream(order.id).first).single.awaitsSecondCheck, isTrue);

    await expectLater(
      db.checkLabResults(order.id),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('somebody other'))),
      reason: 'whoever entered it may not check it',
    );

    auth.who = bench;
    expect(await db.checkLabResults(order.id), 1);
    expect((await current()).secondCheckDue, isFalse);
    final checked = (await db.getLabResultsForActionStream(order.id).first).single;
    expect(checked.awaitsSecondCheck, isFalse);
    expect(checked.checkedAt, isNotNull);

    await expectLater(db.checkLabResults(order.id), throwsA(isA<StateError>()),
        reason: 'nothing is left to check');
  });

  test('a normal value needs no second check', () async {
    final order = await place();
    await record('4.1');
    expect((await current()).secondCheckDue, isFalse);
    await expectLater(db.checkLabResults(order.id), throwsA(isA<StateError>()));
  });

  test('a released value is changed only with a reason, beside the one it replaces', () async {
    final order = await place();
    await record('4.1');

    await expectLater(
      record('5.9'),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('reason'))),
    );
    expect(await db.getLabResultsForActionStream(order.id).first, hasLength(1));

    await record('5.9', reason: 'Transcription error');
    final rows = await db.getLabResultsForActionStream(order.id).first;
    expect(rows, hasLength(2));
    final first = rows.singleWhere((r) => r.textValue == '4.1');
    final correction = rows.singleWhere((r) => r.textValue == '5.9');
    expect(correction.supersedesId, first.id);
    expect(correction.isCorrection, isTrue);
    expect(correction.awaitsSecondCheck, isTrue);

    final corrected = await current();
    expect(corrected.correctionReason, 'Transcription error');
    expect(corrected.corrections.single['before'], {'K': '4.1'});
    expect(corrected.secondCheckDue, isTrue);
  });

  test('a value sent again unchanged is not filed twice', () async {
    final order = await place();
    await record('4.1');
    await record('4.1');
    expect(await db.getLabResultsForActionStream(order.id).first, hasLength(1));
  });

  test('the order keeps its correction and check across a save', () {
    final order = LabActionOrder(
      id: 'o1',
      patientId: 'p9',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: DateTime.utc(2026, 10, 8),
      updatedAt: DateTime.utc(2026, 10, 8),
      status: 'completed',
      tests: const ['K'],
      secondCheckDue: true,
      correctionReason: 'Transcription error',
      corrections: const [
        {'reason': 'Transcription error'},
      ],
    );
    final back = parseClinicalActionFromMap(order.toMap()) as LabActionOrder;
    expect(back.secondCheckDue, isTrue);
    expect(back.correctionReason, 'Transcription error');
    expect(back.corrections, hasLength(1));
  });

  group('the critical call-back (20261221200004)', () {
    test('is refused without read-back, and on an order with nothing critical', () async {
      final order = await place();
      await record('4.1');
      await expectLater(
        db.recordLabCriticalCallback(labRequestId: order.id, recipientName: 'Dr B', readBackConfirmed: true),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('no critical value'))),
      );
      await record('6.9', reason: 'Rerun');
      await expectLater(
        db.recordLabCriticalCallback(labRequestId: order.id, recipientName: 'Dr B', readBackConfirmed: false),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('read back'))),
      );
      await db.recordLabCriticalCallback(labRequestId: order.id, recipientName: ' Dr B ', readBackConfirmed: true);
      final called = await current();
      expect(called.criticalCallbackTo, 'Dr B');
      expect(called.criticalCallbackReadBack, isTrue);
    });
  });
}
