import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';

import 'discharge_encounter_dialog.dart';
import 'medication_action_trail_widget.dart';

class ClinicalPlanCard extends StatefulWidget {
  final ClinicalPlan plan;
  final bool initiallyExpanded;
  final VoidCallback? onRefresh;

  const ClinicalPlanCard({
    super.key,
    required this.plan,
    this.initiallyExpanded = true,
    this.onRefresh,
  });

  @override
  State<ClinicalPlanCard> createState() => _ClinicalPlanCardState();
}

class _ClinicalPlanCardState extends State<ClinicalPlanCard> {
  late bool _isExpanded;
  Stream<List<ClinicalAction>>? _actionsStream;
  String? _planId;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initiallyExpanded;
  }

  void _ensureActionsStream() {
    if (_planId != widget.plan.id || _actionsStream == null) {
      _planId = widget.plan.id;
      final db = Get.find<DatabaseService>();
      _actionsStream = db.getActionsForPlanStream(widget.plan.id);
    }
  }

  Future<void> _updateStatus(ClinicalAction action, String nextStatus) async {
    // A disposition order is carried out through the discharge dialog - the
    // one path that runs the bedside checklist, creates the follow-up and
    // records the discharge with it.
    if (action is DispositionActionOrder) {
      final encounter = Get.isRegistered<DashboardController>()
          ? Get.find<DashboardController>().allEncounters
              .firstWhereOrNull((e) => e.id == action.encounterId)
          : null;
      if (encounter == null) {
        AppToast.snackbar(
          'Disposition order',
          "Open the patient's chart to carry this order out.",
        );
        return;
      }
      await DischargeEncounterDialog.show(
        context,
        encounter: encounter,
        patientId: action.patientId,
        pendingDispositionOrder: action,
      );
      if (widget.onRefresh != null) widget.onRefresh!();
      return;
    }
    try {
      final db = Get.find<DatabaseService>();
      await db.updateActionStatus(
        collectionName: action.actionCategory.collectionName,
        actionId: action.id,
        newStatus: nextStatus,
      );
      if (widget.onRefresh != null) widget.onRefresh!();
      AppToast.snackbar(
        'Action Updated',
        '${action.title} marked as ${nextStatus.toUpperCase()}',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: const Color(0xFF10B981),
        colorText: Colors.white,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      AppToast.snackbar('Error', 'Failed to update action status: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureActionsStream();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final plan = widget.plan;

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
                        Row(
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
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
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
                                  fontSize: 11,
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
                        Row(
                          children: [
                            Icon(LucideIcons.user, size: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                            const SizedBox(width: 4),
                            Text(
                              '${Get.find<AuthController>().getUserName(plan.createdById)}${Get.find<AuthController>().userById(plan.createdById)?.role.displayName != null ? " (${Get.find<AuthController>().userById(plan.createdById)?.role.displayName})" : ""}',
                              style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                            ),
                            const SizedBox(width: 12),
                            Icon(LucideIcons.clock, size: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                            const SizedBox(width: 4),
                            Text(
                              DateFormat('MMM d, yyyy • HH:mm').format(plan.createdAt),
                              style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                            ),
                          ],
                        ),
                      ],
                    ),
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
            StreamBuilder<List<ClinicalAction>>(
              stream: _actionsStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }

                final actions = snapshot.data ?? [];
                if (actions.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'No associated actions found for this plan.',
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
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        indent: 56,
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                      ),
                      itemBuilder: (context, idx) {
                        final act = actions[idx];
                        return _buildActionRow(act, isDark);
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

  Widget _buildActionRow(ClinicalAction action, bool isDark) {
    final isMedAction = action is MedicationActionOrder;

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: action.actionCategory.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(action.actionCategory.icon, color: action.actionCategory.color, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          action.actionCategory.displayName.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: action.actionCategory.color,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: action.priority.color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            action.priority.displayName,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: action.priority.color,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      action.title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        decoration: action.isCompleted ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    if (action.description != null && action.description!.isNotEmpty)
                      Text(
                        action.description!,
                        style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                      ),
                  ],
                ),
              ),

              // Status Badge and Lifecycle Quick Actions
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: action.isCompleted
                          ? const Color(0xFF10B981).withValues(alpha: 0.15)
                          : const Color(0xFFF59E0B).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      action.status.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: action.isCompleted ? const Color(0xFF10B981) : const Color(0xFFD97706),
                      ),
                    ),
                  ),
                  if (!isMedAction && action.actionCategory != ActionCategory.medication) ...[
                    const SizedBox(width: 6),
                    _buildLifecycleButton(action),
                  ],
                ],
              ),
            ],
          ),
          if (isMedAction)
            Padding(
              padding: const EdgeInsets.only(left: 44),
              child: MedicationActionTrailWidget(action: action),
            ),
        ],
      ),
    );
  }

  Widget _buildLifecycleButton(ClinicalAction action) {
    if (action.actionCategory == ActionCategory.medication || action is MedicationActionOrder) {
      return const SizedBox.shrink();
    }

    if (action.isCompleted) {
      return const Icon(LucideIcons.circleCheck, color: Color(0xFF10B981), size: 18);
    }

    String nextState = 'completed';
    String label = 'Complete';

    switch (action.actionCategory) {
      case ActionCategory.laboratory:
        if (action.status == 'requested') {
          nextState = 'collected';
          label = 'Collect Sample';
        } else if (action.status == 'collected') {
          nextState = 'processing';
          label = 'Process';
        } else {
          nextState = 'reviewed';
          label = 'Mark Reviewed';
        }
        break;
      case ActionCategory.radiology:
        if (action.status == 'requested') {
          nextState = 'scheduled';
          label = 'Schedule';
        } else {
          nextState = 'completed';
          label = 'Complete';
        }
        break;
      case ActionCategory.medication:
        return const SizedBox.shrink();
      case ActionCategory.procedure:
        nextState = 'performed';
        label = 'Perform';
        break;
      case ActionCategory.bedsideIntervention:
        nextState = 'completed';
        label = 'Mark Completed';
        break;
      case ActionCategory.consultation:
        nextState = 'seen';
        label = 'Mark Seen';
        break;
      case ActionCategory.surgery:
        nextState = 'scheduled';
        label = 'Schedule OR';
        break;
      case ActionCategory.monitoring:
        nextState = 'completed';
        label = 'Done';
        break;
      case ActionCategory.nursingInstruction:
        nextState = 'acknowledged';
        label = 'Acknowledge';
        break;
      case ActionCategory.followUp:
        nextState = 'completed';
        label = 'Complete';
        break;
      case ActionCategory.disposition:
        nextState = 'executed';
        label = 'Execute';
        break;
      case ActionCategory.referral:
        nextState = 'dispatched';
        label = 'Dispatch';
        break;
    }

    return OutlinedButton(
      onPressed: () => _updateStatus(action, nextState),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      child: Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
    );
  }
}
