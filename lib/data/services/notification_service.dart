import '../models/app_notification.dart';

/// Read side of the staff notification inbox.
///
/// There is deliberately no `send` here. Notifications are produced by
/// database triggers (see
/// supabase/migrations/20260908150000_notifications.sql), never by a client:
/// an app that can write to the inbox is an app that can announce a lab result
/// that does not exist, and one that cannot alert a clinician whose device is
/// closed. The client's whole job is to read its own inbox and record what has
/// been seen.
abstract class NotificationService {
  /// Live inbox for [userId], newest first, capped at [limit].
  ///
  /// The cap is on the subscription, not on the badge: an inbox is a working
  /// list, and a clinician who is 200 notifications behind needs triage, not
  /// scrollback.
  Stream<List<AppNotification>> watchInbox(String userId, {int limit = 50});

  /// One-shot fetch of everything created after [since] (or the most recent
  /// [limit] when [since] is null).
  ///
  /// Realtime only delivers what arrives while subscribed, so anything that
  /// happened during a dropped connection, a backgrounded app or a closed
  /// laptop is never pushed. This is how the client catches up.
  Future<List<AppNotification>> fetchSince(
    String userId,
    DateTime? since, {
    int limit = 50,
  });

  Future<void> markRead(String notificationId);

  /// Records that the recipient has taken responsibility for [notificationId].
  ///
  /// Only meaningful for critical severity, and the one write in this service
  /// that is never optimistic in the UI: the clinician stays in front of the
  /// alert until the database has stored the receipt.
  ///
  /// A critical laboratory result ([AppNotification.needsActionNote]) is
  /// acknowledged with [action], what the clinician will do, through
  /// acknowledge_critical_result; the database refuses it without.
  Future<void> acknowledge(String notificationId, {String? action});

  /// Marks every unread notification for [userId] as read.
  Future<void> markAllRead(String userId);
}
