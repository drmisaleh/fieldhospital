import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_notification.dart';
import '../controllers/notification_controller.dart';

/// Bell + unread badge that opens the inbox panel.
///
/// Lives at the right-hand end of the tab strip, which is the one piece of
/// chrome present on every authenticated route. Renders nothing when the
/// controller has not been registered, so a screen built outside the shell
/// (tests, previews) does not have to provide one.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  // Owned here rather than taken from MenuAnchor's builder callback, because
  // menuChildren are constructed outside that callback and the panel needs to
  // be able to close the menu when a notification is tapped.
  final MenuController _menuController = MenuController();

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<NotificationController>()) {
      return const SizedBox.shrink();
    }
    final ctrl = Get.find<NotificationController>();

    return MenuAnchor(
      controller: _menuController,
      alignmentOffset: const Offset(-320, 8),
      style: MenuStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      menuChildren: [
        _InboxPanel(ctrl: ctrl, menuController: _menuController),
      ],
      builder: (context, controller, _) {
        return Obx(() {
          final unread = ctrl.unreadCount;
          final critical = ctrl.hasCritical;

          return IconButton(
            // Sized for the 40px tab strip rather than an app bar: the
            // default 48px interactive box does not fit that row.
            iconSize: 18,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            constraints: const BoxConstraints(minWidth: 34, minHeight: 32),
            tooltip: unread == 0
                ? 'Notifications'
                : '$unread unread notification${unread == 1 ? '' : 's'}',
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
            icon: Badge(
              isLabelVisible: unread > 0,
              // Critical unread is the one state that must not read as
              // ordinary traffic, so it takes the error colour rather than the
              // badge default.
              backgroundColor: critical
                  ? Theme.of(context).colorScheme.error
                  : null,
              label: Text(unread > 99 ? '99+' : '$unread'),
              child: const Icon(LucideIcons.bell, size: 18),
            ),
          );
        });
      },
    );
  }
}

class _InboxPanel extends StatelessWidget {
  final NotificationController ctrl;
  final MenuController menuController;

  const _InboxPanel({required this.ctrl, required this.menuController});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            // Expanded rather than a Spacer: the menu is clamped to the
            // screen when the bell sits near the right edge, and a Spacer
            // leaves the title at its natural width and overflows the row
            // instead of letting it shrink.
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Notifications',
                    style: theme.textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Obx(
                  () => TextButton(
                    onPressed: ctrl.unreadCount == 0 ? null : ctrl.markAllRead,
                    child: const Text('Mark all read'),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Obx(() {
            final error = ctrl.error.value;
            if (error == null) return const SizedBox.shrink();
            return Container(
              width: double.infinity,
              color: theme.colorScheme.errorContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(
                'Alerts may be out of date: $error',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
            );
          }),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: Obx(() {
              if (!ctrl.isLoaded.value && ctrl.items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (ctrl.items.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      'Nothing needs your attention.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                );
              }
              // Eager Column rather than a ListView, deliberately. MenuAnchor
              // measures its menu's intrinsic width to size the panel, and a
              // lazy viewport cannot answer that without building every child
              // - a shrink-wrapped ListView here throws
              // "RenderShrinkWrappingViewport does not support returning
              // intrinsic dimensions" the moment the bell is tapped. The
              // inbox is capped at 50 rows by the subscription, so building
              // them all costs nothing; SingleChildScrollView keeps the
              // scrolling and can report intrinsics because its single child
              // is always instantiated.
              return SingleChildScrollView(
                // MenuAnchor's own menu panel is itself a scroll view with a
                // scrollbar, and on platforms where vertical scrollables
                // adopt the PrimaryScrollController by default both would
                // attach to it - which that scrollbar rejects outright.
                primary: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < ctrl.items.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _NotificationTile(
                        notification: ctrl.items[i],
                        onTap: () => _open(context, ctrl.items[i]),
                      ),
                    ],
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context, AppNotification n) {
    // Resolve the router before anything closes, because this context belongs
    // to the menu overlay and is defunct once the menu goes away.
    final router = GoRouter.of(context);

    // Read receipt first, so a navigation that fails still records that the
    // clinician saw the alert.
    ctrl.markRead(n);

    // close(), not Navigator.pop(). MenuAnchor shows its menu in an overlay
    // rather than pushing a route, so popping the Navigator dismissed the
    // clinician's current page instead of the menu - and on the last page it
    // asserted outright: "You have popped the last page off of the stack".
    menuController.close();

    final route = n.actionRoute;
    if (route != null && route.isNotEmpty) {
      router.go(route);
    }
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotification notification;
  final VoidCallback onTap;

  const _NotificationTile({required this.notification, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unread = notification.isUnread;

    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        color: unread
            ? theme.colorScheme.primary.withValues(alpha: 0.05)
            : Colors.transparent,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                _iconFor(notification.category),
                size: 18,
                color: _colorFor(context, notification.severity),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    notification.title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: unread ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                  if (notification.body != null &&
                      notification.body!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      notification.body!,
                      style: theme.textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    _relativeTime(notification.createdAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.textTheme.bodySmall?.color?.withValues(
                        alpha: 0.7,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (unread)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 6),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _colorFor(context, notification.severity),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Unknown categories fall back to a plain bell rather than being dropped: a
  /// notification the client does not recognise yet is still one a clinician
  /// needs to see.
  static IconData _iconFor(String category) {
    switch (category) {
      case 'lab_order':
      case 'lab_result':
        return LucideIcons.beaker;
      case 'radiology_order':
      case 'radiology_result':
        return LucideIcons.eye;
      case 'dose_due':
      case 'dose_overdue':
      case 'pharmacy_order':
      case 'pharmacy_query':
        return LucideIcons.pill;
      case 'pharmacy_resupply':
      case 'pharmacy_return':
      case 'pharmacy_low_stock':
      // A dose charted on a ward whose shelf held too little (20261220200002).
      case 'pharmacy_ward_shortfall':
      case 'pharmacy_expiry':
      case 'pharmacy_discharge':
        return LucideIcons.package;
      case 'critical_vital':
      case 'lab_critical':
      case 'imaging_critical':
      case 'critical_escalation':
        return LucideIcons.triangleAlert;
      case 'verbal_order':
      // A critical value with no call-back logged (sweep_critical_lab_
      // results, 20261221200004).
      case 'lab_callback_due':
        return LucideIcons.phoneCall;
      case 'lab_corrected':
        return LucideIcons.beaker;
      // notify_consent_override (20261117100000).
      case 'consent_override':
        return LucideIcons.siren;
      case 'surgery_requested':
      case 'surgery_scheduled':
        return LucideIcons.scissors;
      case 'triage_immediate':
        return LucideIcons.shieldAlert;
      // sweep_follow_ups (20261109100000).
      case 'follow_up_due':
      case 'follow_up_overdue':
        return LucideIcons.calendarClock;
      // set_encounter_attending (20261108100000).
      case 'attending_handover':
        return LucideIcons.stethoscope;
      default:
        return LucideIcons.bell;
    }
  }

  static Color _colorFor(BuildContext context, NotificationSeverity severity) {
    final scheme = Theme.of(context).colorScheme;
    switch (severity) {
      case NotificationSeverity.critical:
        return scheme.error;
      case NotificationSeverity.warning:
        return const Color(0xFFF59E0B);
      case NotificationSeverity.info:
        return scheme.primary;
    }
  }

  static String _relativeTime(DateTime when) {
    final diff = DateTime.now().difference(when);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('d MMM, HH:mm').format(when);
  }
}
