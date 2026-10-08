import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_notification.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/notification_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/notifications/controllers/notification_controller.dart';

/// Stand-in for the Supabase inbox. Emissions are driven by the test rather
/// than by a realtime socket, so the controller's own bookkeeping is what is
/// under test.
class _FakeNotificationService implements NotificationService {
  final StreamController<List<AppNotification>> _inbox =
      StreamController<List<AppNotification>>.broadcast();

  String? watchedUserId;
  final List<String> readReceipts = [];
  final List<String> acknowledgements = [];
  int markAllReadCalls = 0;

  /// When true, every write fails - the case that must not leave an unread
  /// alert looking handled.
  bool failWrites = false;

  void emit(List<AppNotification> rows) => _inbox.add(rows);

  @override
  Stream<List<AppNotification>> watchInbox(String userId, {int limit = 50}) {
    watchedUserId = userId;
    return _inbox.stream;
  }

  @override
  Future<List<AppNotification>> fetchSince(
    String userId,
    DateTime? since, {
    int limit = 50,
  }) async => const [];

  @override
  Future<void> markRead(String notificationId) async {
    if (failWrites) throw Exception('offline');
    readReceipts.add(notificationId);
  }

  @override
  Future<void> acknowledge(String notificationId, {String? action}) async {
    if (failWrites) throw Exception('offline');
    acknowledgements.add(notificationId);
  }

  @override
  Future<void> markAllRead(String userId) async {
    if (failWrites) throw Exception('offline');
    markAllReadCalls++;
  }
}

AppNotification _notification({
  required String id,
  bool unread = true,
  NotificationSeverity severity = NotificationSeverity.info,
  DateTime? acknowledgedAt,
  DateTime? createdAt,
}) {
  return AppNotification(
    id: id,
    recipientId: 'u1',
    category: 'lab_result',
    severity: severity,
    title: 'Lab result ready: FBC',
    createdAt: createdAt ?? DateTime(2026, 9, 8, 10),
    readAt: unread ? null : DateTime(2026, 9, 8, 11),
    acknowledgedAt: acknowledgedAt,
  );
}

