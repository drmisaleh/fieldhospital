// The laboratory card offers each action only to whoever the database lets
// take it, and the mock refuses what the specimen functions refuse.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_request_card.dart';

/// A database whose laboratory orders cannot be read the first time.
class _FailingLab extends MockDatabaseService {
  int reads = 0;

  @override
  Stream<List<LabActionOrder>> getAllLabRequestsStream() {
    reads++;
    return reads == 1 ? Stream.error(StateError('offline')) : super.getAllLabRequestsStream();
  }
}

class _SignedIn extends MockAuthService {
  UserProfile? who;

  @override
  UserProfile? get currentUser => who;
}

LabActionOrder order(String id, {String status = 'requested', List<String> tests = const ['Amylase']}) =>
    LabActionOrder(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: DateTime(2026, 10, 8, 8),
      updatedAt: DateTime(2026, 10, 8, 8),
      status: status,
      tests: tests,
    );

void main() {
  tearDown(Get.reset);

  Future<void> pumpCard(
    WidgetTester tester,
    LabActionOrder o, {
    bool canEnterResults = false,
    bool canCollect = false,
  }) async {
    final item = LabWorklist.build(requests: [o], now: DateTime(2026, 10, 8, 9)).single;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LabRequestCard(
            item: item,
            locationLabel: '',
            catalog: const [],
            canEnterResults: canEnterResults,
            canCollect: canCollect,
            now: DateTime(2026, 10, 8, 9),
            onAdvance: () {},
            onRedraw: () {},
            onStartRun: () {},
            onQuickResult: () {},
            onReject: () {},
            onBloodGroup: () {},
            onOpen: canEnterResults ? () {} : null,
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  group('the card offers what the database allows', () {
    testWidgets('the ward draws, but does not receive or enter results', (tester) async {
      await pumpCard(tester, order('o1'), canCollect: true);
      expect(find.byKey(const Key('lab-advance-o1')), findsOneWidget, reason: 'Mark drawn');
      expect(find.byKey(const Key('lab-enter-o1')), findsNothing);

      await pumpCard(tester, order('o2', status: 'sent'), canCollect: true);
      expect(find.byKey(const Key('lab-advance-o2')), findsNothing,
          reason: 'receiving is the laboratory\'s (advance_lab_specimen)');
    });

    testWidgets('somebody with neither may only look', (tester) async {
      await pumpCard(tester, order('o3'));
      expect(find.byKey(const Key('lab-advance-o3')), findsNothing);
      expect(find.byKey(const Key('lab-more-o3')), findsNothing);
    });

    testWidgets('the laboratory receives and enters results', (tester) async {
      await pumpCard(tester, order('o4', status: 'sent'), canEnterResults: true);
      expect(find.byKey(const Key('lab-advance-o4')), findsOneWidget, reason: 'Mark received');
      expect(find.byKey(const Key('lab-enter-o4')), findsOneWidget);
    });
  });

  group('the mock refuses what the specimen functions refuse', () {
    test('a nurse draws, but does not receive or start a run', () async {
      final auth = _SignedIn()
        ..who = UserProfile(uid: 'nurse1', name: 'Nurse', email: 'n@x.org', role: 'nurse');
      Get.put<AuthService>(auth);
      final db = MockDatabaseService();
      final id = await db.addLabRequest(order(''));
      await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.collected);
      await expectLater(
        db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.received),
        throwsA(isA<StateError>()),
      );
      await expectLater(db.startLabRun(labRequestId: id), throwsA(isA<StateError>()));
    });
  });

  test('the worklist says it failed, not that nothing is waiting, and reads again', () async {
    Get.put<AuthService>(MockAuthService());
    final db = _FailingLab();
    Get.put<DatabaseService>(db);
    final dash = Get.put(DashboardController());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(dash.labError.value, 'offline');
    expect(dash.labLoaded.value, isFalse);

    dash.retryLabRequests();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(dash.labError.value, isNull);
    expect(dash.labLoaded.value, isTrue);
  });
}
