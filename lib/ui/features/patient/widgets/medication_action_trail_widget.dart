import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../app/theme/app_theme.dart';

/// Renders the provenance and lifecycle history trail for a [MedicationActionOrder]
/// in clinical plans (e.g. when an order is paused/held, resumed, adjusted, or stopped).
class MedicationActionTrailWidget extends StatefulWidget {
  final MedicationActionOrder action;
  final bool compact;

  const MedicationActionTrailWidget({
    super.key,
    required this.action,
    this.compact = false,
  });

  @override
  State<MedicationActionTrailWidget> createState() => _MedicationActionTrailWidgetState();
}

class _MedicationActionTrailWidgetState extends State<MedicationActionTrailWidget> {
  bool _showFullHistory = false;
  Stream<List<MedicationOrderActionLog>>? _actionsStream;
  final Map<String, String> _planTitles = {};

  Future<void> _fetchPlanTitles(List<String> planIds) async {
    if (!Get.isRegistered<DatabaseService>()) return;
    final db = Get.find<DatabaseService>();
    bool updated = false;
    for (final id in planIds) {
      if (!_planTitles.containsKey(id)) {
        final plan = await db.getClinicalPlan(id);
        _planTitles[id] = plan?.title ?? 'Plan';
        updated = true;
      }
    }
    if (updated && mounted) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    final targetOrderId = widget.action.originPlanId != null || widget.action.orderType != 'start'
        ? (widget.action.toMedicationOrder().id.isNotEmpty
            ? widget.action.toMedicationOrder().id
            : widget.action.id)
        : null;

    if (targetOrderId != null && targetOrderId.isNotEmpty) {
      if (Get.isRegistered<DatabaseService>()) {
        _actionsStream = Get.find<DatabaseService>().getMedicationOrderActionsStream(targetOrderId);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final action = widget.action;

    final isStandardNew = action.orderType.toLowerCase() == 'start' && action.originPlanId == null;
    if (isStandardNew && (action.actionReason == null || action.actionReason!.isEmpty)) {
      return const SizedBox.shrink();
    }

    final originDateFormatted = action.originStartedAt != null
        ? DateFormat('dd MMM yyyy, HH:mm').format(action.originStartedAt!)
        : null;
    final originPlan = action.originPlanTitle ?? 'Initial Order';
    final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final originClinician = action.originStartedById != null && action.originStartedById!.isNotEmpty
        ? (authCtrl?.getUserName(action.originStartedById, fallback: action.originStartedBy ?? 'Clinician') ?? (action.originStartedBy ?? 'Clinician'))
        : (action.originStartedBy ?? (action.originStartedById != null ? authCtrl?.getUserName(action.originStartedById) : null));

    final originDetailStr = 'Started ${originDateFormatted != null ? '$originDateFormatted ' : ''}via "$originPlan"${originClinician != null && originClinician.isNotEmpty ? ' by $originClinician' : ''}';

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Origin Info Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                LucideIcons.history,
                size: 13,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                    ),
                    children: [
                      const TextSpan(
                        text: 'Origin: ',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(
                        text: originDetailStr,
                      ),
                    ],
                  ),
                ),
              ),
              if (_actionsStream != null && !widget.compact)
                InkWell(
                  onTap: () => setState(() => _showFullHistory = !_showFullHistory),
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _showFullHistory ? 'Hide Trail' : 'Full Trail',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF6366F1),
                          ),
                        ),
                        Icon(
                          _showFullHistory ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                          size: 12,
                          color: const Color(0xFF6366F1),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),

          // Reason note if present
          if (action.actionReason != null && action.actionReason!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 19),
              child: Text(
                'Action Note: ${action.actionReason}',
                style: TextStyle(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                ),
              ),
            ),

          // Expanded Full History Stream
          if (_showFullHistory && _actionsStream != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 6),
              child: StreamBuilder<List<MedicationOrderActionLog>>(
                stream: _actionsStream,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(6),
                      child: Center(
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    );
                  }

                  final logs = snapshot.data ?? const <MedicationOrderActionLog>[];
                  if (logs.isEmpty) {
                    return const Text(
                      'No prior lifecycle actions logged.',
                      style: TextStyle(fontSize: 10, color: Colors.grey),
                    );
                  }

                  final sortedLogs = List<MedicationOrderActionLog>.from(logs)
                    ..sort((a, b) => a.performedAt.compareTo(b.performedAt));

                  final planIds = sortedLogs.map((l) => l.planId).whereType<String>().toSet().toList();
                  if (planIds.isNotEmpty) {
                    _fetchPlanTitles(planIds);
                  }

                  return Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: sortedLogs.map((log) {
                        final isCurrentAction = (widget.action.actionLogId != null && widget.action.actionLogId == log.id) ||
                            (widget.action.planId.isNotEmpty &&
                             log.planId == widget.action.planId &&
                             log.actionType.name.toLowerCase() == widget.action.orderType.toLowerCase());

                        final performer = authCtrl?.getUserName(log.performedById, fallback: 'Clinician') ?? 'Clinician';
                        final planTitle = log.planId != null ? _planTitles[log.planId] : null;
                        final logDetail = '${DateFormat('dd MMM HH:mm').format(log.performedAt)} • by $performer${planTitle != null ? ' via "$planTitle"' : ''}';

                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 2.5),
                          padding: EdgeInsets.symmetric(
                            horizontal: isCurrentAction ? 6 : 4,
                            vertical: isCurrentAction ? 4 : 2,
                          ),
                          decoration: isCurrentAction
                              ? BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1E3A8A).withValues(alpha: 0.4)
                                      : const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isDark
                                        ? const Color(0xFF3B82F6).withValues(alpha: 0.7)
                                        : const Color(0xFF60A5FA),
                                    width: 1.2,
                                  ),
                                )
                              : null,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildActionBadge(log.actionType),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            logDetail,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: isCurrentAction ? FontWeight.bold : FontWeight.w600,
                                              color: isCurrentAction
                                                  ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8))
                                                  : (isDark ? Colors.grey[300] : Colors.grey[800]),
                                            ),
                                          ),
                                        ),
                                        if (isCurrentAction) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: AppTheme.action,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(LucideIcons.check, size: 9, color: Colors.white),
                                                SizedBox(width: 2),
                                                Text(
                                                  'THIS ACTION',
                                                  style: TextStyle(
                                                    fontSize: 8,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.white,
                                                    letterSpacing: 0.3,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (log.reason != null && log.reason!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 1),
                                        child: Text(
                                          log.reason!,
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildActionBadge(MedicationOrderActionType type) {
    Color bg;
    Color fg;
    switch (type) {
      case MedicationOrderActionType.add:
        bg = const Color(0xFFD1FAE5);
        fg = const Color(0xFF065F46);
        break;
      case MedicationOrderActionType.start:
        bg = const Color(0xFFE0F2FE);
        fg = const Color(0xFF0369A1);
        break;
      case MedicationOrderActionType.hold:
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFF92400E);
        break;
      case MedicationOrderActionType.resume:
        bg = const Color(0xFFDBEAFE);
        fg = const Color(0xFF1E40AF);
        break;
      case MedicationOrderActionType.adjust:
        bg = const Color(0xFFFDE68A);
        fg = const Color(0xFFB45309);
        break;
      case MedicationOrderActionType.stop:
        bg = const Color(0xFFFEE2E2);
        fg = const Color(0xFF991B1B);
        break;
      default:
        bg = const Color(0xFFE2E8F0);
        fg = const Color(0xFF334155);
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        type.displayName,
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: fg),
      ),
    );
  }
}
