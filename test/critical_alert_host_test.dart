import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_notification.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/notification_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/notifications/controllers/notification_controller.dart';
import 'package:icrc_fieldhospital/ui/features/notifications/widgets/critical_alert_host.dart';

/// The blocking dialog is the one part of this feature whose failure is
/// silent: if it stops appearing, nothing errors and no test elsewhere goes
/// red - a critical observation simply waits behind a badge instead.
class _FakeNotificationService implements NotificationService {
  final StreamController<List<AppNotification>> inbox =
      StreamController<List<AppNotification>>.broadcast();

  final List<String> acknowledgements = [];
  final List<String?> actions = [];
  bool failWrites = false;

  @override
  Stream<List<AppNotification>> watchInbox(String userId, {int limit = 50}) =>
      inbox.stream;

  @override
  Future<List<AppNotification>> fetchSince(
    String userId,
    DateTime? since, {
    int limit = 50,
  }) async => const [];

  @override
  Future<void> markRead(String notificationId) async {}

  @override
  Future<void> acknowledge(String notificationId, {String? action}) async {
    if (failWrites) throw Exception('offline');
    acknowledgements.add(notificationId);
    actions.add(action);
  }

  @override
  Future<void> markAllRead(String userId) async {}
}

AppNotification _alert({
  required String id,
  NotificationSeverity severity = NotificationSeverity.critical,
  DateTime? createdAt,
}) {
  return AppNotification(
    id: id,
    recipientId: 'u1',
    category: 'critical_vital',
    severity: severity,
    title: 'Critical observation: Amina Yusuf',
    body: 'SpO₂ 82% - Critical Low',
    actionRoute: '/encounter-details?encounterId=e1',
    createdAt: createdAt ?? DateTime(2026, 9, 8, 10),
  );
}

void main() {
  late _FakeNotificationService service;
  late NotificationController ctrl;

  setUp(() {
    service = _FakeNotificationService();
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    ctrl = Get.put(NotificationController(service, auth));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Test Staff',
      email: 't@x.org',
      role: 'doctor',
    );
  });

  tearDown(Get.reset);

  Future<void> pumpHost(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CriticalAlertHost(child: SizedBox.expand())),
      ),
    );
    // Not pumpAndSettle: AuthController raises a snackbar when its permission
    // matrix is unavailable, and settling would wait on that animation.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a critical alert interrupts the workspace', (tester) async {
    service.inbox.add([_alert(id: 'c1')]);
    await pumpHost(tester);

    expect(find.text('Critical observation: Amina Yusuf'), findsOneWidget);
    expect(find.text('SpO₂ 82% - Critical Low'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Acknowledge'), findsOneWidget);
  });

  testWidgets('an info alert does not interrupt anything', (tester) async {
    service.inbox.add([_alert(id: 'n1', severity: NotificationSeverity.info)]);
    await pumpHost(tester);

    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('tapping outside does not dismiss it', (tester) async {
    service.inbox.add([_alert(id: 'c1')]);
    await pumpHost(tester);

    // Top-left corner is barrier, not dialog.
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(service.acknowledgements, isEmpty);
  });

  testWidgets('acknowledging writes the receipt and closes', (tester) async {
    service.inbox.add([_alert(id: 'c1')]);
    await pumpHost(tester);

    await sayWhatWillBeDone(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(service.acknowledgements, equals(['c1']));
    expect(find.byType(AlertDialog), findsNothing);
    expect(ctrl.needingAcknowledgement, isEmpty);
  });

  testWidgets('a failed acknowledgement keeps the alert on screen', (
    tester,
  ) async {
    service.failWrites = true;
    service.inbox.add([_alert(id: 'c1')]);
    await pumpHost(tester);

    await sayWhatWillBeDone(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The clinician must not be left believing they signed for something the
    // database never recorded.
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('Could not record'), findsOneWidget);
    expect(ctrl.needingAcknowledgement, hasLength(1));
  });

  testWidgets('a second alert follows the first', (tester) async {
    service.inbox.add([
      _alert(id: 'c1', createdAt: DateTime(2026, 9, 8, 9)),
      _alert(id: 'c2', createdAt: DateTime(2026, 9, 8, 10)),
    ]);
    await pumpHost(tester);

    await sayWhatWillBeDone(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // A burst must not lose alerts behind the one that happened to be first.
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(service.acknowledgements, equals(['c1']));
  });

  testWidgets('a critical lab result is acknowledged with what will be done', (tester) async {
    service.inbox.add([
      AppNotification(
        id: 'k1',
        recipientId: 'u1',
        category: 'lab_critical',
        severity: NotificationSeverity.critical,
        title: 'Critical result: Amina Yusuf - Electrolytes',
        body: 'Potassium (K+) 6.9 mmol/L (critical high)',
        sourceTable: 'lab_results',
        createdAt: DateTime(2026, 10, 8, 10),
      ),
    ]);
    await pumpHost(tester);

    final acknowledge = find.byKey(const Key('critical-alert-acknowledge'));
    expect(tester.widget<FilledButton>(acknowledge).onPressed, isNull,
        reason: 'acknowledging it says what is being done (acknowledge_critical_result)');

    await tester.enterText(find.byKey(const Key('critical-alert-action')), 'Repeat K+ now, ECG');
    await tester.pump();
    await tester.tap(acknowledge);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(service.acknowledgements, ['k1']);
    expect(service.actions, ['Repeat K+ now, ECG']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  // Every critical alert is answered with what will be done
  // (20261225400000): a bare tap on a critical observation stopped its
  // escalation for everyone and said nothing.
  testWidgets('every other critical alert is answered with what will be done too', (tester) async {
    service.inbox.add([_alert(id: 'c1')]);
    await pumpHost(tester);
    final acknowledge = find.byKey(const Key('critical-alert-acknowledge'));
    expect(tester.widget<FilledButton>(acknowledge).onPressed, isNull);
    await sayWhatWillBeDone(tester);
    await tester.tap(acknowledge);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.actions, ['Reviewed at the bedside']);
  });
}

/// What the clinician says they will do, which every critical alert asks.
Future<void> sayWhatWillBeDone(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('critical-alert-action')), 'Reviewed at the bedside');
  await tester.pump();
}
