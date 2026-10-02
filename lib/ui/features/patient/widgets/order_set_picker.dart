import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/services/clinical_plan_templates.dart';
import '../../../design_system/design_system.dart';

/// A heading in the order set picker and the sets under it: the chart's own
/// specialty, the diagnoses, the hospital's saved sets, the rest.
class OrderSetGroup {
  final String title;
  final IconData icon;
  final Color hue;
  final List<OrderSetTemplate> sets;

  /// Offered for a reason about this patient - the chart's specialty, a
  /// diagnosis - and so worth a one-tap suggestion outside the picker.
  final bool suggested;

  const OrderSetGroup({
    required this.title,
    required this.icon,
    required this.hue,
    required this.sets,
    this.suggested = false,
  });
}

/// Every order set, findable: a search over names, descriptions and the
/// orders themselves, grouped by why each is offered, each saying how many
/// orders it adds and of what kind, and opening to list them before they are
/// added. The plan form used to lay every set out as a wall of chips above
/// the orders, most of them offered for no reason.
class OrderSetPicker extends StatefulWidget {
  final List<OrderSetGroup> groups;

  /// The orders [OrderSetTemplate] would add, for the preview.
  final List<ClinicalAction> Function(OrderSetTemplate) ordersOf;

  const OrderSetPicker({super.key, required this.groups, required this.ordersOf});

  /// The set chosen, or null when the picker is closed without one.
  static Future<OrderSetTemplate?> show(
    BuildContext context, {
    required List<OrderSetGroup> groups,
    required List<ClinicalAction> Function(OrderSetTemplate) ordersOf,
  }) =>
      showModalBottomSheet<OrderSetTemplate>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: AppDimensions.dialogLarge),
        builder: (_) => OrderSetPicker(groups: groups, ordersOf: ordersOf),
      );

  @override
  State<OrderSetPicker> createState() => _OrderSetPickerState();
}

class _OrderSetPickerState extends State<OrderSetPicker> {
  String _query = '';
  String? _open;

  /// Each set's orders, built once: they are only shown, never kept.
  final _orders = <OrderSetTemplate, List<ClinicalAction>>{};
  List<ClinicalAction> _ordersOf(OrderSetTemplate t) =>
      _orders.putIfAbsent(t, () => widget.ordersOf(t));

  bool _matches(OrderSetTemplate t) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return t.title.toLowerCase().contains(q) ||
        t.description.toLowerCase().contains(q) ||
        _ordersOf(t).any((a) => a.title.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final shown = [
      for (final g in widget.groups)
        (group: g, sets: g.sets.where(_matches).toList()),
    ].where((g) => g.sets.isNotEmpty).toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lgPlus,
            0,
            AppSpacing.lgPlus,
            AppSpacing.lgPlus,
          ),
          child: Column(
            key: const Key('order-set-picker'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Order sets', style: text.dialogTitle),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'A set adds its orders to this plan. Each can be changed or removed before '
                'the plan is saved.',
                style: text.caption,
              ),
              const SizedBox(height: AppSpacing.md),
              AppSearchField(
                key: const Key('order-set-search'),
                hintText: 'Search sets or the orders in them',
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: AppSpacing.sm),
              Flexible(
                child: shown.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: AppEmptyState(
                          icon: LucideIcons.searchX,
                          title: 'No order set matches "${_query.trim()}"',
                        ),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final g in shown) ...[
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.md,
                                bottom: AppSpacing.xs,
                              ),
                              child: Row(
                                children: [
                                  Icon(g.group.icon, size: AppDimensions.iconXs, color: g.group.hue),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  Expanded(
                                    child: Text(
                                      g.group.title,
                                      style: text.label.copyWith(color: g.group.hue),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (final set in g.sets)
                              _OrderSetTile(
                                key: Key('order-set-${set.title}'),
                                set: set,
                                hue: g.group.hue,
                                orders: _ordersOf(set),
                                open: _open == '${g.group.title}/${set.title}',
                                onToggle: () => setState(() {
                                  final id = '${g.group.title}/${set.title}';
                                  _open = _open == id ? null : id;
                                }),
                                onAdd: () => Navigator.of(context).pop(set),
                              ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One set: its name and what it is for, how many orders of what kind, and
/// - opened - the orders themselves. Add takes it.
class _OrderSetTile extends StatelessWidget {
  final OrderSetTemplate set;
  final Color hue;
  final List<ClinicalAction> orders;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback onAdd;

  const _OrderSetTile({
    super.key,
    required this.set,
    required this.hue,
    required this.orders,
    required this.open,
    required this.onToggle,
    required this.onAdd,
  });

  /// "5 orders · 2 Laboratory · 2 Medication · 1 Monitoring".
  String get _summary {
    final counts = <ActionCategory, int>{};
    for (final o in orders) {
      counts[o.actionCategory] = (counts[o.actionCategory] ?? 0) + 1;
    }
    return [
      orders.length == 1 ? '1 order' : '${orders.length} orders',
      for (final e in counts.entries) '${e.value} ${e.key.displayName}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final description = set.description.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onToggle,
          borderRadius: AppRadius.buttonAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm, horizontal: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xxs),
                  child: Icon(
                    open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                    size: AppDimensions.iconSm,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(set.title, style: text.cardTitle),
                      if (description.isNotEmpty) Text(description, style: text.bodySmall),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(_summary, key: Key('order-set-summary-${set.title}'), style: text.caption),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                TextButton.icon(
                  key: Key('order-set-add-${set.title}'),
                  onPressed: orders.isEmpty ? null : onAdd,
                  icon: Icon(LucideIcons.plus, size: AppDimensions.iconSm, color: hue),
                  label: Text('Add', style: TextStyle(color: hue)),
                ),
              ],
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.xl,
              right: AppSpacing.sm,
              bottom: AppSpacing.sm,
            ),
            child: AppInset(
              key: Key('order-set-orders-${set.title}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final o in orders)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xxs),
                            child: Icon(
                              o.actionCategory.icon,
                              size: AppDimensions.iconXs,
                              color: o.actionCategory.color,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(child: Text(o.title, style: text.body)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
