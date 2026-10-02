import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/open_follow_ups_card.dart';

/// A follow-up belongs to the patient, not to the visit that ordered it: it
/// is on every chart of theirs until it is done or cancelled (20261109100000).
final _now = DateTime(2026, 10, 2, 12);

FollowUpActionOrder _followUp(
  String id, {
  String encounterId = 'er1',
  Duration? dueIn,
  String status = 'ordered',
  String title = 'Repeat CT head',
}) {
  final at = _now.subtract(const Duration(days: 2)).toUtc().toIso8601String();
  return parseClinicalActionFromMap({
    'id': id,
    'patientId': 'p1',
    'encounterId': encounterId,
    'planId': 'plan-$encounterId',
    'actionCategory': ActionCategory.followUp.name,
    'createdAt': at,
    'updatedAt': at,
    'requestedBy': 'Dr. Haddad',
    'status': status,
    'followUpTitle': title,
    if (dueIn != null) 'targetDate': _now.add(dueIn).toUtc().toIso8601String(),
  }) as FollowUpActionOrder;
}

final _er = ClinicalService(
  id: 'er1',
  patientId: 'p1',
  type: ServiceType.er,
  timestamp: DateTime(2026, 9, 28, 9),
);

void main() {
  tearDown(Get.reset);

  Future<void> signIn(WidgetTester tester, String role) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: role);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Widget host(Widget child, {double scale = 1}) => GetMaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, routes) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: routes!,
        ),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      );

  testWidgets('a follow-up from an earlier visit is on this one, overdue first', (tester) async {
    await signIn(tester, 'doctor');
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(OpenFollowUpsCard(
      now: _now,
      currentEncounterId: 'ward1',
      encounters: [_er],
      followUps: [
        _followUp('later', encounterId: 'ward1', dueIn: const Duration(days: 5), title: 'Wound check'),
        _followUp('late', dueIn: const Duration(hours: -6)),
        _followUp('undated', encounterId: 'ward1', title: 'Physio review'),
      ],
    )));
    await tester.pumpAndSettle();

    expect(find.text('Open follow-ups'), findsOneWidget);
    expect(find.text('1 overdue'), findsOneWidget);
    expect(find.text('3 open'), findsOneWidget);
    expect(find.text('From ER Visit · 28 Sep 2026'), findsOneWidget);
    expect(find.text('From this visit'), findsNWidgets(2));
    expect(find.textContaining('Overdue by 6h'), findsWidgets);

    final tops = ['late', 'later', 'undated']
        .map((id) => tester.getTopLeft(find.byKey(Key('open-follow-up-$id'))).dy)
        .toList();
    expect(tops, orderedEquals([...tops]..sort()), reason: 'overdue, then by date, undated last');

    // Whoever may place orders may close it either way.
    expect(find.byKey(const Key('action-step-late')), findsOneWidget);
    expect(find.byKey(const Key('action-secondary-step-late')), findsOneWidget);
  });

  testWidgets('a nurse may mark it done, not cancel it', (tester) async {
    await signIn(tester, 'nurse');
    await tester.pumpWidget(host(OpenFollowUpsCard(
      now: _now,
      currentEncounterId: 'ward1',
      followUps: [_followUp('late', dueIn: const Duration(hours: -6))],
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action-step-late')), findsOneWidget);
    expect(find.byKey(const Key('action-secondary-step-late')), findsNothing);
  });

  testWidgets('nothing to show is nothing, except where the card has its place', (tester) async {
    await signIn(tester, 'doctor');
    await tester.pumpWidget(host(const OpenFollowUpsCard(followUps: [], currentEncounterId: 'e1')));
    expect(find.byKey(const Key('open-follow-ups')), findsNothing);

    await tester.pumpWidget(host(const OpenFollowUpsCard(
        followUps: [], currentEncounterId: 'e1', showWhenEmpty: true)));
    expect(find.text('No open follow-ups.'), findsOneWidget);
  });

  testWidgets('cancelling asks why, and the reason is required', (tester) async {
    await signIn(tester, 'doctor');
    final db = Get.find<DatabaseService>() as MockDatabaseService;
    db.addClinicalActionForTest(_followUp('late', dueIn: const Duration(hours: -6)));
    await tester.pumpWidget(host(OpenFollowUpsCard(
      now: _now,
      currentEncounterId: 'ward1',
      followUps: [_followUp('late', dueIn: const Duration(hours: -6))],
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('action-secondary-step-late')));
    await tester.pumpAndSettle();
    final confirm = find.byKey(const Key('confirm-cancel-follow-up'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.enterText(find.byKey(const Key('cancel-follow-up-reason')), 'Seen at the referral hospital');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    final after = await db.getActionsForEncounterStream('er1').first;
    expect(after.single.status, 'cancelled');
  });

  testWidgets('it lays out at 200% text on a phone', (tester) async {
    await signIn(tester, 'doctor');
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(
      OpenFollowUpsCard(
        now: _now,
        currentEncounterId: 'ward1',
        encounters: [_er],
        followUps: [
          _followUp('late', dueIn: const Duration(hours: -6),
              title: 'Repeat CT head with contrast to exclude evolving contusion'),
          _followUp('undated', encounterId: 'ward1', title: 'Physio review'),
        ],
      ),
      scale: 2,
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Repeat CT head with contrast to exclude evolving contusion'), findsOneWidget);
  });

  test("the patient stream keeps every visit's open follow-ups, and drops a closed one", () async {
    final db = MockDatabaseService()
      ..addClinicalActionForTest(_followUp('er-ct', dueIn: const Duration(days: 1)))
      ..addClinicalActionForTest(_followUp('ward-wound', encounterId: 'ward1', dueIn: const Duration(days: -1)))
      ..addClinicalActionForTest(_followUp('done', encounterId: 'ward1', status: 'completed'))
      ..addClinicalActionForTest(_followUp('gone', encounterId: 'ward1', status: 'cancelled'));

    expect((await db.getOpenFollowUpsForPatientStream('p1').first).map((f) => f.id),
        ['ward-wound', 'er-ct']);

    await db.completeFollowUp('ward-wound');
    expect((await db.getOpenFollowUpsForPatientStream('p1').first).map((f) => f.id), ['er-ct']);
  });
}
