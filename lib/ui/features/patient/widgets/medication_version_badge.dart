import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../design_system/design_system.dart';

/// Shows a compact indicator badge when a medication order has version history:
/// - If a newer version has superseded this order: indicates `v{curr} → v{newer}` with alert styling.
/// - If this active order is an adjusted/titrated version (`version > 1`): indicates `v{curr}` with lineage badge.
///
/// - Hover: Tooltip summary of what changed and when the newer/current version became effective.
/// - Click: Opens a comprehensive visual version lineage and diff comparison modal dialog.
class MedicationVersionBadge extends StatefulWidget {
  final MedicationOrder order;

  const MedicationVersionBadge({
    super.key,
    required this.order,
  });

  @override
  State<MedicationVersionBadge> createState() => _MedicationVersionBadgeState();
}

class _MedicationVersionBadgeState extends State<MedicationVersionBadge> {
  final Map<String, String> _planTitles = {};

  Future<void> _fetchPlanTitles(List<String> planIds) async {
    if (!Get.isRegistered<DatabaseService>()) return;
    final db = Get.find<DatabaseService>();
    bool updated = false;
    for (final id in planIds) {
      if (id.isNotEmpty && !_planTitles.containsKey(id)) {
        final plan = await db.getClinicalPlan(id);
        _planTitles[id] = plan?.title ?? 'Plan';
        updated = true;
      }
    }
    if (updated && mounted) {
      setState(() {});
    }
  }

