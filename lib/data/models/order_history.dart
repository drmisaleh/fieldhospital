import '../../app/utils/app_datetime_utils.dart';
import 'clinical_action_models.dart';
import 'standing_order_schedule.dart';

// An order's history: who did what to it, and when (Epic's Order Inquiry).
//
// action_events records each event from 20261012100000 on. An order written
// before then has none, so its history is rebuilt from the times already on
// it - ordered, acknowledged, drawn, sent, received, resulted, reviewed -
// without the names of whoever changed its status.

/// One event on an order, as action_events records it.
class ActionEvent {
  final String id;
  final String actionId;
  final DateTime at;

  /// ordered, status, acknowledged or reviewed.
  final String kind;
  final String? fromStatus;
  final String? toStatus;
  final String? byName;

  /// Why it was discontinued; what was done about a critical result.
  final String? note;

  const ActionEvent({
    required this.id,
    required this.actionId,
    required this.at,
    required this.kind,
    this.fromStatus,
    this.toStatus,
    this.byName,
    this.note,
  });

  factory ActionEvent.fromMap(Map<String, dynamic> map) => ActionEvent(
        id: map['id']?.toString() ?? '',
        actionId: map['action_id']?.toString() ?? '',
        at: AppDateTimeUtils.parseToLocalRequired(map['at']),
        kind: map['kind']?.toString() ?? 'status',
        fromStatus: map['from_status']?.toString(),
        toStatus: map['to_status']?.toString(),
        byName: map['by_name']?.toString(),
        note: map['note']?.toString(),
      );
}

/// A line in an order's history.
class OrderHistoryEntry {
  final DateTime at;
  final String title;
  final String? by;
  final String? note;

  /// A step closing or stopping the order, drawn apart from the rest.
  final bool closing;

  const OrderHistoryEntry({
    required this.at,
    required this.title,
    this.by,
    this.note,
    this.closing = false,
  });
}

/// "on_hold", "preOpCheckedIn" -> "on hold", "pre op checked in".
String _words(String status) => status
    .replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ')
    .replaceAll('_', ' ')
    .trim()
    .toLowerCase();

/// What an order moving to [to] reads as.
String _statusTitle(ClinicalAction action, String to) {
  final lab = action.actionCategory == ActionCategory.laboratory;
  return switch (to.toLowerCase()) {
    'collected' when lab => 'Specimen drawn',
    'sent' when lab => 'Specimen sent to the laboratory',
    'received' when lab => 'Specimen received by the laboratory',
    'completed' || 'reported'
        when lab || action.actionCategory == ActionCategory.radiology =>
      'Result entered',
    'acknowledged' => 'Taken on by nursing',
    'discontinued' => 'Discontinued',
    'cancelled' => 'Cancelled',
    final s => 'Marked ${_words(s)}',
  };
}

const _closingStatuses = {'discontinued', 'cancelled'};

/// [action]'s history, oldest first: its [events], each time it was carried
/// out ([checks], for a standing order), and - for what happened before
/// events were recorded - what the times on the order still say.
List<OrderHistoryEntry> orderHistory(
  ClinicalAction action, {
  Iterable<ActionEvent> events = const [],
  Iterable<StandingOrderCheck> checks = const [],
}) {
  final mine = [for (final e in events) if (e.actionId == action.id) e];
  final entries = <OrderHistoryEntry>[
    for (final e in mine)
      switch (e.kind) {
        // A verbal order's note says whose it was: "Verbal order from Dr
        // Haddad, read back", entered by the nurse named.
        'ordered' => OrderHistoryEntry(at: e.at, title: 'Ordered', by: e.byName, note: e.note),
        'cosigned' => OrderHistoryEntry(at: e.at, title: 'Cosigned', by: e.byName),
        'acknowledged' =>
          OrderHistoryEntry(at: e.at, title: 'Acknowledged by nursing', by: e.byName),
        'reviewed' => OrderHistoryEntry(
            at: e.at,
            title: 'Result reviewed',
            by: e.byName,
            note: e.note == null ? null : 'Acted on: ${e.note}',
          ),
        _ => OrderHistoryEntry(
            at: e.at,
            title: e.fromStatus?.toLowerCase() == 'held'
                ? 'Released'
                : _statusTitle(action, e.toStatus ?? ''),
            by: e.byName,
            note: e.note == null ? null : 'Reason: ${e.note}',
            closing: _closingStatuses.contains(e.toStatus?.toLowerCase()),
          ),
      },
    for (final c in checks)
      if (c.actionId == action.id)
        OrderHistoryEntry(at: c.doneAt, title: 'Carried out', by: c.doneByName, note: c.note),
  ];

  // What the order itself says, kept only where events do not: before the
  // first of them, and of a kind none of them records.
  final firstEvent = mine.isEmpty
      ? null
      : mine.map((e) => e.at).reduce((a, b) => a.isBefore(b) ? a : b);
  final recorded = {
    for (final e in mine) e.kind == 'status' ? 'status:${e.toStatus?.toLowerCase()}' : e.kind,
  };
  void derived(String kind, DateTime? at, String title, {String? by, String? note}) {
    if (at == null || recorded.contains(kind)) return;
    if (firstEvent != null && !at.isBefore(firstEvent)) return;
    entries.add(OrderHistoryEntry(at: at, title: title, by: by, note: note));
  }

  // The orderer's id where it has one: the sheet puts a name to it, as the
  // row does.
  derived('ordered', action.createdAt, 'Ordered', by: action.requestedById ?? action.requestedBy);
  final ack = action.acknowledgement;
  if (ack != null && !ack.backfilled) {
    derived('acknowledged', ack.acknowledgedAt, 'Acknowledged by nursing', by: ack.acknowledgedBy);
  }
  switch (action) {
    case LabActionOrder a:
      derived('status:collected', a.collectedAt, 'Specimen drawn');
      derived('status:sent', a.sentAt, 'Specimen sent to the laboratory');
      derived('status:received', a.receivedAt, 'Specimen received by the laboratory');
      derived('status:completed', a.completedAt, 'Result entered');
    case RadiologyActionOrder a:
      derived('status:completed', a.completedAt, 'Result entered');
    default:
      break;
  }
  final review = switch (action) {
    LabActionOrder a => a.resultReview,
    RadiologyActionOrder a => a.resultReview,
    _ => null,
  };
  if (review != null && !review.backfilled) {
    final response = review.criticalResponse;
    derived('reviewed', review.reviewedAt, 'Result reviewed',
        by: review.reviewedBy, note: response == null ? null : 'Acted on: $response');
  }

  entries.sort((a, b) => a.at.compareTo(b.at));
  return entries;
}
