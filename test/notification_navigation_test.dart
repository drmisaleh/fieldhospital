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
import 'package:icrc_fieldhospital/ui/features/notifications/widgets/notification_bell.dart';

class _FakeSvc implements NotificationService {
  final inbox = StreamController<List<AppNotification>>.broadcast();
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
  Future<void> acknowledge(String id) async {}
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
}
