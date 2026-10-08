import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

final DateTime testNow = DateTime(2026, 9, 20, 14, 0);

LabActionOrder makeOrder(
  String id, {
  List<String> tests = const ['CBC'],
  String status = 'requested',
  ActionPriority priority = ActionPriority.routine,
  DateTime? createdAt,
  DateTime? completedAt,
  String? rejectionReason,
  String? rejectionNotes,
  DateTime? rejectedAt,
  String? criticalCallbackTo,
  DateTime? criticalCallbackAt,
  bool? criticalCallbackReadBack,
  Map<String, String> testResults = const {},
}) {
  final t = createdAt ?? testNow;
  return LabActionOrder(
    id: id,
    patientId: 'patient-1',
    encounterId: 'encounter-1',
    planId: 'plan-1',
    createdAt: t,
    updatedAt: t,
    priority: priority,
    status: status,
    tests: tests,
    completedAt: completedAt,
    rejectionReason: rejectionReason,
    rejectionNotes: rejectionNotes,
    rejectedAt: rejectedAt,
    criticalCallbackTo: criticalCallbackTo,
    criticalCallbackAt: criticalCallbackAt,
    criticalCallbackReadBack: criticalCallbackReadBack,
    testResults: testResults,
  );
}

ClinicalService makeEncounter(String id, {ServiceType type = ServiceType.opd}) {
  return ClinicalService(
    id: id,
    patientId: 'patient-1',
    type: type,
    timestamp: testNow,
  );
}