UserProfile _user(String uid) =>
    UserProfile(uid: uid, name: 'Test Staff', email: 't@x.org', role: 'doctor');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppNotification parsing', () {
    test('reads the snake_case shape the notifications table returns', () {
      final n = AppNotification.fromMap({
        'id': 'n1',
        'recipient_id': 'u1',
        'category': 'radiology_result',
        'severity': 'warning',
        'title': 'Imaging result ready: Chest X-ray',
        'body': 'Amina Yusuf - Chest X-ray is reported.',
        'patient_id': 'p1',
        'encounter_id': 'e1',
        'action_route': '/encounter-details?encounterId=e1',
        'created_at': '2026-09-08T10:00:00Z',
        'read_at': null,
      });

      expect(n.recipientId, equals('u1'));
      expect(n.severity, equals(NotificationSeverity.warning));
      expect(n.encounterId, equals('e1'));
      expect(n.actionRoute, equals('/encounter-details?encounterId=e1'));
      expect(n.createdAt.toUtc().hour, equals(10));
      expect(n.isUnread, isTrue);
    });

    test('an unrecognised severity degrades to info rather than throwing', () {
      // A future producer may introduce a severity this build has never heard
      // of. Dropping the notification would be the worst possible response.
      final n = AppNotification.fromMap({
        'id': 'n2',
        'recipient_id': 'u1',
        'category': 'some_future_source',
        'severity': 'catastrophic',
        'title': 'Something happened',
        'created_at': '2026-09-08T10:00:00Z',
      });

      expect(n.severity, equals(NotificationSeverity.info));
      expect(n.title, equals('Something happened'));
    });
  });

  group('NotificationController', () {
    late _FakeNotificationService service;
    late AuthController auth;
    late NotificationController ctrl;

    setUp(() async {
      service = _FakeNotificationService();
      auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      ctrl = Get.put(NotificationController(service, auth));
      auth.user.value = _user('u1');
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(Get.reset);

    test('binds the inbox to the signed-in user', () {
      expect(service.watchedUserId, equals('u1'));
    });

    test('counts only unread notifications', () async {
      service.emit([
        _notification(id: 'n1'),
        _notification(id: 'n2', unread: false),
        _notification(id: 'n3', severity: NotificationSeverity.critical),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(ctrl.items.length, equals(3));
      expect(ctrl.unreadCount, equals(2));
      expect(ctrl.hasCritical, isTrue);
    });

    test('marking read updates locally and writes a receipt', () async {
      service.emit([_notification(id: 'n1')]);
      await Future<void>.delayed(Duration.zero);

      await ctrl.markRead(ctrl.items.first);

      expect(ctrl.unreadCount, equals(0));
      expect(service.readReceipts, equals(['n1']));
    });

    test('a failed receipt rolls back to unread', () async {
      service.emit([_notification(id: 'n1')]);
      await Future<void>.delayed(Duration.zero);
      service.failWrites = true;

      await ctrl.markRead(ctrl.items.first);

      // The alert must go back to looking unhandled, because it is.
      expect(ctrl.unreadCount, equals(1));
      expect(ctrl.error.value, isNotNull);
    });

    test('a failed mark-all rolls the whole list back', () async {
      service.emit([_notification(id: 'n1'), _notification(id: 'n2')]);
      await Future<void>.delayed(Duration.zero);
      service.failWrites = true;

      await ctrl.markAllRead();

      expect(ctrl.unreadCount, equals(2));
      expect(ctrl.error.value, isNotNull);
    });

    test('signing out clears the previous clinician inbox', () async {
      service.emit([_notification(id: 'n1')]);
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.items, isNotEmpty);

      auth.user.value = null;
      await Future<void>.delayed(Duration.zero);

      // A shared ward tablet must not show the last user's alerts.
      expect(ctrl.items, isEmpty);
      expect(ctrl.unreadCount, equals(0));
    });
  });

  group('critical acknowledgement', () {
    late _FakeNotificationService service;
    late AuthController auth;
    late NotificationController ctrl;

    setUp(() async {
      service = _FakeNotificationService();
      auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      ctrl = Get.put(NotificationController(service, auth));
      auth.user.value = _user('u1');
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(Get.reset);

    test('only unacknowledged criticals queue, oldest first', () async {
      service.emit([
        _notification(
          id: 'newer',
          severity: NotificationSeverity.critical,
          createdAt: DateTime(2026, 9, 8, 12),
        ),
        _notification(
          id: 'older',
          severity: NotificationSeverity.critical,
          createdAt: DateTime(2026, 9, 8, 9),
        ),
        _notification(
          id: 'done',
          severity: NotificationSeverity.critical,
          acknowledgedAt: DateTime(2026, 9, 8, 11),
        ),
        _notification(id: 'routine'),
      ]);
      await Future<void>.delayed(Duration.zero);

      // Oldest first: the reading that has waited longest is most overdue.
      expect(
        ctrl.needingAcknowledgement.map((n) => n.id),
        equals(['older', 'newer']),
      );
    });

    test('acknowledging records the receipt and clears the queue', () async {
      service.emit([
        _notification(id: 'c1', severity: NotificationSeverity.critical),
      ]);
      await Future<void>.delayed(Duration.zero);

      await ctrl.acknowledge(ctrl.items.first);

      expect(service.acknowledgements, equals(['c1']));
      expect(ctrl.needingAcknowledgement, isEmpty);
      // Acknowledging implies reading.
      expect(ctrl.unreadCount, equals(0));
    });

    test('a failed acknowledgement rethrows and stays unacknowledged', () async {
      service.emit([
        _notification(id: 'c1', severity: NotificationSeverity.critical),
      ]);
      await Future<void>.delayed(Duration.zero);
      service.failWrites = true;

      // Rethrown so the blocking dialog knows to stay open. An
      // acknowledgement the database never stored has not happened.
      await expectLater(
        ctrl.acknowledge(ctrl.items.first),
        throwsA(isA<Exception>()),
      );

      expect(ctrl.needingAcknowledgement, hasLength(1));
      expect(ctrl.error.value, isNotNull);
    });
  });
}
