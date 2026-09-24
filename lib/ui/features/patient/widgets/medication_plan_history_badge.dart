import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';

/// Shows a small icon button next to medication orders whose audit trail
/// ([MedicationOrderActionLog] entries) spans more than one distinct
/// clinical plan (e.g. prescribed in Admission Plan, held in Ward Round Plan).
///
/// - Hover: displays a tooltip summary of the plan changes.
/// - Click: opens a comprehensive modal dialog detailing the complete plan trail.
class MedicationPlanHistoryBadge extends StatefulWidget {
  final String orderId;

  const MedicationPlanHistoryBadge({super.key, required this.orderId});

  @override
  State<MedicationPlanHistoryBadge> createState() => _MedicationPlanHistoryBadgeState();
}

class _MedicationPlanHistoryBadgeState extends State<MedicationPlanHistoryBadge> {
  final Map<String, String> _planTitles = {};
  Stream<List<MedicationOrderActionLog>>? _actionsStream;

  @override
  void initState() {
    super.initState();
    _initStream();
  }

  @override
  void didUpdateWidget(covariant MedicationPlanHistoryBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId != widget.orderId) {
      _initStream();
    }
  }

  void _initStream() {
    if (Get.isRegistered<DatabaseService>()) {
      _actionsStream = Get.find<DatabaseService>().getMedicationOrderActionsStream(widget.orderId);
    } else {
      _actionsStream = null;
    }
  }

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

  void _showPlanHistoryDialog(
    BuildContext context,
    List<MedicationOrderActionLog> entries,
    String Function(String?) resolvePlanTitle,
  ) {
    final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final medName = entries.firstOrNull?.medicationName ?? 'Medication';

    showDialog(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 520),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Dialog Header
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE9FE),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          LucideIcons.gitBranch,
                          size: 16,
                          color: Color(0xFF6D28D9),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Plan Trail: $medName',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${entries.length} action(s) across clinical plans',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? Colors.grey[400] : Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(LucideIcons.x, size: 18),
                        onPressed: () => Navigator.of(ctx).pop(),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 12),

                  // Timeline List
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (ctx, idx) {
                        final entry = entries[idx];
                        final performer = authCtrl?.getUserName(entry.performedById, fallback: 'Clinician') ?? 'Clinician';
                        final planTitle = resolvePlanTitle(entry.planId);
                        final dateStr = DateFormat('dd MMM yyyy, HH:mm').format(entry.performedAt);

                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  _buildActionBadge(entry.actionType),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'via "$planTitle"',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '$dateStr • by $performer',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                                ),
                              ),
                              if (entry.reason != null && entry.reason!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Reason: ${entry.reason}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic,
                                    color: isDark ? Colors.grey[300] : Colors.grey[700],
                                  ),
                                ),
                              ],
                              if (entry.notes != null && entry.notes!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  'Instructions: ${entry.notes}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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
        bg = const Color(0xFFCCFBF1);
        fg = const Color(0xFF115E59);
        break;
      case MedicationOrderActionType.adjust:
        bg = const Color(0xFFDBEAFE);
        fg = const Color(0xFF1E40AF);
        break;
      case MedicationOrderActionType.stop:
        bg = const Color(0xFFFEE2E2);
        fg = const Color(0xFF991B1B);
        break;
      case MedicationOrderActionType.autoComplete:
        bg = const Color(0xFFF1F5F9);
        fg = const Color(0xFF475569);
        break;
      case MedicationOrderActionType.prnOverride:
        bg = const Color(0xFFF3E8FF);
        fg = const Color(0xFF7E22CE);
        break;
      case MedicationOrderActionType.holdOverride:
        bg = const Color(0xFFFFEDD5);
        fg = const Color(0xFFC2410C);
        break;
      case MedicationOrderActionType.allergyOverride:
        bg = const Color(0xFFFFEDD5);
        fg = const Color(0xFFC2410C);
        break;
      case MedicationOrderActionType.verify:
        bg = const Color(0xFFDCFCE7);
        fg = const Color(0xFF166534);
        break;
      case MedicationOrderActionType.query:
        bg = const Color(0xFFFFE4E6);
        fg = const Color(0xFF9F1239);
        break;
      case MedicationOrderActionType.dispense:
        bg = const Color(0xFFEDE9FE);
        fg = const Color(0xFF5B21B6);
        break;
      case MedicationOrderActionType.dispenseReturn:
        bg = const Color(0xFFE0E7FF);
        fg = const Color(0xFF3730A3);
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        type.displayName.toUpperCase(),
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: fg),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_actionsStream == null) return const SizedBox.shrink();

    return StreamBuilder<List<MedicationOrderActionLog>>(
      stream: _actionsStream,
      builder: (context, snapshot) {
        final entries = snapshot.data ?? const <MedicationOrderActionLog>[];
        final planEntries =
            entries.where((e) => e.planId != null && e.planId!.isNotEmpty).toList()
              ..sort((a, b) => a.performedAt.compareTo(b.performedAt));

        final distinctPlanIds = planEntries.map((e) => e.planId!).toSet().toList();
        if (distinctPlanIds.length < 2) return const SizedBox.shrink();

        _fetchPlanTitles(distinctPlanIds);

        String resolvePlanTitle(String? planId) {
          if (planId == null || planId.isEmpty) return 'Untitled Plan';
          return _planTitles[planId] ?? 'Plan';
        }

        final tooltipLines = planEntries.map((e) {
          final actionName = e.actionType.displayName.toUpperCase();
          final planName = resolvePlanTitle(e.planId);
          final timeStr = DateFormat('dd MMM, HH:mm').format(e.performedAt);
          return '• $actionName via "$planName" ($timeStr)';
        }).join('\n');

        return Tooltip(
          message: 'Plan Trail (${planEntries.length} actions):\n$tooltipLines\n(Click to view details)',
          waitDuration: const Duration(milliseconds: 300),
          child: InkWell(
            onTap: () => _showPlanHistoryDialog(context, planEntries, resolvePlanTitle),
            borderRadius: BorderRadius.circular(4),
            child: Container(
              margin: const EdgeInsets.only(left: 4),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFFEDE9FE),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFF8B5CF6), width: 1),
              ),
              child: const Icon(
                LucideIcons.gitBranch,
                size: 11,
                color: Color(0xFF6D28D9),
              ),
            ),
          ),
        );
      },
    );
  }
}
