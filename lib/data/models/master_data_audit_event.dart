import 'dart:convert';
import '../../app/utils/app_datetime_utils.dart';

class MasterDataAuditEvent {
  final String eventId;
  final DateTime timestamp;
  final String userId;
  final String userName;
  final String action; // 'create', 'update', 'archive', 'reactivate'
  final String? reason;
  final Map<String, dynamic>? changes;

  MasterDataAuditEvent({
    required this.eventId,
    required this.timestamp,
    required this.userId,
    required this.userName,
    required this.action,
    this.reason,
    this.changes,
  });

  Map<String, dynamic> toMap() {
    return {
      'eventId': eventId,
      'timestamp': AppDateTimeUtils.toUtcIsoRequired(timestamp),
      'userId': userId,
      'userName': userName,
      'action': action,
      if (reason != null) 'reason': reason,
      if (changes != null) 'changes': changes,
    };
  }

  factory MasterDataAuditEvent.fromMap(Map<String, dynamic> map) {
    return MasterDataAuditEvent(
      eventId: (map['eventId'] ?? map['event_id'] ?? '').toString(),
      timestamp: AppDateTimeUtils.parseToLocalRequired(map['timestamp']),
      userId: (map['userId'] ?? map['user_id'] ?? '').toString(),
      userName: (map['userName'] ?? map['user_name'] ?? '').toString(),
      action: (map['action'] ?? 'update').toString(),
      reason: map['reason']?.toString(),
      changes: map['changes'] is Map
          ? Map<String, dynamic>.from(map['changes'] as Map)
          : null,
    );
  }

  String toJson() => json.encode(toMap());

  factory MasterDataAuditEvent.fromJson(String source) =>
      MasterDataAuditEvent.fromMap(json.decode(source));
}
