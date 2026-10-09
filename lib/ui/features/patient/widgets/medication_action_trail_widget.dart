import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../design_system/design_system.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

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
  /// The hue that marks the log entry this plan action wrote: the lighter
  /// blue, kept as a meaning hue (test/action_colour_test.dart lists it).
  static const _currentActionHue = Color(0xFF3B82F6);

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
        _actionsStream = LiveFeeds.stream('Order history', () => Get.find<DatabaseService>().getMedicationOrderActionsStream(targetOrderId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The current entry's text: the stronger blue reads on the light tint,
    // the lighter one on the dark.
    final currentActionText = isDark ? colors.info : colors.infoStrong;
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

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xsPlus),
      child: AppInset(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smPlus, vertical: AppSpacing.sm),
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
                  size: AppDimensions.iconXs,
                  color: colors.textMuted,
                ),
                const SizedBox(width: AppSpacing.xsPlus),
                Expanded(
                  // Text.rich, not RichText, so the line grows with the
                  // user's text size.
                  child: Text.rich(
                    TextSpan(
                      style: AppTypography.caption.copyWith(color: colors.textSecondary),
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
                    borderRadius: AppRadius.badgeAll,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _showFullHistory ? 'Hide Trail' : 'Full Trail',
                            style: AppTypography.overline.copyWith(
                              color: colors.accent,
                              letterSpacing: 0,
                            ),
                          ),
                          Icon(
                            _showFullHistory ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                            size: 12,
                            color: colors.accent,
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
                padding: const EdgeInsets.only(top: AppSpacing.xs, left: AppDimensions.iconXs + AppSpacing.xsPlus),
                child: Text(
                  'Action Note: ${action.actionReason}',
                  style: text.caption.copyWith(fontStyle: FontStyle.italic),
                ),
              ),

            // Expanded Full History Stream
            if (_showFullHistory && _actionsStream != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm, left: AppSpacing.xsPlus),
                child: StreamBuilder<List<MedicationOrderActionLog>>(
                  stream: _actionsStream,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                      return const Padding(
                        padding: EdgeInsets.all(AppSpacing.xsPlus),
                        child: Center(
                          child: SizedBox(
                            width: AppDimensions.iconXs,
                            height: AppDimensions.iconXs,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }

                    final logs = snapshot.data ?? const <MedicationOrderActionLog>[];
                    if (logs.isEmpty) {
                      return Text(
                        'No prior lifecycle actions logged.',
                        style: text.caption,
                      );
                    }

                    final sortedLogs = List<MedicationOrderActionLog>.from(logs)
                      ..sort((a, b) => a.performedAt.compareTo(b.performedAt));

                    final planIds = sortedLogs.map((l) => l.planId).whereType<String>().toSet().toList();
                    if (planIds.isNotEmpty) {
                      _fetchPlanTitles(planIds);
                    }

                    return Container(
                      margin: const EdgeInsets.only(top: AppSpacing.xs),
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: AppRadius.badgeAll,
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
                            margin: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                            padding: EdgeInsets.symmetric(
                              horizontal: isCurrentAction ? AppSpacing.xsPlus : AppSpacing.xs,
                              vertical: isCurrentAction ? AppSpacing.xs : AppSpacing.xxs,
                            ),
                            decoration: isCurrentAction
                                ? BoxDecoration(
                                    color: AppColors.tint(_currentActionHue),
                                    borderRadius: AppRadius.badgeAll,
                                    border: Border.all(
                                      color: _currentActionHue.withValues(alpha: 0.7),
                                      width: 1.2,
                                    ),
                                  )
                                : null,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildActionBadge(colors, log.actionType),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // The detail wraps; the THIS ACTION
                                      // marker goes under it when they no
                                      // longer fit side by side.
                                      Wrap(
                                        spacing: AppSpacing.xsPlus,
                                        runSpacing: AppSpacing.xxs,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            logDetail,
                                            style: AppTypography.caption.copyWith(
                                              fontWeight: isCurrentAction ? FontWeight.bold : FontWeight.w600,
                                              color: isCurrentAction ? currentActionText : colors.textBody,
                                            ),
                                          ),
                                          if (isCurrentAction)
                                            Container(
                                              padding: AppInsets.badge,
                                              decoration: BoxDecoration(
                                                color: colors.accent,
                                                borderRadius: AppRadius.badgeAll,
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(LucideIcons.check, size: 10, color: colors.onAccent),
                                                  const SizedBox(width: AppSpacing.xxs),
                                                  Text(
                                                    'THIS ACTION',
                                                    style: AppTypography.overline.copyWith(
                                                      color: colors.onAccent,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (log.reason != null && log.reason!.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(top: AppSpacing.xxs),
                                          child: Text(
                                            log.reason!,
                                            style: text.caption,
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
      ),
    );
  }

  /// The hue of each kind of action; the kinds this trail tells apart.
  static Color _actionHue(AppColors colors, MedicationOrderActionType type) {
    switch (type) {
      case MedicationOrderActionType.add:
        return AppPalette.emerald700;
      case MedicationOrderActionType.start:
        return AppPalette.sky600;
      case MedicationOrderActionType.hold:
        return AppPalette.amber700;
      case MedicationOrderActionType.resume:
        return colors.infoStrong;
      case MedicationOrderActionType.adjust:
        return colors.warningStrong;
      case MedicationOrderActionType.stop:
        return colors.dangerStrong;
      default:
        return colors.textBody;
    }
  }

  Widget _buildActionBadge(AppColors colors, MedicationOrderActionType type) {
    return AppBadge(label: type.displayName, color: _actionHue(colors, type));
  }
}