void main() {
  group('LabPortalEnhancements - Filters and Categories', () {
    test('the critical filter is the server\'s judgement, not the words in a result', () {
      final enc = makeEncounter('encounter-1');
      final normalOrder = makeOrder('ord-1', tests: ['Glucose']);
      // The server judged the latest values critical (criticalResult).
      final criticalOrder = makeOrder('ord-2', tests: ['Potassium']).copyWith(criticalResult: true);
      // The word "critical" in a value is not a critical value.
      final wordyOrder = makeOrder(
        'ord-3',
        tests: ['Potassium'],
        testResults: {'K': 'not critical'},
      );
      // A logged call-back is a critical value already handled, not one in
      // itself; this one's value is no longer critical.
      final calledOrder = makeOrder(
        'ord-4',
        tests: ['Troponin'],
        criticalCallbackTo: 'Dr. Sarah',
        criticalCallbackAt: testNow,
      );

      final items = LabWorklist.build(
        requests: [normalOrder, criticalOrder, wordyOrder, calledOrder],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );

      final criticalItems = LabWorklist.apply(items, filter: LabWorklistFilter.critical);
      expect(criticalItems.map((i) => i.request.id).toList(), ['ord-2']);
    });

    test('a critical value not yet phoned through leads, and stays in the open view', () {
      final enc = makeEncounter('encounter-1');
      final stat = makeOrder('ord-stat', tests: ['FBC'], priority: ActionPriority.stat);
      final done = makeOrder('ord-done', tests: ['K'], status: 'completed')
          .copyWith(criticalResult: true, completedAt: testNow);
      final phoned = makeOrder('ord-phoned', tests: ['K'], status: 'completed').copyWith(
        criticalResult: true,
        completedAt: testNow,
        criticalCallbackAt: testNow,
      );
      final checking = makeOrder('ord-check', tests: ['Na'], status: 'completed')
          .copyWith(secondCheckDue: true, completedAt: testNow);

      final items = LabWorklist.build(
        requests: [stat, done, phoned, checking],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );
      expect(items.first.request.id, 'ord-done', reason: 'the call comes before the bench');
      expect(items.first.needsCallback, isTrue);

      final open = LabWorklist.inView(items, LabWorklistView.open).map((i) => i.request.id);
      expect(open, ['ord-done', 'ord-check', 'ord-stat']);
      final completed = LabWorklist.inView(items, LabWorklistView.completed).map((i) => i.request.id);
      expect(completed, containsAll(['ord-done', 'ord-phoned', 'ord-check']));
      expect(LabWorklist.viewCounts(items)[LabWorklistView.open], 3);
    });

    test('rejected filter matches orders with rejected status and isRejected flag', () {
      final enc = makeEncounter('encounter-1');
      final activeOrder = makeOrder('ord-1', status: 'collected');
      final rejectedOrder = makeOrder(
        'ord-2',
        status: 'rejected',
        rejectionReason: 'hemolyzed',
        rejectionNotes: 'Grossly hemolyzed on inspection',
        rejectedAt: testNow,
      );

      final items = LabWorklist.build(
        requests: [activeOrder, rejectedOrder],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );

      // A redraw waits on the ward, so it leads its priority.
      expect(items.firstWhere((i) => i.request.id == 'ord-1').isRejected, false);
      expect(items.firstWhere((i) => i.request.id == 'ord-2').isRejected, true);
      expect(items.first.request.id, 'ord-2');

      final rejectedItems = LabWorklist.apply(
        items,
        filter: LabWorklistFilter.rejected,
      );

      expect(rejectedItems.length, 1);
      expect(rejectedItems.first.request.id, 'ord-2');
      expect(rejectedItems.first.request.rejectionReason, 'hemolyzed');
    });

    test('bench category filter segments work to appropriate laboratory bench', () {
      final enc = makeEncounter('encounter-1');
      final cbc = makeOrder('cbc-1', tests: ['CBC with Differential']);
      final lft = makeOrder('lft-1', tests: ['Liver Function Panel (LFT)']);
      final malaria = makeOrder('mal-1', tests: ['Malaria Antigen RDT']);
      final coag = makeOrder('coag-1', tests: ['Coagulation PT / INR']);
      final bloodGroup = makeOrder('bb-1', tests: ['Blood Group & Crossmatch']);
      final urine = makeOrder('uri-1', tests: ['Urinalysis Dipstick']);

      final items = LabWorklist.build(
        requests: [cbc, lft, malaria, coag, bloodGroup, urine],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );

      expect(
        LabWorklist.apply(items, bench: LabBenchCategory.hematology).map((i) => i.request.id).toList(),
        ['cbc-1'],
      );
      expect(
        LabWorklist.apply(items, bench: LabBenchCategory.biochemistry).map((i) => i.request.id).toList(),
        ['lft-1'],
      );
      expect(
        LabWorklist.apply(items, bench: LabBenchCategory.microbiology).map((i) => i.request.id).toList(),
        ['mal-1'],
      );
      expect(
        LabWorklist.apply(items, bench: LabBenchCategory.coagulation).map((i) => i.request.id).toList(),
        ['coag-1'],
      );
      expect(
        LabWorklist.apply(items, bench: LabBenchCategory.bloodBank).map((i) => i.request.id).toList(),
        ['bb-1'],
      );
      expect(
        LabWorklist.apply(items, bench: LabBenchCategory.urinalysis).map((i) => i.request.id).toList(),
        ['uri-1'],
      );
    });

    test('care unit location filter narrows orders by service origin', () {
      final opdEnc = makeEncounter('enc-opd', type: ServiceType.opd);
      final erEnc = makeEncounter('enc-er', type: ServiceType.er);
      final inpatientEnc = makeEncounter('enc-ward', type: ServiceType.admission);

      final opdOrder = LabActionOrder(
        id: 'ord-opd',
        patientId: 'patient-1',
        encounterId: 'enc-opd',
        planId: 'plan-1',
        createdAt: testNow,
        updatedAt: testNow,
        tests: ['CBC'],
      );
      final erOrder = LabActionOrder(
        id: 'ord-er',
        patientId: 'patient-1',
        encounterId: 'enc-er',
        planId: 'plan-1',
        createdAt: testNow,
        updatedAt: testNow,
        tests: ['Troponin'],
      );
      final wardOrder = LabActionOrder(
        id: 'ord-ward',
        patientId: 'patient-1',
        encounterId: 'enc-ward',
        planId: 'plan-1',
        createdAt: testNow,
        updatedAt: testNow,
        tests: ['Electrolytes'],
      );

      final items = LabWorklist.build(
        requests: [opdOrder, erOrder, wardOrder],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [opdEnc, erEnc, inpatientEnc],
        now: testNow,
      );

      expect(
        LabWorklist.apply(items, location: LabLocationFilter.outpatient).map((i) => i.request.id).toList(),
        ['ord-opd'],
      );
      expect(
        LabWorklist.apply(items, location: LabLocationFilter.emergency).map((i) => i.request.id).toList(),
        ['ord-er'],
      );
      expect(
        LabWorklist.apply(items, location: LabLocationFilter.inpatient).map((i) => i.request.id).toList(),
        ['ord-ward'],
      );
    });
  });

  group('LabTubeHelper', () {
    test('maps clinical tests to standard phlebotomy collection containers', () {
      expect(LabTubeHelper.forTest('CBC').colorName, 'Lavender');
      expect(LabTubeHelper.forTest('PT/INR').colorName, 'Light Blue');
      expect(LabTubeHelper.forTest('Electrolytes').colorName, 'Gold');
      expect(LabTubeHelper.forTest('Blood Group').colorName, 'Pink');
      expect(LabTubeHelper.forTest('Urinalysis').colorName, 'Yellow');
      expect(LabTubeHelper.forTest('Blood Gas').colorName, 'Green');
    });
  });

  group('MockDatabaseService - Specimen Rejection & Critical Callback', () {
    test('rejectLabSpecimen sets status, reason, and notes on order', () async {
      final db = MockDatabaseService();
      final order = makeOrder('reject-test-order', status: 'collected');
      await db.addLabRequest(order);

      await db.rejectLabSpecimen(
        labRequestId: 'reject-test-order',
        reason: 'clotted',
        notes: 'Specimen in EDTA microtube clotted on arrival',
      );

      final list = await db.getAllLabRequestsStream().first;
      final updated = list.firstWhere((r) => r.id == 'reject-test-order');
      expect(updated.status, 'rejected');
      expect(updated.isRejected, true);
      expect(updated.rejectionReason, 'clotted');
      expect(updated.rejectionNotes, 'Specimen in EDTA microtube clotted on arrival');
      expect(updated.rejectedBy, 'Staff');
      expect(updated.rejectedAt, isNotNull);
    });

    test('recordLabCriticalCallback logs clinician communication and readback', () async {
      final db = MockDatabaseService();
      final order = makeOrder('callback-test-order', status: 'received');
      await db.addLabRequest(order);
      // A call-back is for a critical value (record_lab_critical_callback,
      // 20261221200004): the potassium of 7.1 it phones through.
      final at = DateTime.now();
      await db.recordLabResults(
        order: order.copyWith(testResults: {for (final t in order.tests) t: '7.1'}),
        results: [
          LabResult(
            id: '',
            actionId: order.id,
            patientId: order.patientId,
            encounterId: order.encounterId,
            componentId: 'cmp_k',
            componentCode: 'k',
            componentName: 'Potassium (K+)',
            textValue: '7.1',
            reportedAt: at,
            createdAt: at,
          ),
        ],
      );

      await db.recordLabCriticalCallback(
        labRequestId: 'callback-test-order',
        recipientName: 'Dr. Emily Watson (ER Attendee)',
        readBackConfirmed: true,
        notes: 'K=7.1 communicated immediately. Insulin/dextrose protocol advised.',
      );

      final list = await db.getAllLabRequestsStream().first;
      final updated = list.firstWhere((r) => r.id == 'callback-test-order');
      expect(updated.criticalCallbackTo, 'Dr. Emily Watson (ER Attendee)');
      expect(updated.criticalCallbackReadBack, true);
      expect(updated.criticalCallbackNotes, 'K=7.1 communicated immediately. Insulin/dextrose protocol advised.');
      expect(updated.criticalCallbackBy, 'Staff');
      expect(updated.criticalCallbackAt, isNotNull);
    });
  });

  group('LabAnalyticalStage Workflow Evaluation', () {
    final enc = makeEncounter('enc-1');

    test('evaluates queued when order is on the bench and run not yet started', () {
      final order = makeOrder('ord-queued', status: 'received');
      final items = LabWorklist.build(
        requests: [order],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );

      expect(items.first.stage, LabSpecimenStage.received);
      expect(items.first.analyticalStage, LabAnalyticalStage.queued);
      expect(items.first.analyticalStage.label, 'In Queue');
    });

    test('evaluates processing when current run is actively running on analyzer', () {
      final order = LabActionOrder(
        id: 'ord-running',
        patientId: 'patient-1',
        encounterId: 'enc-1',
        planId: 'plan-1',
        createdAt: testNow.subtract(const Duration(hours: 1)),
        updatedAt: testNow,
        status: 'received',
        tests: ['CBC'],
        receivedAt: testNow.subtract(const Duration(minutes: 30)),
        processingStartedAt: testNow.subtract(const Duration(minutes: 15)),
        processingStartedBy: 'Tech Amal',
      );
      final items = LabWorklist.build(
        requests: [order],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );

      expect(items.first.analyticalStage, LabAnalyticalStage.processing);
      expect(items.first.analyticalStage.label, 'In Analysis');
    });

    test('evaluates preliminary when partial results or preliminary findings are entered', () {
      final order = LabActionOrder(
        id: 'ord-prelim',
        patientId: 'patient-1',
        encounterId: 'enc-1',
        planId: 'plan-1',
        createdAt: testNow.subtract(const Duration(hours: 1)),
        updatedAt: testNow,
        status: 'received',
        tests: ['CBC', 'Diff'],
        testResults: {'CBC': 'Hb 8.2 g/dL'},
      );
      final items = LabWorklist.build(
        requests: [order],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );

      expect(items.first.analyticalStage, LabAnalyticalStage.preliminary);
      expect(items.first.analyticalStage.label, 'Preliminary');
    });

    test('evaluates resulted when order is completed and awaits clinician review', () {
      final order = makeOrder('ord-resulted', status: 'completed', completedAt: testNow);
      final items = LabWorklist.build(
        requests: [order],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );

      expect(items.first.analyticalStage, LabAnalyticalStage.resulted);
      expect(items.first.analyticalStage.label, 'Resulted');
    });

    test('evaluates reviewed when order is completed and clinician has signed off', () {
      final order = LabActionOrder(
        id: 'ord-reviewed',
        patientId: 'patient-1',
        encounterId: 'enc-1',
        planId: 'plan-1',
        createdAt: testNow.subtract(const Duration(hours: 2)),
        updatedAt: testNow,
        status: 'completed',
        completedAt: testNow.subtract(const Duration(hours: 1)),
        tests: ['CBC'],
        resultReview: ResultReview(
          reviewedAt: testNow,
          reviewedBy: 'Dr. Sarah Attendee',
          reviewedById: 'doc-1',
        ),
      );
      final items = LabWorklist.build(
        requests: [order],
        patientNames: {'patient-1': 'Patient One'},
        encounters: [enc],
        now: testNow,
      );

      expect(items.first.analyticalStage, LabAnalyticalStage.reviewed);
      expect(items.first.analyticalStage.label, 'Reviewed & Signed');
    });
  });
}

