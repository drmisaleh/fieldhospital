import 'dart:convert';
import '../../app/utils/app_datetime_utils.dart';

/// One entry from `public.audit_events`.
///
/// Distinct from [MasterDataAuditEvent], which is the jsonb shape the app still
/// *writes* into a `history` column. A trigger diverts those into audit_events
/// and blanks the column, so this is the only readable form of the trail — and
/// only for accounts holding `view_audit_logs` (RLS returns nothing otherwise,
/// rather than erroring).
class AuditEvent {
  final String id;
  final String entityType;
  final String entityId;
  final String eventId;
  final DateTime occurredAt;
  final String userId;
  final String userName;
  final String action;
  final String? reason;
  final Map<String, dynamic>? changes;

  const AuditEvent({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.eventId,
    required this.occurredAt,
    required this.userId,
    required this.userName,
    required this.action,
    this.reason,
    this.changes,
  });

  /// Human label for the audited table.
  String get entityLabel {
    switch (entityType) {
      case 'profiles':
        return 'Staff Account';
      case 'wards':
        return 'Ward';
      case 'operation_theaters':
        return 'Operation Theater';
      case 'outpatient_clinics':
        return 'Outpatient Clinic';
      case 'staff_credentials':
        return 'Badge & PIN';
      case 'encounters':
        return 'Encounter';
      default:
        return entityType;
    }
  }

  /// Flattens `{"status": {"from": "Active", "to": "Disabled"}}` into
  /// `["status: Active -> Disabled"]` for display.
  List<String> get changeSummaries {
    final result = <String>[];
    final map = changes;
    if (map == null) return result;
    map.forEach((field, value) {
      if (value is Map && (value.containsKey('from') || value.containsKey('to'))) {
        result.add('$field: ${value['from'] ?? '-'} → ${value['to'] ?? '-'}');
      } else {
        result.add('$field: $value');
      }
    });
    return result;
  }

  factory AuditEvent.fromMap(Map<String, dynamic> map) {
    return AuditEvent(
      id: map['id']?.toString() ?? '',
      entityType: map['entity_type']?.toString() ?? map['entityType']?.toString() ?? '',
      entityId: map['entity_id']?.toString() ?? map['entityId']?.toString() ?? '',
      eventId: map['event_id']?.toString() ?? map['eventId']?.toString() ?? '',
      occurredAt: AppDateTimeUtils.parseToLocalRequired(
        map['occurred_at'] ?? map['occurredAt'],
      ),
      userId: map['user_id']?.toString() ?? map['userId']?.toString() ?? '',
      userName: map['user_name']?.toString() ?? map['userName']?.toString() ?? '',
      action: map['action']?.toString() ?? 'update',
      reason: map['reason']?.toString(),
      changes: map['changes'] is Map
          ? Map<String, dynamic>.from(map['changes'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'entity_type': entityType,
        'entity_id': entityId,
        'event_id': eventId,
        'occurred_at': AppDateTimeUtils.toUtcIso(occurredAt),
        'user_id': userId,
        'user_name': userName,
        'action': action,
        'reason': reason,
        'changes': changes,
      };

  String toJson() => json.encode(toMap());

  @override
  String toString() => 'AuditEvent($entityType/$entityId $action by $userName)';
}
