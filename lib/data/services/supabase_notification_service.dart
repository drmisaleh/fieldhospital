import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/app_notification.dart';
import '../../app/utils/app_datetime_utils.dart';
import 'notification_service.dart';

/// Supabase/Postgres implementation of [NotificationService].
///
/// Targets `public.notifications` from
/// supabase/migrations/20260908150000_notifications.sql. RLS restricts every
/// statement here to the caller's own inbox, so the `recipient_id` filters are
/// for efficiency and clarity rather than for safety.
class SupabaseNotificationService implements NotificationService {
  SupabaseClient get _db => Supabase.instance.client;

  static const String _table = 'notifications';

  @override
  Stream<List<AppNotification>> watchInbox(String userId, {int limit = 50}) {
    if (userId.isEmpty) return Stream.value(const []);

    // A single .eq() is all supabase_flutter's realtime stream supports - no
    // OR, no compound filter. The inbox schema is shaped around that: one row
    // per recipient means this one filter is the whole query. See the
    // migration's header for why the role-addressed alternative was rejected.
    return _db
        .from(_table)
        .stream(primaryKey: ['id'])
        .eq('recipient_id', userId)
        .order('created_at', ascending: false)
        .limit(limit)
        .map(_rowsToModels);
  }

  @override
  Future<List<AppNotification>> fetchSince(
    String userId,
    DateTime? since, {
    int limit = 50,
  }) async {
    if (userId.isEmpty) return const [];

    var query = _db.from(_table).select().eq('recipient_id', userId);
    if (since != null) {
      query = query.gt('created_at', AppDateTimeUtils.toUtcIsoRequired(since));
    }

    final rows = await query.order('created_at', ascending: false).limit(limit);
    return _rowsToModels(rows);
  }

  @override
  Future<void> markRead(String notificationId) async {
    if (notificationId.isEmpty) return;
    await _db
        .from(_table)
        .update({'read_at': AppDateTimeUtils.toUtcIsoRequired(DateTime.now())})
        .eq('id', notificationId)
        // Only writes a receipt if there isn't one, so re-opening a
        // notification does not keep moving its "seen at" forward.
        .isFilter('read_at', null);
  }

  @override
  Future<void> acknowledge(String notificationId, {String? action}) async {
    if (notificationId.isEmpty) return;
    if (action != null) {
      // Kept on the alert and on the order (20261221200004), and this
      // person's other alerts for the same order are answered with it.
      await _db.rpc('acknowledge_critical_result', params: {
        'p_notification_id': notificationId,
        'p_action': action,
      });
      return;
    }
    final now = AppDateTimeUtils.toUtcIsoRequired(DateTime.now());
    // Acknowledging implies reading, so both receipts land in one statement -
    // an acknowledged alert that still counts as unread would be a badge that
    // never clears.
    await _db
        .from(_table)
        .update({'acknowledged_at': now, 'read_at': now})
        .eq('id', notificationId)
        .isFilter('acknowledged_at', null);
  }

  @override
  Future<void> markAllRead(String userId) async {
    if (userId.isEmpty) return;
    await _db
        .from(_table)
        .update({'read_at': AppDateTimeUtils.toUtcIsoRequired(DateTime.now())})
        .eq('recipient_id', userId)
        .isFilter('read_at', null);
  }

  /// Postgres rows carry snake_case keys; [AppNotification.fromMap] accepts
  /// either casing, so this table needs no translation layer.
  List<AppNotification> _rowsToModels(List<Map<String, dynamic>> rows) {
    return rows
        .map((r) => AppNotification.fromMap(r, docId: r['id']?.toString()))
        .toList();
  }
}
