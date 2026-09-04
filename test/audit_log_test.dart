import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/audit_event.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/admin/controllers/user_management_controller.dart';

void main() {
  group('AuditEvent parsing', () {
    test('reads the snake_case shape returned by audit_events', () {
      final event = AuditEvent.fromMap({
        'id': 'a1',
        'entity_type': 'profiles',
        'entity_id': 'u5',
        'event_id': 'audit_1',
        'occurred_at': '2026-09-01T10:00:00Z',
        'user_id': 'u1',
        'user_name': 'Admin',
        'action': 'archive',
        'reason': 'Staff account disabled',
        'changes': {
          'status': {'from': 'Active', 'to': 'Disabled'},
        },
      });

      expect(event.entityType, equals('profiles'));
      expect(event.entityLabel, equals('Staff Account'));
      expect(event.action, equals('archive'));
      expect(event.userName, equals('Admin'));
      expect(event.occurredAt.toUtc().hour, equals(10));
      expect(event.changeSummaries, equals(['status: Active → Disabled']));
    });

    test('tolerates a row with no reason or changes', () {
      final event = AuditEvent.fromMap({
        'id': 'a2',
        'entity_type': 'wards',
        'entity_id': 'w1',
        'event_id': 'audit_2',
        'occurred_at': '2026-09-02T08:30:00Z',
        'action': 'create',
      });

      expect(event.reason, isNull);
      expect(event.changeSummaries, isEmpty);
      expect(event.entityLabel, equals('Ward'));
      // user_name absent -> empty, which the view renders as "System".
      expect(event.userName, isEmpty);
    });

    test('falls back to the raw table name for an unknown entity', () {
      final event = AuditEvent.fromMap({
        'entity_type': 'some_future_table',
        'entity_id': 'x',
        'event_id': 'e',
        'occurred_at': '2026-09-02T08:30:00Z',
        'action': 'update',
      });
      expect(event.entityLabel, equals('some_future_table'));
    });
  });

  group('Audit log filtering', () {
    late UserManagementController controller;

    setUp(() {
      Get.reset();
      controller = UserManagementController(AuthRepository(MockAuthService()));
      controller.auditEvents.assignAll(MockAuthService.mockAuditEvents);
    });

    tearDown(Get.reset);

    test('returns everything with no filters, newest first', () {
      final list = controller.filteredAuditEvents;
      expect(list.length, equals(3));
      expect(
        list.first.occurredAt.isAfter(list.last.occurredAt),
        isTrue,
        reason: 'audit trail should read newest first',
      );
    });

    test('filters by entity type', () {
      controller.auditEntityFilter.value = 'wards';
      expect(controller.filteredAuditEvents.length, equals(1));
      expect(controller.filteredAuditEvents.single.entityType, equals('wards'));
    });

    test('filters by action', () {
      controller.auditActionFilter.value = 'archive';
      expect(controller.filteredAuditEvents.single.action, equals('archive'));
    });

    test('search matches actor, reason and entity label', () {
      controller.auditSearch.value = 'handover';
      expect(controller.filteredAuditEvents.length, equals(1));

      controller.auditSearch.value = 'ward';
      expect(controller.filteredAuditEvents.length, equals(1));

      controller.auditSearch.value = 'Sarah';
      expect(controller.filteredAuditEvents.length, equals(3));
    });

    test('entity and action filters compose', () {
      controller.auditEntityFilter.value = 'profiles';
      controller.auditActionFilter.value = 'create';
      expect(controller.filteredAuditEvents, isEmpty);
    });

    test('filter option lists are derived from the loaded trail', () {
      expect(controller.auditEntityTypes, equals(['profiles', 'wards']));
      expect(controller.auditActions, equals(['archive', 'create', 'update']));
    });
  });
}
