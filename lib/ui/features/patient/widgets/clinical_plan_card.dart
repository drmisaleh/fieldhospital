import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/plan_orders.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';

import '../views/clinical_plan_form_view.dart';
import 'order_row.dart';

class ClinicalPlanCard extends StatefulWidget {
  final ClinicalPlan plan;
  final bool initiallyExpanded;

  /// The encounter's orders and medication orders, which the chart already
  /// streams. The card lists this plan's share of them.
  final List<ClinicalAction> encounterActions;

  /// The encounter's plans, to name the plan a medication was started under.
  final List<ClinicalPlan> plans;

  /// Which of the plan's orders to list: the action centre's filter applies
  /// inside a plan as well as to which plans are shown.
  final ActionFilter filter;

  /// The chart's patient and encounter, which an order opens with.
  final Patient? patient;
  final ClinicalService? encounter;

  /// The encounter's structured lab results, flags and all.
  final List<LabResult> labResults;

  /// When each standing order is next due: one that is due is pending, and
  /// its row says since when.
  final StandingSchedule schedule;

  /// Lists the plan's orders as compact rows, as the action centre's toggle
  /// chose.
  final bool compactOrders;

  /// Whether the card is open, when the list keeps that for each plan - so
  /// a card built again, scrolled back into view or under another filter,
  /// opens as the clinician left it. Null: the card keeps it itself, from
  /// [initiallyExpanded].
  final bool? expanded;
  final ValueChanged<bool>? onExpandedChanged;

  /// The encounter's orders worked out once by the list: each row's step,
  /// latest values and standing, and the worklist's order. Worked out here
  /// when the card stands on its own.
  final OrderFactsIndex? facts;

  /// Ticks each minute, for the rows' "3h ago" and "Overdue by 45m".
  final ValueListenable<DateTime>? clock;

  const ClinicalPlanCard({
    super.key,
    required this.plan,
    required this.encounterActions,
    this.plans = const [],
    this.patient,
    this.encounter,
    this.labResults = const [],
    this.initiallyExpanded = true,
    this.filter = ActionFilter.all,
    this.schedule = StandingSchedule.none,
    this.compactOrders = false,
    this.expanded,
    this.onExpandedChanged,
    this.facts,
    this.clock,
  });

  @override
  State<ClinicalPlanCard> createState() => _ClinicalPlanCardState();
}

