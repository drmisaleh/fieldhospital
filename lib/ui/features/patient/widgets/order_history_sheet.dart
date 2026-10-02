import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/order_history.dart';
import '../../../../data/models/order_repeat.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import 'order_change_dialogs.dart';
import 'order_row.dart';

/// An order's history, oldest first: who ordered it, took it on, carried it
/// out, signed its result off or stopped it - and why - and when. Tapping an
/// order with no screen of its own to be worked on used to do nothing.
class OrderHistorySheet extends StatefulWidget {
  final ClinicalAction action;

  const OrderHistorySheet({super.key, required this.action});

  static Future<void> show(BuildContext context, ClinicalAction action) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (_) => OrderHistorySheet(action: action),
      );

  @override
  State<OrderHistorySheet> createState() => _OrderHistorySheetState();
}

class _OrderHistorySheetState extends State<OrderHistorySheet> {
  ClinicalAction get action => widget.action;

  /// Asked once, when the sheet opens. They were made in build, so every
  /// rebuild - the keyboard, a theme change - asked the database again and
  /// opened another live query (AGENTS.md, rule 2).
  late final Future<List<ActionEvent>> _events =
      Get.find<DatabaseService>().getActionEvents(action.id);
  late final Stream<List<StandingOrderCheck>> _checks = isStandingOrder(action)
      ? Get.find<DatabaseService>().getStandingOrderChecksForEncounterStream(action.encounterId)
      : Stream<List<StandingOrderCheck>>.value(const []);

  @override
  Widget build(BuildContext context) {
    final surfaces = AppSurfaces.of(context);
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    String? name(String? by) => by == null ? null : auth?.getUserName(by, fallback: by) ?? by;
    // Whoever may place orders repeats one, or changes a standing order still
    // in force.
    final mayOrder = auth?.can(AppPermissions.createClinicalPlan) ?? false;
    final canRepeat = mayOrder && isRepeatable(action);
    final canModify = mayOrder && isStandingOrder(action) && isActionOpen(action);
    Future<void> then(Future<bool> Function(BuildContext, ClinicalAction) change) async {
      final navigator = Navigator.of(context);
      if (await change(context, action)) navigator.pop();
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            key: Key('order-history-${action.id}'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(action.actionCategory.icon, color: action.actionCategory.color, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      action.title,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                  ),
                  ActionStatusBadge(action: action),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${action.actionCategory.displayName} · ${action.priority.displayName}',
                style: TextStyle(fontSize: 12, color: surfaces.mutedText),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: FutureBuilder<List<ActionEvent>>(
                  future: _events,
                  builder: (context, events) => StreamBuilder<List<StandingOrderCheck>>(
                    stream: _checks,
                    builder: (context, checked) {
                      if (!events.hasData && !events.hasError) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: CircularProgressIndicator(),
                          ),
                        );
                      }
                      final entries = orderHistory(
                        action,
                        events: events.data ?? const [],
                        checks: checked.data ?? const [],
                      );
                      return ListView(
                        shrinkWrap: true,
                        children: [
                          if (events.hasError)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'The full history could not be loaded; this is what the order itself records.',
                                style: TextStyle(fontSize: 12, color: surfaces.mutedText),
                              ),
                            ),
                          for (final (i, e) in entries.indexed)
                            _Entry(
                              entry: e,
                              by: name(e.by),
                              last: i == entries.length - 1,
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              if (canRepeat || canModify) ...[
                const Divider(height: 24),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    if (canModify)
                      OutlinedButton.icon(
                        key: const Key('order-modify'),
                        onPressed: () => then(modifyStandingOrder),
                        icon: const Icon(LucideIcons.pencil, size: 16),
                        label: const Text('Modify'),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                      ),
                    if (canRepeat)
                      FilledButton.icon(
                        key: const Key('order-repeat'),
                        onPressed: () => then(repeatOrder),
                        icon: const Icon(LucideIcons.repeat, size: 16),
                        label: const Text('Repeat'),
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  final OrderHistoryEntry entry;
  final String? by;
  final bool last;

  const _Entry({required this.entry, required this.by, required this.last});

  @override
  Widget build(BuildContext context) {
    final surfaces = AppSurfaces.of(context);
    final dot = entry.closing ? ActionStanding.withdrawn.color : AppTheme.action;
    final when = DateFormat('d MMM HH:mm').format(entry.at);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Icon(
                  entry.closing ? LucideIcons.circleSlash : LucideIcons.circleDot,
                  size: 14,
                  color: dot,
                ),
                if (!last)
                  Expanded(
                    child: Container(width: 2, color: surfaces.divider),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  Text(
                    by == null ? when : '$when · $by',
                    style: TextStyle(fontSize: 12, color: surfaces.mutedText),
                  ),
                  if (entry.note != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(entry.note!, style: const TextStyle(fontSize: 13)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
