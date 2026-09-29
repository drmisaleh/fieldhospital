import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/theme/app_theme.dart';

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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final planIds = lineage.map((o) => o.planId).where((p) => p.isNotEmpty).toSet().toList();
    _fetchPlanTitles(planIds);

    showDialog(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580, maxHeight: 620),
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
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          LucideIcons.history,
                          size: 18,
                          color: AppTheme.action,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Version History: ${widget.order.medicationName}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${lineage.length} version(s) in prescription lifecycle',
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

                  // Lineage List
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: lineage.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (ctx, idx) {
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
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isCurrentlyActive
                                ? (isDark ? const Color(0xFF064E3B).withValues(alpha: 0.3) : const Color(0xFFECFDF5))
                                : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isCurrentlyActive
                                  ? const Color(0xFF10B981)
                                  : (isThisOrder ? const Color(0xFF94A3B8) : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))),
                              width: isCurrentlyActive ? 1.5 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isCurrentlyActive
                                          ? const Color(0xFF10B981)
                                          : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'v${item.version}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: isCurrentlyActive ? Colors.white : (isDark ? Colors.grey[200] : const Color(0xFF1E293B)),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (isCurrentlyActive)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFD1FAE5),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'ACTIVE CURRENT',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF065F46),
                                        ),
                                      ),
                                    )
                                  else if (item.status == MedicationOrderStatus.completed || item.status == MedicationOrderStatus.discontinued)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        'SUPERSEDED',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                    ),
                                  const Spacer(),
                                  Text(
                                    dateStr,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                item.formattedRegimen,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Prescribed by $prescriber • via "$planTitle"',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                                ),
                              ),

                              // What changed diff badges
                              if (diff.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Adjustments in this version:',
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: diff.entries.map((e) {
                                          return Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF8FAFC),
                                              borderRadius: BorderRadius.circular(4),
                                              border: Border.all(color: const Color(0xFFCBD5E1)),
                                            ),
                                            child: RichText(
                                              text: TextSpan(
                                                style: const TextStyle(fontSize: 10, color: Color(0xFF1E293B)),
                                                children: [
                                                  TextSpan(text: '${e.key}: ', style: const TextStyle(fontWeight: FontWeight.bold)),
                                                  TextSpan(text: '${e.value['from']} ', style: const TextStyle(decoration: TextDecoration.lineThrough, color: Color(0xFFDC2626))),
                                                  const TextSpan(text: '→ '),
                                                  TextSpan(text: '${e.value['to']}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF059669))),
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
                                final allAdmins = medCtrl.administrations;
                                final versionAdmins = allAdmins
                                    .where((m) => m.medicationOrderId == item.id)
                                    .toList()
                                  ..sort((a, b) => (a.administeredTime ?? a.createdAt).compareTo(b.administeredTime ?? b.createdAt));
                                final givenAdmins = versionAdmins.where((m) => m.status.countsAsAdministered).toList();
                                final heldCount = versionAdmins.where((m) => m.status == AdministrationStatus.held).length;
                                final refusedCount = versionAdmins.where((m) => m.status == AdministrationStatus.refused).length;

                                return Container(
                                  margin: const EdgeInsets.only(top: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            LucideIcons.syringe,
                                            size: 13,
                                            color: givenAdmins.isNotEmpty ? const Color(0xFF059669) : const Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Doses Administered (v${item.version}):',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: isDark ? Colors.grey[300] : const Color(0xFF475569),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                            decoration: BoxDecoration(
                                              color: givenAdmins.isNotEmpty ? const Color(0xFFD1FAE5) : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              '${givenAdmins.length} Given${heldCount > 0 ? " • $heldCount Held" : ""}${refusedCount > 0 ? " • $refusedCount Refused" : ""}',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold,
                                                color: givenAdmins.isNotEmpty ? const Color(0xFF065F46) : (isDark ? Colors.grey[400] : const Color(0xFF475569)),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (givenAdmins.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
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
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: isDark ? const Color(0xFF064E3B).withValues(alpha: 0.5) : Colors.white,
                                                  borderRadius: BorderRadius.circular(4),
                                                  border: Border.all(color: const Color(0xFF86EFAC)),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    const Icon(LucideIcons.check, size: 10, color: Color(0xFF059669)),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      '$tStr ($doseStr)',
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight: FontWeight.w600,
                                                        color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF065F46),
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
                                const SizedBox(height: 4),
                                Text(
                                  'Reason: ${item.adjustments}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic,
                                    color: isDark ? Colors.grey[300] : AppTheme.action,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 14),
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

  /// Traces the exact parent-child adjustment lineage for [target] order.
  /// If the medication was prescribed independently multiple times without an adjustment,
  /// each independent prescription remains its own isolated single-version order.
  static List<MedicationOrder> buildAdjustmentLineage({
    required MedicationOrder target,
    required List<MedicationOrder> allOrders,
  }) {
    // 1. Trace upwards to the root ancestor of this adjustment chain
    MedicationOrder root = target;
    final visitedUp = <String>{root.id};
    while (root.parentOrderId != null && root.parentOrderId!.isNotEmpty) {
      final parent = allOrders.firstWhereOrNull((o) => o.id == root.parentOrderId);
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

      final dateFmt = DateFormat('dd MMM, HH:mm');
      final dosesPerVersionSummary = lineage.map((o) {
        final count = medCtrl.administrations.where((m) => m.medicationOrderId == o.id && m.status.countsAsAdministered).length;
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
          child: InkWell(
            onTap: () => _showVersionHistoryDialog(
              context: context,
              lineage: lineage,
              newerActiveOrder: newerActiveOrder,
            ),
            borderRadius: BorderRadius.circular(4),
            child: Container(
              margin: const EdgeInsets.only(left: 4),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFF59E0B), width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.arrowUpRight,
                    size: 11,
                    color: Color(0xFFB45309),
                  ),
                  const SizedBox(width: 2),
                  Text(
                    'v${widget.order.version}→v${newerActiveOrder.version}',
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ],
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
        child: InkWell(
          onTap: () => _showVersionHistoryDialog(
            context: context,
            lineage: lineage,
            newerActiveOrder: null,
          ),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            margin: const EdgeInsets.only(left: 4),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFF3B82F6), width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  LucideIcons.sparkles,
                  size: 10,
                  color: Color(0xFF1D4ED8),
                ),
                const SizedBox(width: 2),
                Text(
                  'v${widget.order.version}',
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1D4ED8),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}
