import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/app_notification.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/notification_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/notifications/controllers/notification_controller.dart';
import 'package:icrc_fieldhospital/ui/features/notifications/widgets/critical_alert_host.dart';
import 'package:icrc_fieldhospital/ui/features/notifications/widgets/notification_bell.dart';

class _FakeSvc implements NotificationService {
  final inbox = StreamController<List<AppNotification>>.broadcast();
  final List<String> acknowledgements = [];
  bool failWrites = false;
  @override
  Stream<List<AppNotification>> watchInbox(String u, {int limit = 50}) =>
      inbox.stream;
  @override
  Future<List<AppNotification>> fetchSince(
    String u,
    DateTime? s, {
    int limit = 50,
  }) async => const [];
  @override
  Future<void> markRead(String id) async {}
  @override
  Future<void> acknowledge(String id, {String? action}) async {
    if (failWrites) throw Exception('offline');
    acknowledgements.add(id);
  }
  @override
  Future<void> markAllRead(String u) async {}
}

/// The panel lives in MenuAnchor's overlay, not on the Navigator, so the way
/// it dismisses itself is not a detail. Closing it with Navigator.pop() took
/// the clinician's current page down instead of the menu, and on the last
/// remaining page go_router asserted outright: "You have popped the last page
/// off of the stack". Neither the strip test nor the alert-host test caught
/// it, because neither one tapped a notification with a router present.
void main() {
  testWidgets('tapping a notification opens its route, not a page pop', (
    tester,
  ) async {
    final svc = _FakeSvc();
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    Get.put(NotificationController(svc, auth));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'S',
      email: 'e',
      role: 'doctor',
    );
    addTearDown(Get.reset);

    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: NotificationBell(),
            ),
          ),
        ),
        GoRoute(
          path: '/encounter-details',
          builder: (_, _) =>
              const Scaffold(body: Center(child: Text('CHART OPEN'))),
        ),
      ],
    );

    svc.inbox.add([
      AppNotification(
        id: 'n1',
        recipientId: 'u1',
        category: 'lab_result',
        severity: NotificationSeverity.info,
        title: 'Lab result ready: FBC',
        actionRoute: '/encounter-details',
        createdAt: DateTime(2026, 9, 9, 10),
      ),
    ]);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byType(IconButton).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Lab result ready: FBC'), findsOneWidget);

    await tester.tap(find.text('Lab result ready: FBC'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(tester.takeException(), isNull);
    expect(find.text('CHART OPEN'), findsOneWidget);
  });

  testWidgets('a notification with no route just closes the panel', (
    tester,
  ) async {
    final svc = _FakeSvc();
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    Get.put(NotificationController(svc, auth));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'S',
      email: 'e',
      role: 'doctor',
    );
    addTearDown(Get.reset);

    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: NotificationBell(),
            ),
          ),
        ),
      ],
    );

    svc.inbox.add([
      AppNotification(
        id: 'n2',
        recipientId: 'u1',
        category: 'some_future_source',
        severity: NotificationSeverity.info,
        title: 'Something happened',
        createdAt: DateTime(2026, 9, 9, 10),
      ),
    ]);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(IconButton).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Something happened'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // The panel is gone and the page underneath is untouched.
    expect(tester.takeException(), isNull);
    expect(find.text('Something happened'), findsNothing);
    expect(find.byType(NotificationBell), findsOneWidget);
  });

  group('Acknowledge & open chart', () {
    // The critical dialog navigates after awaiting a write, so its context
    // crosses an async gap - a different hazard from the panel's, and the one
    // path in the feature that both acknowledges and routes. The plain
    // Acknowledge button is covered in critical_alert_host_test.dart; this is
    // the button that also moves the clinician.
    late _FakeSvc svc;
    late NotificationController ctrl;
    late GoRouter router;

    setUp(() {
      svc = _FakeSvc();
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      ctrl = Get.put(NotificationController(svc, auth));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'S',
        email: 'e',
        role: 'doctor',
      );
      router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(
              body: CriticalAlertHost(child: Center(child: Text('HOME'))),
            ),
          ),
          GoRoute(
            path: '/encounter-details',
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('CHART OPEN'))),
          ),
        ],
      );
    });

    tearDown(Get.reset);

    Future<void> pumpCritical(WidgetTester tester) async {
      svc.inbox.add([
        AppNotification(
          id: 'c1',
          recipientId: 'u1',
          category: 'critical_vital',
          severity: NotificationSeverity.critical,
          title: 'Critical observation: Amina Yusuf',
          body: 'SpO2 82% - Critical Low',
          actionRoute: '/encounter-details',
          createdAt: DateTime(2026, 9, 9, 10),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('records the receipt, closes, and opens the chart', (
      tester,
    ) async {
      await pumpCritical(tester);
      expect(find.text('Acknowledge & open chart'), findsOneWidget);

      // Every critical alert says what will be done (20261225400000).
      await tester.enterText(find.byKey(const Key('critical-alert-action')), 'Reviewed at the bedside');
      await tester.pump();
      await tester.tap(find.text('Acknowledge & open chart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(tester.takeException(), isNull);
      expect(svc.acknowledgements, equals(['c1']));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('CHART OPEN'), findsOneWidget);
      expect(ctrl.needingAcknowledgement, isEmpty);
    });

    testWidgets('a failed write neither closes the alert nor navigates', (
      tester,
    ) async {
      svc.failWrites = true;
      await pumpCritical(tester);

      // Every critical alert says what will be done (20261225400000).
      await tester.enterText(find.byKey(const Key('critical-alert-action')), 'Reviewed at the bedside');
      await tester.pump();
      await tester.tap(find.text('Acknowledge & open chart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Navigating away from an alert whose acknowledgement was never stored
      // would lose it silently - the clinician moves on believing they signed
      // for it.
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('Could not record'), findsOneWidget);
      expect(find.text('CHART OPEN'), findsNothing);
      expect(ctrl.needingAcknowledgement, hasLength(1));
    });
  });
}
