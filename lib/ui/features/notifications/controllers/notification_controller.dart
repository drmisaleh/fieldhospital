import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/app_notification.dart';
import '../../../../data/services/notification_service.dart';
import '../../auth/controllers/auth_controller.dart';

/// Holds the signed-in user's notification inbox.
///
/// Registered permanently: the inbox has to keep filling while the clinician
/// is deep in a chart, not only while a panel happens to be open.
class NotificationController extends GetxController
    with WidgetsBindingObserver {
  final NotificationService _service;
  final AuthController _auth;

  NotificationController(this._service, this._auth);

  final RxList<AppNotification> items = <AppNotification>[].obs;

  /// True once the first payload for the current user has arrived. Lets the
  /// panel say "loading" rather than "no notifications" before it knows.
  final RxBool isLoaded = false.obs;

  /// Set when the inbox subscription fails. Surfaced in the panel rather than
  /// swallowed: an alerting system that has silently stopped alerting is worse
  /// than one that is visibly broken.
  final RxnString error = RxnString();

  StreamSubscription<List<AppNotification>>? _sub;
  String? _boundUserId;

  int get unreadCount => items.where((n) => n.isUnread).length;

  bool get hasCritical => items.any(
    (n) => n.isUnread && n.severity == NotificationSeverity.critical,
  );

  /// Critical alerts nobody has taken on yet, oldest first.
  ///
  /// Oldest first because the queue is worked front to back: the reading that
  /// has been waiting longest is the one most overdue a response.
  List<AppNotification> get needingAcknowledgement =>
      items.where((n) => n.needsAcknowledgement).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _bind(_auth.user.value?.uid);
    // Rebinding on the user, not just on login, also covers the shared ward
    // tablet: signing out must take the previous clinician's inbox with it.
    ever(_auth.user, (user) => _bind(user?.uid));
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Realtime delivers only what arrives while subscribed. A tablet that was
    // asleep, or a laptop whose network dropped, comes back with a gap - so
    // reconcile against the table on resume instead of trusting the stream.
    if (state == AppLifecycleState.resumed) {
      refreshInbox();
    }
  }

  void _bind(String? userId) {
    if (userId == _boundUserId) return;

    _sub?.cancel();
    _sub = null;
    _boundUserId = userId;
    items.clear();
    isLoaded.value = false;
    error.value = null;

    if (userId == null || userId.isEmpty) return;

    _sub = _service
        .watchInbox(userId)
        .listen(
          (rows) {
            items.assignAll(rows);
            isLoaded.value = true;
            error.value = null;
          },
          onError: (Object e) {
            debugPrint('Notification inbox stream failed: $e');
            error.value = e.toString().replaceAll('Exception: ', '');
          },
        );
  }

  /// Pulls the inbox straight from the table, bypassing the stream.
  Future<void> refreshInbox() async {
    final userId = _boundUserId;
    if (userId == null || userId.isEmpty) return;
    try {
      final rows = await _service.fetchSince(userId, null);
      items.assignAll(rows);
      isLoaded.value = true;
      error.value = null;
    } catch (e) {
      debugPrint('Notification inbox refresh failed: $e');
      error.value = e.toString().replaceAll('Exception: ', '');
    }
  }

  /// Records that [notification] has been seen.
  ///
  /// Updates the local copy first so the badge responds to the tap, then
  /// writes the receipt; the realtime stream replaces the optimistic row with
  /// the server's within the round trip. A failed write is rolled back rather
  /// than left showing as read - an alert that looks handled but is not is
  /// exactly the failure this system exists to prevent.
  Future<void> markRead(AppNotification notification) async {
    if (!notification.isUnread) return;

    final index = items.indexWhere((n) => n.id == notification.id);
    if (index == -1) return;
    final previous = items[index];
    items[index] = previous.copyWith(readAt: DateTime.now());

    try {
      await _service.markRead(notification.id);
    } catch (e) {
      debugPrint('Failed to mark notification read: $e');
      final current = items.indexWhere((n) => n.id == notification.id);
      if (current != -1) items[current] = previous;
      error.value = 'Could not save that this was read.';
    }
  }

  /// Records that this clinician is acting on [notification].
  ///
  /// Deliberately not optimistic, unlike [markRead]. The alert stays in front
  /// of the clinician until the database has the receipt, because the receipt
  /// is the point: an acknowledgement that was only ever local is exactly the
  /// evidence that will be missing when someone asks whether the alert was
  /// acted on. Rethrows so the dialog can keep itself open.
  Future<void> acknowledge(AppNotification notification, {String? action}) async {
    if (!notification.needsAcknowledgement) return;
    try {
      await _service.acknowledge(notification.id, action: action);
    } catch (e) {
      debugPrint('Failed to acknowledge notification: $e');
      error.value = 'Could not record your acknowledgement.';
      rethrow;
    }

    final now = DateTime.now();
    final index = items.indexWhere((n) => n.id == notification.id);
    if (index != -1) {
      items[index] = items[index].copyWith(acknowledgedAt: now, readAt: now);
    }
  }

  Future<void> markAllRead() async {
    final userId = _boundUserId;
    if (userId == null || userId.isEmpty || unreadCount == 0) return;

    final previous = List<AppNotification>.from(items);
    final now = DateTime.now();
    items.assignAll(
      items.map((n) => n.isUnread ? n.copyWith(readAt: now) : n).toList(),
    );

    try {
      await _service.markAllRead(userId);
    } catch (e) {
      debugPrint('Failed to mark all notifications read: $e');
      items.assignAll(previous);
      error.value = 'Could not save that these were read.';
    }
  }
}
