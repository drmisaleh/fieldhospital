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
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/tab_strip.dart';

/// The bell lives at the right-hand end of the tab strip, which is a fixed
/// 40px row - shorter than Flutter's 48px default interactive box. These tests
/// pin the two things that move together: that the bell fits that row, and
/// that the row is there to hold it even with no chart open.
class _FakeNotificationService implements NotificationService {
  final StreamController<List<AppNotification>> inbox =
      StreamController<List<AppNotification>>.broadcast();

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
  Future<void> acknowledge(String notificationId) async {}

  @override
  Future<void> markAllRead(String userId) async {}
}

void main() {
  late _FakeNotificationService service;

  setUp(() {
    service = _FakeNotificationService();
    Get.put(
      TabsController(
        navigate: (_) {},
        notify: (_, _) {},
        focusSession: (_) {},
        releaseSession: (_) {},
        hasUnsavedWork: (_) => false,
      ),
    );
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    Get.put(NotificationController(service, auth));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Test Staff',
      email: 't@x.org',
      role: 'doctor',
    );
  });

  tearDown(Get.reset);

  Future<void> pumpStrip(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 300));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Column(children: [TabStrip()]))),
    );
    // Not pumpAndSettle: AuthController raises a snackbar when its permission
    // matrix is unavailable, and settling would wait on that animation.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a badged bell fits the strip without overflowing', (
    tester,
  ) async {
    service.inbox.add(
      List.generate(
        12,
        (i) => AppNotification(
          id: 'n$i',
          recipientId: 'u1',
          category: 'lab_result',
          severity: NotificationSeverity.critical,
          title: 'Lab result ready: FBC',
          createdAt: DateTime(2026, 9, 8, 10),
        ),
      ),
    );

    await pumpStrip(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('12'), findsOneWidget);
    expect(tester.getSize(find.byType(TabStrip)).height, equals(40.0));
  });

  testWidgets('the bell is present with no chart open', (tester) async {
    await pumpStrip(tester);

    // The whole point of moving the bell out of the workspace header: it has
    // to be reachable on routes where nothing is open.
    expect(find.byTooltip('Notifications'), findsOneWidget);
  });
}
