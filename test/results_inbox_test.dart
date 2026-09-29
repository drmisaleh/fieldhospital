import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/results_inbox_view.dart';

class _Db extends MockDatabaseService {
  final signedOff = <String>[];

  @override
  Future<void> reviewResult(String actionId, {String? criticalResponse}) async =>
      signedOff.add(actionId);
}

Patient _patient(String id, String name) => Patient(
      id: id,
      name: name,
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: id,
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

ClinicalService _admission(String id, String patientId, String bed) => ClinicalService(
      id: id,
      patientId: patientId,
      type: ServiceType.admission,
      timestamp: DateTime(2026, 9, 28),
      bedNumber: bed,
    );

/// A result back at [completedAt], waiting for sign-off.
ClinicalAction _lab(String id, String encounterId, String patientId, String test,
        {String completedAt = '2026-09-29T10:00:00.000Z', String requestedById = 'u2'}) =>
    parseClinicalActionFromMap({
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': 'plan1',
      'actionCategory': ActionCategory.laboratory.name,
      'createdAt': '2026-09-29T08:00:00.000Z',
      'updatedAt': completedAt,
      'requestedById': requestedById,
      'status': 'completed',
      'completedAt': completedAt,
      'tests': [test],
    });

ClinicalAction _xray(String id, String encounterId, String patientId) => parseClinicalActionFromMap({
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': 'plan1',
      'actionCategory': ActionCategory.radiology.name,
      'createdAt': '2026-09-29T08:00:00.000Z',
      'updatedAt': '2026-09-29T09:00:00.000Z',
      'requestedById': 'u2',
      'status': 'completed',
      'completedAt': '2026-09-29T09:00:00.000Z',
      'modality': 'X-ray',
      'bodySite': 'Chest',
      'reportSummary': 'No pneumothorax.',
    });

LabResult _value(String actionId, String code, String text, LabResultFlag flag) => LabResult(
      id: '$actionId-$code',
      actionId: actionId,
      patientId: 'p',
      encounterId: 'e',
      componentCode: code,
      componentName: code.toUpperCase(),
      textValue: text,
      flag: flag,
      reportedAt: DateTime.utc(2026, 9, 29, 10),
      createdAt: DateTime.utc(2026, 9, 29, 10),
    );

void main() {
  tearDown(() {
    AppToast.toasts.clear();
    Get.reset();
  });

  // Amal (bed 3): a normal FBC, back at 10:00, ordered by the viewer.
  // Omar (bed 7): a critical potassium back at 11:00, a chest X-ray, and a
  // low haemoglobin.
  final results = [
    _lab('fbc', 'e1', 'p1', 'FBC', requestedById: 'u1'),
    _lab('ue', 'e2', 'p2', 'U&E', completedAt: '2026-09-29T11:00:00.000Z'),
    _xray('cxr', 'e2', 'p2'),
    _lab('hb', 'e2', 'p2', 'Hb'),
  ];
  final values = [
    _value('fbc', 'wbc', '7.1', LabResultFlag.normal),
    _value('ue', 'k', '6.8', LabResultFlag.criticalHigh),
    _value('hb', 'hb', '7.9', LabResultFlag.low),
  ];

  Future<_Db> pumpInbox(WidgetTester tester) async {
    final db = _Db();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr Test', email: 't@x.org', role: 'doctor');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: SingleChildScrollView(
            child: ResultsInbox(
              results: results,
              labResults: values,
              patients: {'p1': _patient('p1', 'Amal'), 'p2': _patient('p2', 'Omar')},
              encounters: {'e1': _admission('e1', 'p1', '3'), 'e2': _admission('e2', 'p2', '7')},
              currentUserId: 'u1',
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/encounters/:id/:tab',
        builder: (_, state) => Text('chart ${state.pathParameters['id']} ${state.pathParameters['tab']}'),
      ),
    ]);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return db;
  }

  double top(WidgetTester tester, String encounterId) =>
      tester.getTopLeft(find.byKey(Key('results-patient-$encounterId'))).dy;

  testWidgets('a card per patient, the one with a critical result first', (tester) async {
    await pumpInbox(tester);
    expect(find.text('4 results · 1 critical'), findsOneWidget);
    // Amal's result has waited longer, but Omar's potassium is critical.
    expect(top(tester, 'e2'), lessThan(top(tester, 'e1')));
    expect(find.text('Hospital Admission · Bed 7'), findsOneWidget);
    expect(find.text('Critical result'), findsOneWidget);
  });

  testWidgets('Ordered by me narrows it to the viewer\'s own', (tester) async {
    await pumpInbox(tester);
    await tester.tap(find.byKey(const Key('results-filter-mine')));
    await tester.pumpAndSettle();
    expect(find.text('1 result'), findsOneWidget);
    expect(find.byKey(const Key('results-patient-e2')), findsNothing);
  });

  testWidgets('only results normal throughout are signed off together', (tester) async {
    final db = await pumpInbox(tester);
    // Not the critical potassium, the low haemoglobin, or the X-ray report.
    expect(find.text('Sign off normal (1)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sign-off-normal-button')));
    await tester.pumpAndSettle();
    expect(find.text('Amal - FBC'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-sign-off-normal')));
    await tester.pumpAndSettle();
    expect(db.signedOff, ['fbc']);
  });

  testWidgets('each result is signed off on its row, and the chart is a tap away', (tester) async {
    final db = await pumpInbox(tester);
    await tester.tap(find.byKey(const Key('action-step-hb')));
    await tester.pumpAndSettle();
    expect(db.signedOff, ['hb']);

    await tester.tap(find.byKey(const Key('results-open-chart-e2')));
    await tester.pumpAndSettle();
    expect(find.text('chart e2 orders'), findsOneWidget);
  });

  test('a result is normal throughout only when every latest value is', () {
    expect(isAllNormalResult(results[0], values), isTrue);
    expect(isAllNormalResult(results[1], values), isFalse);
    expect(isAllNormalResult(results[2], values), isFalse, reason: 'an imaging report');
    expect(isAllNormalResult(results[0], const []), isFalse, reason: 'no values to judge');
  });
}
