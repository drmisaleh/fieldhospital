import 'dart:convert';
import '../../app/utils/app_datetime_utils.dart';

/// How loudly a notification asks to be dealt with.
///
/// Deliberately about *handling*, not about the clinical severity of what the
/// notification describes: a routine result for a critically ill patient is
/// still [info], because nothing bad happens if it waits for the next round.
enum NotificationSeverity {
  info,
  warning,
  critical;

  static NotificationSeverity parse(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'critical':
        return NotificationSeverity.critical;
      case 'warning':
        return NotificationSeverity.warning;
      default:
        return NotificationSeverity.info;
    }
  }

  String get wireValue => name;
}

/// One row of a clinician's notification inbox.
///
/// Written only by the database (see
/// supabase/migrations/20260908150000_notifications.sql); the client may set
/// [readAt] and [acknowledgedAt] and nothing else, which a column-level grant
/// enforces.
class AppNotification {
  final String id;
  final String recipientId;

  /// Producer-defined kind, e.g. `lab_result`, `radiology_order`. Free text
  /// rather than an enum on purpose: a new event source should not require a
  /// client release before its notifications can be delivered. The UI falls
  /// back to a generic icon for a category it does not recognise.
  final String category;

  final NotificationSeverity severity;
  final String title;
  final String? body;
  final String? patientId;
  final String? encounterId;

  /// go_router location this notification opens, or null when there is
  /// nowhere useful to go.
  final String? actionRoute;

  final DateTime createdAt;
  final DateTime? readAt;

  /// When the recipient confirmed they are acting on this.
  ///
  /// Separate from [readAt] on purpose: read means it reached a screen,
  /// acknowledged means a named clinician took it on. Only the second answers
  /// the question asked after an adverse event.
  final DateTime? acknowledgedAt;

  /// The table the event came from: 'lab_results' for a critical result.
  final String? sourceTable;

  const AppNotification({
    required this.id,
    required this.recipientId,
    required this.category,
    required this.severity,
    required this.title,
    this.body,
    this.patientId,
    this.encounterId,
    this.actionRoute,
    required this.createdAt,
    this.readAt,
    this.acknowledgedAt,
    this.sourceTable,
  });

  bool get isUnread => readAt == null;

  /// A critical alert nobody has taken on yet. These interrupt the workspace
  /// rather than waiting in the panel.
  bool get needsAcknowledgement =>
      severity == NotificationSeverity.critical && acknowledgedAt == null;

  /// A critical alert is acknowledged with what the clinician will do about
  /// it (acknowledge_critical_result): a bare acknowledgement stopped its
  /// escalation and said nothing. Laboratory results first (20261221200004),
  /// every critical alert since 20261225400000 - an observation, an imaging
  /// finding, an escalation.
  bool get needsActionNote => severity == NotificationSeverity.critical;

  AppNotification copyWith({
    String? id,
    String? recipientId,
    String? category,
    NotificationSeverity? severity,
    String? title,
    String? body,
    String? patientId,
    String? encounterId,
    String? actionRoute,
    DateTime? createdAt,
    DateTime? readAt,
    DateTime? acknowledgedAt,
    String? sourceTable,
  }) {
    return AppNotification(
      id: id ?? this.id,
      recipientId: recipientId ?? this.recipientId,
      category: category ?? this.category,
      severity: severity ?? this.severity,
      title: title ?? this.title,
      body: body ?? this.body,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      actionRoute: actionRoute ?? this.actionRoute,
      createdAt: createdAt ?? this.createdAt,
      readAt: readAt ?? this.readAt,
      acknowledgedAt: acknowledgedAt ?? this.acknowledgedAt,
      sourceTable: sourceTable ?? this.sourceTable,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'recipientId': recipientId,
      'category': category,
      'severity': severity.wireValue,
      'title': title,
      'body': body,
      'patientId': patientId,
      'encounterId': encounterId,
      'actionRoute': actionRoute,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'readAt': AppDateTimeUtils.toUtcIso(readAt),
      'acknowledgedAt': AppDateTimeUtils.toUtcIso(acknowledgedAt),
      'sourceTable': sourceTable,
    };
  }

  factory AppNotification.fromMap(Map<String, dynamic> map, {String? docId}) {
    return AppNotification(
      id: docId ?? map['id']?.toString() ?? '',
      recipientId:
          map['recipientId']?.toString() ??
          map['recipient_id']?.toString() ??
          '',
      category: map['category']?.toString() ?? '',
      severity: NotificationSeverity.parse(map['severity']?.toString()),
      title: map['title']?.toString() ?? '',
      body: map['body']?.toString(),
      patientId: map['patientId']?.toString() ?? map['patient_id']?.toString(),
      encounterId:
          map['encounterId']?.toString() ?? map['encounter_id']?.toString(),
      actionRoute:
          map['actionRoute']?.toString() ?? map['action_route']?.toString(),
      createdAt: AppDateTimeUtils.parseToLocalRequired(
        map['createdAt'] ?? map['created_at'],
      ),
      readAt: AppDateTimeUtils.parseToLocal(map['readAt'] ?? map['read_at']),
      acknowledgedAt: AppDateTimeUtils.parseToLocal(
        map['acknowledgedAt'] ?? map['acknowledged_at'],
      ),
      sourceTable: map['sourceTable']?.toString() ?? map['source_table']?.toString(),
    );
  }

  String toJson() => json.encode(toMap());

  factory AppNotification.fromJson(String source) =>
      AppNotification.fromMap(json.decode(source));
}
