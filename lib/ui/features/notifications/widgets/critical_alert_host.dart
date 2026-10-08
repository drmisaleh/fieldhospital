import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_notification.dart';
import '../controllers/notification_controller.dart';

/// Raises a blocking dialog for critical alerts nobody has taken on yet.
///
/// Wraps the workspace so the interruption reaches the clinician wherever they
/// are. A critical observation that waits politely behind a badge is a
/// critical observation nobody reads for twenty minutes; the bell is right for
/// everything else and wrong for this.
///
/// Alerts are shown one at a time, oldest first, and the queue is re-checked
/// after each acknowledgement so a burst does not lose any.
class CriticalAlertHost extends StatefulWidget {
  final Widget child;

  const CriticalAlertHost({super.key, required this.child});

  @override
  State<CriticalAlertHost> createState() => _CriticalAlertHostState();
}

class _CriticalAlertHostState extends State<CriticalAlertHost> {
  Worker? _worker;
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    if (!Get.isRegistered<NotificationController>()) return;
    final ctrl = Get.find<NotificationController>();
    // Fires on every inbox change, including the first payload after binding.
    _worker = ever(ctrl.items, (_) => _pump());
    WidgetsBinding.instance.addPostFrameCallback((_) => _pump());
  }

  @override
  void dispose() {
    _worker?.dispose();
    super.dispose();
  }

  /// Shows the next unacknowledged critical alert, if any and if one is not
  /// already on screen.
  Future<void> _pump() async {
    if (_showing || !mounted) return;
    if (!Get.isRegistered<NotificationController>()) return;

    final ctrl = Get.find<NotificationController>();
    final queue = ctrl.needingAcknowledgement;
    if (queue.isEmpty) return;

    _showing = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _CriticalAlertDialog(ctrl: ctrl, notification: queue.first),
      );
    } finally {
      _showing = false;
    }

    // Another may have arrived while this one was open, or the same burst may
    // hold several.
    if (mounted) unawaited(_pump());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _CriticalAlertDialog extends StatefulWidget {
  final NotificationController ctrl;
  final AppNotification notification;

  const _CriticalAlertDialog({required this.ctrl, required this.notification});

  @override
  State<_CriticalAlertDialog> createState() => _CriticalAlertDialogState();
}

class _CriticalAlertDialogState extends State<_CriticalAlertDialog> {
  bool _saving = false;
  String? _error;

  /// What the clinician will do, for a critical laboratory result.
  final _action = TextEditingController();

  bool get _actionMissing =>
      widget.notification.needsActionNote && _action.text.trim().isEmpty;

  @override
  void dispose() {
    _action.dispose();
    super.dispose();
  }

  /// Records the acknowledgement, reporting whether the database took it.
  ///
  /// The dialog stays open on failure. An acknowledgement that was never
  /// stored has not happened, and closing here would leave the clinician
  /// believing it had.
  Future<bool> _acknowledge() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.ctrl.acknowledge(
        widget.notification,
        action: widget.notification.needsActionNote ? _action.text.trim() : null,
      );
      return true;
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              'Could not record your acknowledgement. Check the connection '
              'and try again.';
        });
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = widget.notification;

    return PopScope(
      // No back button, no escape key, no barrier tap. The only way past this
      // is to take responsibility for it.
      canPop: false,
      child: AlertDialog(
        icon: Icon(
          LucideIcons.triangleAlert,
          color: theme.colorScheme.error,
          size: 32,
        ),
        title: Text(n.title, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (n.body != null && n.body!.isNotEmpty)
              Text(n.body!, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Text(
              'Recorded ${DateFormat('d MMM, HH:mm').format(n.createdAt)}',
              style: theme.textTheme.labelSmall,
            ),
            if (n.needsActionNote) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('critical-alert-action'),
                controller: _action,
                autofocus: true,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'What will you do about it?',
                  hintText: 'e.g. Repeat K+ now, start insulin-dextrose, ECG',
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (n.actionRoute != null && n.actionRoute!.isNotEmpty)
            TextButton(
              onPressed: _saving || _actionMissing
                  ? null
                  : () async {
                      final route = n.actionRoute!;
                      final navigator = Navigator.of(context);
                      final router = GoRouter.of(context);
                      if (await _acknowledge()) {
                        navigator.pop();
                        router.go(route);
                      }
                    },
              child: const Text('Acknowledge & open chart'),
            ),
          FilledButton(
            key: const Key('critical-alert-acknowledge'),
            onPressed: _saving || _actionMissing
                ? null
                : () async {
                    final navigator = Navigator.of(context);
                    if (await _acknowledge()) navigator.pop();
                  },
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Acknowledge'),
          ),
        ],
      ),
    );
  }
}