class _ClinicalPlanCardState extends State<ClinicalPlanCard>
    with AutomaticKeepAliveClientMixin {
  late bool _isExpanded;

  bool get _open => widget.expanded ?? _isExpanded;

  /// An open card stays built while it is scrolled out of view, so its
  /// medication log is not opened again each time it comes back.
  @override
  bool get wantKeepAlive => _open;

  /// What was done to medications under this plan: the one thing the
  /// encounter's lists do not hold. It used to be one of three live queries
  /// per card, the other two repeating what the chart already had.
  Stream<List<MedicationOrderActionLog>>? _logsStream;
  String? _planId;

  @override
  void initState() {
    // Before the keep-alive mixin's initState asks whether the card is open.
    _isExpanded = widget.initiallyExpanded;
    super.initState();
    _ensureLogsStream();
  }

  @override
  void didUpdateWidget(covariant ClinicalPlanCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ensureLogsStream();
    if (oldWidget.expanded != widget.expanded) updateKeepAlive();
  }

  /// The log is opened once the card is first opened, and once per plan.
  void _ensureLogsStream() {
    if (!_open) return;
    if (_planId != widget.plan.id || _logsStream == null) {
      _planId = widget.plan.id;
      _logsStream = Get.find<DatabaseService>()
          .getMedicationOrderActionsForPlanStream(widget.plan.id);
    }
  }

  void _toggle() {
    final next = !_open;
    final onChanged = widget.onExpandedChanged;
    if (onChanged != null) {
      // The list keeps it; the card opens its log when handed the change.
      onChanged(next);
      return;
    }
    setState(() => _isExpanded = next);
    _ensureLogsStream();
    updateKeepAlive();
  }

  OrderFactsIndex? _ownFacts;
  (Object?, Object?, Object?)? _ownFactsKey;

  /// The list's facts, or the card's own, worked out once per change of the
  /// orders, results or schedule it is handed.
  OrderFactsIndex get _facts {
    final handed = widget.facts;
    if (handed != null) return handed;
    final key = (widget.encounterActions, widget.labResults, widget.schedule);
    if (_ownFacts == null || !_sameKey(_ownFactsKey!, key)) {
      _ownFactsKey = key;
      _ownFacts = OrderFactsIndex.of(
        actions: widget.encounterActions,
        labResults: widget.labResults,
        schedule: widget.schedule,
        can: _can,
      );
    }
    return _ownFacts!;
  }

  static bool _sameKey((Object?, Object?, Object?) a, (Object?, Object?, Object?) b) =>
      identical(a.$1, b.$1) && identical(a.$2, b.$2) && identical(a.$3, b.$3);

  /// The rows last listed, and what they were listed from.
  List<ClinicalAction>? _rows;
  (Object?, Object?, Object?, Object?, Object?)? _rowsKey;

  List<ClinicalAction> _rowsFor(List<MedicationOrderActionLog> logs) {
    final facts = _facts;
    final key = (widget.encounterActions, logs, widget.plans, widget.filter, facts);
    final last = _rowsKey;
    if (_rows == null ||
        last == null ||
        !identical(last.$1, key.$1) ||
        !identical(last.$2, key.$2) ||
        !identical(last.$3, key.$3) ||
        last.$4 != key.$4 ||
        !identical(last.$5, key.$5)) {
      _rowsKey = key;
      _rows = planOrders(
        planId: widget.plan.id,
        encounterActions: widget.encounterActions,
        logs: logs,
        plans: widget.plans,
      ).where((a) => facts.admits(widget.filter, a)).toList()
        ..sort(facts.worklist);
    }
    return _rows!;
  }

  static const _noLogs = <MedicationOrderActionLog>[];

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(permission);

  static const _addOrdersChoice = 'add-orders';

  bool get _isOpen =>
      widget.plan.status == PlanStatus.active || widget.plan.status == PlanStatus.draft;

  /// The plan form, adding to this plan rather than starting another; for
  /// the orders placed outside a plan, the order form.
  void _addOrders() => widget.plan.isOrderList
      ? ClinicalPlanFormView.openOrders(
          context,
          encounterId: widget.plan.encounterId,
          encounter: widget.encounter,
          patient: widget.patient,
        )
      : ClinicalPlanFormView.open(
          context,
          encounterId: widget.plan.encounterId,
          encounter: widget.encounter,
          patient: widget.patient,
          addingTo: widget.plan,
        );

  /// Where this plan may go from its current status. Plans are written by
  /// whoever may create them (plans_update), so that is who may move them.
  /// The orders placed outside a plan are never completed or cancelled:
  /// each is finished on its own (plans_guard_order_list).
  List<PlanStatus> get _planMoves => widget.plan.isOrderList
      ? const []
      : switch (widget.plan.status) {
        PlanStatus.active ||
        PlanStatus.draft => const [PlanStatus.completed, PlanStatus.cancelled],
        PlanStatus.completed || PlanStatus.cancelled => const [PlanStatus.active],
        PlanStatus.revised => const [],
      };

  static String _planMoveLabel(PlanStatus to) => switch (to) {
        PlanStatus.completed => 'Mark plan complete',
        PlanStatus.cancelled => 'Cancel plan',
        _ => 'Reopen plan',
      };

  static IconData _planMoveIcon(PlanStatus to) => switch (to) {
        PlanStatus.completed => LucideIcons.circleCheckBig,
        PlanStatus.cancelled => LucideIcons.ban,
        _ => LucideIcons.rotateCcw,
      };

  Future<void> _changePlanStatus(PlanStatus to) async {
    final plan = widget.plan;
    final db = Get.find<DatabaseService>();

    // A closed plan leaves the Pending view, and its orders go with it, so
    // one is only closed once nothing in it is still open. The encounter's
    // list: the chart waits for every table before it has one, so orders not
    // yet loaded are not taken for none.
    if (to != PlanStatus.active) {
      // A follow-up outlives a finished plan: it stays on the patient until it
      // is done or cancelled itself (guard_plan_close, 20261109100000).
      final open = widget.encounterActions
          .where((a) =>
              a.planId == plan.id &&
              isActionOpen(a) &&
              !(to == PlanStatus.completed && a.actionCategory == ActionCategory.followUp))
          .toList();
      if (open.isNotEmpty) {
        final names = open.take(3).map((a) => a.title).join(', ');
        final more = open.length > 3 ? ' and ${open.length - 3} more' : '';
        AppToast.warning(
          'Plan still has open orders',
          '${open.length == 1 ? '1 order is' : '${open.length} orders are'} '
              'still open: $names$more. Finish or cancel '
              '${open.length == 1 ? 'it' : 'them'} first.',
        );
        return;
      }
    }

    final (title, body, confirm) = switch (to) {
      PlanStatus.completed => (
          'Mark plan complete?',
          'Every order in "${plan.title}" is done or withdrawn. The plan moves '
              'to Completed, and can be reopened.',
          'Mark complete',
        ),
      PlanStatus.cancelled => (
          'Cancel this plan?',
          '"${plan.title}" will show as Cancelled. It can be reopened.',
          'Cancel plan',
        ),
      _ => (
          'Reopen this plan?',
          '"${plan.title}" goes back to Active.',
          'Reopen',
        ),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await db.setClinicalPlanStatus(plan.id, to);
      AppToast.success('Plan updated', '${plan.title} is now ${to.displayName}.');
    } catch (e) {
      AppToast.error('Plan not changed', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final surfaces = AppSurfaces.of(context);
    final plan = widget.plan;
    final progress = planProgress(plan.id, widget.encounterActions);
    final hue = plan.isOrderList ? context.colors.accent : plan.planType.color;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: surfaces.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hue.withValues(alpha: 0.3),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Card Section
          InkWell(
            onTap: _toggle,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: hue.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      plan.isOrderList ? LucideIcons.clipboardPlus : plan.planType.icon,
                      color: hue,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Wraps: in a Row these ran off a phone-width screen.
                        // The orders placed outside a plan have no type or
                        // status of their own to show.
                        if (!plan.isOrderList) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: plan.planType.color.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                plan.planType.displayName,
                                style: TextStyle(
                                  color: plan.planType.color,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: plan.status.color.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                plan.status.displayName,
                                style: TextStyle(
                                  color: plan.status.color,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ],
                        Text(
                          plan.displayTitle,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(height: 4),
                        // Who made the list of orders outside a plan, and
                        // when, says nothing: each order carries its own.
                        if (plan.isOrderList)
                          Text(
                            'Each placed on its own, not as part of a plan',
                            style: context.text.caption,
                          )
                        else
                        Wrap(
                          spacing: 12,
                          runSpacing: 2,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.user, size: 13, color: surfaces.mutedText),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    '${Get.find<AuthController>().getUserName(plan.createdById)}${Get.find<AuthController>().userById(plan.createdById)?.role.displayName != null ? " (${Get.find<AuthController>().userById(plan.createdById)?.role.displayName})" : ""}',
                                    style: TextStyle(fontSize: 12, color: surfaces.mutedText),
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.clock, size: 13, color: surfaces.mutedText),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    DateFormat('MMM d, yyyy • HH:mm').format(plan.createdAt),
                                    style: TextStyle(fontSize: 12, color: surfaces.mutedText),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        // How far it has got, seen without opening it.
                        if (progress.total > 0)
                          Padding(
                            key: Key('plan-progress-${plan.id}'),
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: progress.done / progress.total,
                                      minHeight: 6,
                                      color: ActionStanding.done.color,
                                      backgroundColor: surfaces.border,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '${progress.done} of ${progress.total} done',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: surfaces.secondaryText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_can(AppPermissions.createClinicalPlan) &&
                      (_isOpen || _planMoves.isNotEmpty))
                    PopupMenuButton<Object>(
                      key: Key('plan-menu-${plan.id}'),
                      tooltip: 'Plan',
                      icon: Icon(
                        LucideIcons.ellipsisVertical,
                        size: 20,
                        color: surfaces.mutedText,
                      ),
                      onSelected: (choice) => choice is PlanStatus
                          ? _changePlanStatus(choice)
                          : _addOrders(),
                      itemBuilder: (_) => [
                        // More orders into this plan, rather than a new plan
                        // for each one. Open plans only: a closed one is
                        // reopened first.
                        if (_isOpen)
                          PopupMenuItem<Object>(
                            key: Key('plan-add-orders-${plan.id}'),
                            value: _addOrdersChoice,
                            child: const Row(
                              children: [
                                Icon(LucideIcons.plus, size: 16),
                                SizedBox(width: 10),
                                Flexible(child: Text('Add orders')),
                              ],
                            ),
                          ),
                        for (final to in _planMoves)
                          PopupMenuItem<Object>(
                            value: to,
                            child: Row(
                              children: [
                                Icon(_planMoveIcon(to), size: 16),
                                const SizedBox(width: 10),
                                Flexible(child: Text(_planMoveLabel(to))),
                              ],
                            ),
                          ),
                      ],
                    ),
                  Icon(
                    _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    color: surfaces.mutedText,
                  ),
                ],
              ),
            ),
          ),

          // Narrative Plan Summary Box
          if (!plan.isOrderList && plan.summary != null && plan.summary!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: surfaces.inset,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: surfaces.border),
                ),
                child: Text(
                  plan.summary!,
                  style: TextStyle(
                    fontSize: 13,
                    fontStyle: FontStyle.italic,
                    color: surfaces.insetText,
                  ),
                ),
              ),
            ),

          // The plan's orders. They show while its medication log loads:
          // only what was done to a medication under the plan waits on it,
          // and it used to hide every order behind a spinner till then.
          if (_open)
            StreamBuilder<List<MedicationOrderActionLog>>(
              stream: _logsStream,
              builder: (context, snapshot) {
                final actions = _rowsFor(snapshot.data ?? _noLogs);
                if (actions.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      widget.filter == ActionFilter.all
                          ? 'No associated actions found for this plan.'
                          : 'No ${widget.filter.label.toLowerCase()} orders '
                              '${plan.isOrderList ? 'here' : 'in this plan'}.',
                      style: TextStyle(color: surfaces.mutedText, fontSize: 12),
                    ),
                  );
                }

                // The card is built only as it scrolls into view, so its
                // rows are a plain column: a shrink-wrapped list inside a
                // scroll view built every row anyway.
                final facts = _facts;
                return Column(
                  children: [
                    const Divider(height: 1),
                    for (final (idx, action) in actions.indexed) ...[
                      if (idx > 0)
                        Divider(height: 1, indent: 56, color: surfaces.divider),
                      OrderRow(
                        action: action,
                        patient: widget.patient,
                        encounter: widget.encounter,
                        labResults: widget.labResults,
                        schedule: widget.schedule,
                        facts: facts.of(action),
                        clock: widget.clock,
                        // A medication's changes are the full row's.
                        showMedicationTrail: !widget.compactOrders,
                        compact: widget.compactOrders,
                      ),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
