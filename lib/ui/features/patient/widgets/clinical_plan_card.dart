import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/plan_orders.dart';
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
  });

  @override
  State<ClinicalPlanCard> createState() => _ClinicalPlanCardState();
}

class _ClinicalPlanCardState extends State<ClinicalPlanCard> {
  late bool _isExpanded;

  /// What was done to medications under this plan: the one thing the
  /// encounter's lists do not hold. It used to be one of three live queries
  /// per card, the other two repeating what the chart already had.
  Stream<List<MedicationOrderActionLog>>? _logsStream;
  String? _planId;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initiallyExpanded;
  }

  void _ensureLogsStream() {
    if (_planId != widget.plan.id || _logsStream == null) {
      _planId = widget.plan.id;
      _logsStream = Get.find<DatabaseService>()
          .getMedicationOrderActionsForPlanStream(widget.plan.id);
    }
  }

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(permission);

  static const _addOrdersChoice = 'add-orders';

  bool get _isOpen =>
      widget.plan.status == PlanStatus.active || widget.plan.status == PlanStatus.draft;

  /// The plan form, adding to this plan rather than starting another.
  void _addOrders() => ClinicalPlanFormView.open(
        context,
        encounterId: widget.plan.encounterId,
        encounter: widget.encounter,
        patient: widget.patient,
        addingTo: widget.plan,
      );

  /// Where this plan may go from its current status. Plans are written by
  /// whoever may create them (plans_update), so that is who may move them.
  List<PlanStatus> get _planMoves => switch (widget.plan.status) {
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
      final open = widget.encounterActions
          .where((a) => a.planId == plan.id && isActionOpen(a))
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
      await db.updateClinicalPlan(plan.copyWith(status: to));
      AppToast.success('Plan updated', '${plan.title} is now ${to.displayName}.');
    } catch (e) {
      AppToast.error('Plan not changed', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isExpanded) _ensureLogsStream();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final plan = widget.plan;
    final progress = planProgress(plan.id, widget.encounterActions);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: plan.planType.color.withValues(alpha: 0.3),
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
            onTap: () => setState(() => _isExpanded = !_isExpanded),
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: plan.planType.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(plan.planType.icon, color: plan.planType.color, size: 24),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Wraps: in a Row these ran off a phone-width screen.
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
                        Text(
                          plan.title,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 12,
                          runSpacing: 2,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.user, size: 13, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    '${Get.find<AuthController>().getUserName(plan.createdById)}${Get.find<AuthController>().userById(plan.createdById)?.role.displayName != null ? " (${Get.find<AuthController>().userById(plan.createdById)?.role.displayName})" : ""}',
                                    style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.clock, size: 13, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    DateFormat('MMM d, yyyy • HH:mm').format(plan.createdAt),
                                    style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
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
                                      backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '${progress.done} of ${progress.total} done',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? Colors.grey[300] : Colors.grey[700],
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
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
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
                    _isExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                ],
              ),
            ),
          ),

          // Narrative Plan Summary Box
          if (plan.summary != null && plan.summary!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  plan.summary!,
                  style: TextStyle(
                    fontSize: 13,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.grey[300] : const Color(0xFF334155),
                  ),
                ),
              ),
            ),

          // Expandable Action List Stream
          if (_isExpanded)
            StreamBuilder<List<MedicationOrderActionLog>>(
              stream: _logsStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }

                final actions = planOrders(
                  planId: plan.id,
                  encounterActions: widget.encounterActions,
                  logs: snapshot.data ?? const [],
                  plans: widget.plans,
                ).where(widget.filter.admits).toList()
                  ..sort(worklistOrder(widget.labResults));
                if (actions.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      widget.filter == ActionFilter.all
                          ? 'No associated actions found for this plan.'
                          : 'No ${widget.filter.label.toLowerCase()} orders in this plan.',
                      style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 12),
                    ),
                  );
                }

                return Column(
                  children: [
                    const Divider(height: 1),
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: actions.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 56,
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                      ),
                      itemBuilder: (context, idx) {
                        return OrderRow(
                          action: actions[idx],
                          patient: widget.patient,
                          encounter: widget.encounter,
                          labResults: widget.labResults,
                          showMedicationTrail: true,
                        );
                      },
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
