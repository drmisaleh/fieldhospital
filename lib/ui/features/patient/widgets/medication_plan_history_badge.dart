import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/medication_models.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/medication_controller.dart';
import '../controllers/patient_session_registry.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../design_system/design_system.dart';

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
  /// The chart's medications, or none outside a chart.
  static MedicationController? _controller(BuildContext context) {
    if (!Get.isRegistered<PatientSessionRegistry>()) return null;
    try {
      return PatientScope.medicationsOf(context);
    } catch (_) {
      return null;
    }
  }

  void _showPlanHistoryDialog(
    BuildContext context,
    List<MedicationOrderActionLog> entries,
    String Function(String?) resolvePlanTitle,
  ) {
    final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final medName = entries.firstOrNull?.medicationName ?? 'Medication';

    showAppDialog(
      context: context,
      builder: (ctx) {
        final colors = ctx.colors;
        final text = ctx.text;
        return AppDialog(
          icon: LucideIcons.gitBranch,
          color: AppPalette.violet600,
          title: 'Plan Trail: $medName',
          subtitle: '${entries.length} action(s) across clinical plans',
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
          // The timeline scrolls with the dialog's body.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var idx = 0; idx < entries.length; idx++) ...[
                if (idx > 0) const SizedBox(height: AppSpacing.smPlus),
                () {
                  final entry = entries[idx];
                  final performer = authCtrl?.getUserName(entry.performedById, fallback: 'Clinician') ?? 'Clinician';
                  final planTitle = resolvePlanTitle(entry.planId);
                  final dateStr = DateFormat('dd MMM yyyy, HH:mm').format(entry.performedAt);

                  return AppInset(
                    padding: const EdgeInsets.all(AppSpacing.smPlus),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildActionBadge(colors, entry.actionType),
                            const SizedBox(width: AppSpacing.sm),
                            // The plan's title wraps rather than ellipsising:
                            // it says which plan did this.
                            Expanded(
                              child: Text(
                                'via "$planTitle"',
                                style: AppTypography.label.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text('$dateStr • by $performer', style: text.caption),
                        if (entry.reason != null && entry.reason!.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Reason: ${entry.reason}',
                            style: text.caption.copyWith(
                              fontStyle: FontStyle.italic,
                              color: colors.textBody,
                            ),
                          ),
                        ],
                        if (entry.notes != null && entry.notes!.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text('Instructions: ${entry.notes}', style: text.caption),
                        ],
                      ],
                    ),
                  );
                }(),
              ],
            ],
          ),
        );
      },
    );
  }

  /// The hue of each kind of action. The hues tell kinds apart and are the
  /// ones the hand-drawn pills used, now taken from the palette and roles.
  static Color _actionHue(AppColors colors, MedicationOrderActionType type) {
    switch (type) {
      case MedicationOrderActionType.add:
        return AppPalette.emerald700;
      case MedicationOrderActionType.start:
        return AppPalette.sky600;
      case MedicationOrderActionType.hold:
        return AppPalette.amber700;
      case MedicationOrderActionType.resume:
        return AppPalette.teal700;
      case MedicationOrderActionType.adjust:
        return colors.infoStrong;
      case MedicationOrderActionType.stop:
        return colors.dangerStrong;
      case MedicationOrderActionType.autoComplete:
        return colors.textSecondary;
      case MedicationOrderActionType.prnOverride:
        return AppPalette.violet600;
      case MedicationOrderActionType.holdOverride:
        return AppPalette.orange600;
      case MedicationOrderActionType.allergyOverride:
        return AppPalette.orange600;
      case MedicationOrderActionType.verify:
        return colors.successStrong;
      case MedicationOrderActionType.query:
        return colors.dangerStrong;
      case MedicationOrderActionType.dispense:
        return AppPalette.violet600;
      case MedicationOrderActionType.dispenseReturn:
        return AppPalette.indigo500;
    }
  }

  Widget _buildActionBadge(AppColors colors, MedicationOrderActionType type) {
    return AppBadge(
      label: type.displayName.toUpperCase(),
      color: _actionHue(colors, type),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The chart's one query for every row's history (orderActions), and its
    // plan titles, fetched once each - not a query per row, and not a fetch
    // from inside build on every rebuild.
    final ctrl = _controller(context);
    if (ctrl == null) return const SizedBox.shrink();

    return Obx(
      () {
        final entries = ctrl.orderActions[widget.orderId] ?? const <MedicationOrderActionLog>[];
        final planEntries =
            entries.where((e) => e.planId != null && e.planId!.isNotEmpty).toList()
              ..sort((a, b) => a.performedAt.compareTo(b.performedAt));

        final distinctPlanIds = planEntries.map((e) => e.planId!).toSet().toList();
        if (distinctPlanIds.length < 2) return const SizedBox.shrink();

        String resolvePlanTitle(String? planId) {
          if (planId == null || planId.isEmpty) return 'Untitled Plan';
          return ctrl.planTitles[planId] ?? 'Plan';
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
          child: Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: InkWell(
              onTap: () => _showPlanHistoryDialog(context, planEntries, resolvePlanTitle),
              borderRadius: AppRadius.badgeAll,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.xs),
                decoration: BoxDecoration(
                  color: AppColors.tint(AppPalette.violet500, alpha: AppOpacity.tintStrong),
                  borderRadius: AppRadius.badgeAll,
                  border: Border.all(color: AppColors.tintBorder(AppPalette.violet500)),
                ),
                child: const Icon(
                  LucideIcons.gitBranch,
                  size: 12,
                  color: AppPalette.violet600,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