  void _showVersionHistoryDialog({
    required BuildContext context,
    required List<MedicationOrder> lineage,
    required MedicationOrder? newerActiveOrder,
  }) {
    final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final medCtrl = PatientScope.medicationsOf(context);

    final planIds = lineage.map((o) => o.planId).where((p) => p.isNotEmpty).toSet().toList();
    _fetchPlanTitles(planIds);

    showAppDialog(
      context: context,
      builder: (ctx) {
        final allAdmins = medCtrl.administrations;
        return AppDialog(
          icon: LucideIcons.history,
          maxWidth: AppDimensions.dialogLarge,
          title: 'Version History: ${widget.order.medicationName}',
          subtitle: '${lineage.length} version(s) in prescription lifecycle',
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
          // The lineage list scrolls with the dialog's body.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var idx = 0; idx < lineage.length; idx++) ...[
                if (idx > 0) const SizedBox(height: AppSpacing.md),
                _buildLineageItem(
                  ctx,
                  lineage: lineage,
                  idx: idx,
                  authCtrl: authCtrl,
                  allAdmins: allAdmins,
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildLineageItem(
    BuildContext context, {
    required List<MedicationOrder> lineage,
    required int idx,
    required AuthController? authCtrl,
    required List<MedicationAdministrationRecord> allAdmins,
  }) {
    final colors = context.colors;
    final text = context.text;
    final item = lineage[idx];
    final isThisOrder = item.id == widget.order.id;
    final isCurrentlyActive = item.status == MedicationOrderStatus.active;
    final prevItem = idx > 0 ? lineage[idx - 1] : null;
    final diff = prevItem != null ? prevItem.computeDiff(item) : <String, Map<String, String>>{};
    final planTitle = _planTitles[item.planId] ?? 'Clinical Plan';
    final dateStr = DateFormat('dd MMM yyyy, HH:mm').format(item.startAt);
    final prescriber = item.discontinuedBy ??
        (authCtrl?.getUserName(item.discontinuedById, fallback: 'Clinician') ?? 'Clinician');

    return Container(
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: isCurrentlyActive ? AppColors.tint(colors.success) : colors.inset,
        borderRadius: AppRadius.insetAll,
        border: Border.all(
          color: isCurrentlyActive
              ? colors.success
              : (isThisOrder ? colors.textFaint : colors.border),
          width: isCurrentlyActive ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The version and its standing wrap; the date keeps the right edge
          // and wraps itself rather than pushing the row over at large text.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: AppInsets.badge,
                      decoration: BoxDecoration(
                        color: isCurrentlyActive ? colors.success : colors.borderStrong,
                        borderRadius: AppRadius.badgeAll,
                      ),
                      child: Text(
                        'v${item.version}',
                        style: AppTypography.badge.copyWith(
                          color: isCurrentlyActive ? Colors.white : colors.textPrimary,
                        ),
                      ),
                    ),
                    if (isCurrentlyActive)
                      AppBadge(label: 'ACTIVE CURRENT', color: colors.successStrong)
                    else if (item.status == MedicationOrderStatus.completed ||
                        item.status == MedicationOrderStatus.discontinued)
                      AppBadge.neutral(context, 'SUPERSEDED'),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  dateStr,
                  textAlign: TextAlign.end,
                  style: text.caption,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xsPlus),
          Text(item.formattedRegimen, style: text.clinicalValue),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Prescribed by $prescriber • via "$planTitle"',
            style: text.caption,
          ),

          // What changed diff badges
          if (diff.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: AppRadius.badgeAll,
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Adjustments in this version:', style: text.label),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xsPlus,
                    runSpacing: AppSpacing.xs,
                    children: diff.entries.map((e) {
                      return Container(
                        padding: AppInsets.badge,
                        decoration: BoxDecoration(
                          color: colors.inset,
                          borderRadius: AppRadius.badgeAll,
                          border: Border.all(color: colors.borderStrong),
                        ),
                        // Text.rich, not RichText, so the change grows with
                        // the user's text size.
                        child: Text.rich(
                          TextSpan(
                            style: AppTypography.caption.copyWith(color: colors.textPrimary),
                            children: [
                              TextSpan(text: '${e.key}: ', style: const TextStyle(fontWeight: FontWeight.bold)),
                              TextSpan(
                                text: '${e.value['from']} ',
                                style: TextStyle(
                                  decoration: TextDecoration.lineThrough,
                                  color: colors.dangerStrong,
                                ),
                              ),
                              const TextSpan(text: '→ '),
                              TextSpan(
                                text: '${e.value['to']}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: colors.successStrong,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],

          // Doses Administered in this version
          () {
            final versionAdmins = allAdmins
                .where((m) => m.medicationOrderId == item.id)
                .toList()
              ..sort((a, b) => (a.administeredTime ?? a.createdAt).compareTo(b.administeredTime ?? b.createdAt));
            final givenAdmins = versionAdmins.where((m) => m.status.countsAsAdministered).toList();
            final heldCount = versionAdmins.where((m) => m.status == AdministrationStatus.held).length;
            final refusedCount = versionAdmins.where((m) => m.status == AdministrationStatus.refused).length;
            final hasGiven = givenAdmins.isNotEmpty;

            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: AppSpacing.sm),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smPlus, vertical: AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.fill,
                borderRadius: AppRadius.badgeAll,
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpacing.xsPlus,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        LucideIcons.syringe,
                        size: AppDimensions.iconXs,
                        color: hasGiven ? colors.successStrong : colors.textMuted,
                      ),
                      Text(
                        'Doses Administered (v${item.version}):',
                        style: AppTypography.label.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.textSecondary,
                        ),
                      ),
                      AppBadge(
                        label:
                            '${givenAdmins.length} Given${heldCount > 0 ? " • $heldCount Held" : ""}${refusedCount > 0 ? " • $refusedCount Refused" : ""}',
                        color: hasGiven ? colors.successStrong : colors.textSecondary,
                      ),
                    ],
                  ),
                  if (hasGiven) ...[
                    const SizedBox(height: AppSpacing.xsPlus),
                    Wrap(
                      spacing: AppSpacing.xsPlus,
                      runSpacing: AppSpacing.xs,
                      children: givenAdmins.map((adm) {
                        final t = adm.administeredTime ?? adm.createdAt;
                        final tStr = DateFormat('dd MMM HH:mm').format(t);
                        final doseStr = adm.doseGiven != null && adm.doseGiven!.isNotEmpty
                            ? '${adm.doseGiven} ${adm.administeredDoseUnit ?? item.unit}'
                            : '${item.dose} ${item.unit}';
                        final nurse = authCtrl?.getUserName(adm.administeredById, fallback: 'Nurse') ?? 'Nurse';
                        return Tooltip(
                          message: 'Given at $tStr by $nurse${adm.notes != null && adm.notes!.isNotEmpty ? "\nNotes: ${adm.notes}" : ""}',
                          child: Container(
                            padding: AppInsets.badge,
                            decoration: BoxDecoration(
                              color: AppColors.tint(colors.success),
                              borderRadius: AppRadius.badgeAll,
                              border: Border.all(color: AppColors.tintBorder(colors.success)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.check, size: 12, color: colors.successStrong),
                                const SizedBox(width: AppSpacing.xs),
                                Flexible(
                                  child: Text(
                                    '$tStr ($doseStr)',
                                    style: AppTypography.caption.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: colors.successStrong,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            );
          }(),

          if (item.adjustments != null && item.adjustments!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Reason: ${item.adjustments}',
              style: text.caption.copyWith(
                fontStyle: FontStyle.italic,
                color: colors.accent,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The badge beside the drug's name on the chart: [AppBadge]'s tint and
  /// border, drawn denser, because it shares a narrow fixed row with the
  /// name and the pharmacy's badges (an [AppBadge] there pushed the row
  /// further over).
  static Widget _pill(String label, Color color, IconData icon) => Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
        decoration: BoxDecoration(
          color: AppColors.tint(color, alpha: AppOpacity.tintStrong),
          borderRadius: AppRadius.badgeAll,
          border: Border.all(color: AppColors.tintBorder(color)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 10, color: color),
            const SizedBox(width: AppSpacing.xxs),
            Text(label, style: AppTypography.overline.copyWith(color: color, letterSpacing: 0)),
          ],
        ),
      );

  /// Traces the exact parent-child adjustment lineage for [target] order.
  /// If the medication was prescribed independently multiple times without an adjustment,
  /// each independent prescription remains its own isolated single-version order.
  static List<MedicationOrder> buildAdjustmentLineage({
    required MedicationOrder target,
    required List<MedicationOrder> allOrders,
  }) {
    // The orders by id, built once: the walk up asks for a parent at each
    // step. The first order with an id wins, as a search from the front did.
    final byId = <String, MedicationOrder>{};
    for (final o in allOrders) {
      byId.putIfAbsent(o.id, () => o);
    }

    // 1. Trace upwards to the root ancestor of this adjustment chain
    MedicationOrder root = target;
    final visitedUp = <String>{root.id};
    while (root.parentOrderId != null && root.parentOrderId!.isNotEmpty) {
      final parent = byId[root.parentOrderId];
      if (parent == null || visitedUp.contains(parent.id)) break;
      visitedUp.add(parent.id);
      root = parent;
    }

    // 2. Trace downwards to find all descendant orders connected via parentOrderId
    final family = <String, MedicationOrder>{root.id: root};
    bool added = true;
    while (added) {
      added = false;
      for (final o in allOrders) {
        if (!family.containsKey(o.id) &&
            o.parentOrderId != null &&
            family.containsKey(o.parentOrderId)) {
          family[o.id] = o;
          added = true;
        }
      }
    }

    final lineage = family.values.toList()
      ..sort((a, b) => a.version.compareTo(b.version));

    return lineage;
  }

  @override
  Widget build(BuildContext context) {
    final medCtrl = PatientScope.medicationsOf(context);

    return Obx(() {
      final colors = context.colors;
      final allOrders = medCtrl.orders;

      // Find all related orders strictly in the parent-child adjustment lineage
      final lineage = buildAdjustmentLineage(
        target: widget.order,
        allOrders: allOrders,
      );

      // Check if a newer version exists in this adjustment lineage that is active
      // An infusion is adjusted into onHold by design, so a newer version
      // that is paused still supersedes this one.
      final newerActiveOrder = lineage.firstWhereOrNull(
        (o) =>
            o.version > widget.order.version &&
            (o.status == MedicationOrderStatus.active || o.status == MedicationOrderStatus.onHold),
      );

      final isSupersededByNewer = newerActiveOrder != null;
      final isAdjustedActiveOrder = widget.order.version > 1 && widget.order.status == MedicationOrderStatus.active;
      final isPartOfAdjustment = lineage.length > 1 || widget.order.version > 1 || (widget.order.parentOrderId != null && widget.order.parentOrderId!.isNotEmpty);

      // Only show version badge if this medication order belongs to an adjustment trail
      if (!isPartOfAdjustment || (!isSupersededByNewer && !isAdjustedActiveOrder && lineage.length <= 1)) {
        return const SizedBox.shrink();
      }

      // The given doses per order, counted in one pass rather than once per
      // version.
      final givenByOrder = <String, int>{};
      for (final m in medCtrl.administrations) {
        if (m.status.countsAsAdministered) {
          givenByOrder.update(m.medicationOrderId, (n) => n + 1, ifAbsent: () => 1);
        }
      }

      final dateFmt = DateFormat('dd MMM, HH:mm');
      final dosesPerVersionSummary = lineage.map((o) {
        final count = givenByOrder[o.id] ?? 0;
        return 'v${o.version}: $count dose${count == 1 ? "" : "s"}';
      }).join(' • ');

      // Case A: This order has been superseded by a newer active version
      if (isSupersededByNewer) {
        final tooltipMessage = '⚠️ Newer Version Active: v${newerActiveOrder.version}\n'
            'Regimen: ${newerActiveOrder.formattedRegimen}\n'
            'Effective: ${dateFmt.format(newerActiveOrder.startAt)}\n'
            'Doses Administered: $dosesPerVersionSummary\n'
            '${newerActiveOrder.adjustments != null && newerActiveOrder.adjustments!.isNotEmpty ? "Reason: ${newerActiveOrder.adjustments}\n" : ""}'
            '(Click to view version comparison)';

        return Tooltip(
          message: tooltipMessage,
          waitDuration: const Duration(milliseconds: 250),
          child: Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: InkWell(
              onTap: () => _showVersionHistoryDialog(
                context: context,
                lineage: lineage,
                newerActiveOrder: newerActiveOrder,
              ),
              borderRadius: AppRadius.badgeAll,
              child: _pill(
                'v${widget.order.version}→v${newerActiveOrder.version}',
                // The darker amber: the strong role's shade is under 4:1 as
                // text on its own tint.
                AppPalette.amber700,
                LucideIcons.arrowUpRight,
              ),
            ),
          ),
        );
      }

      // Case B: This is the active order, and it was titrated/adjusted from earlier version(s)
      final tooltipMessage = '✨ Active Regimen (v${widget.order.version})\n'
          'Evolved from v${widget.order.version - 1}\n'
          'Effective: ${dateFmt.format(widget.order.startAt)}\n'
          'Doses Administered: $dosesPerVersionSummary\n'
          '${widget.order.adjustments != null && widget.order.adjustments!.isNotEmpty ? "Reason: ${widget.order.adjustments}\n" : ""}'
          '(Click to view version history)';

      return Tooltip(
        message: tooltipMessage,
        waitDuration: const Duration(milliseconds: 250),
        child: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.xs),
          child: InkWell(
            onTap: () => _showVersionHistoryDialog(
              context: context,
              lineage: lineage,
              newerActiveOrder: null,
            ),
            borderRadius: AppRadius.badgeAll,
            child: _pill(
              'v${widget.order.version}',
              colors.accent,
              LucideIcons.sparkles,
            ),
          ),
        ),
      );
    });
  }
}
