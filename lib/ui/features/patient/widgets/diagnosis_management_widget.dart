import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/diagnosis_controller.dart';
import 'diagnosis_form_dialog.dart';
import 'link_order_to_diagnosis_dialog.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

class DiagnosisManagementWidget extends StatefulWidget {
  final String patientId;
  final String encounterId;

  const DiagnosisManagementWidget({
    super.key,
    required this.patientId,
    required this.encounterId,
  });

  @override
  State<DiagnosisManagementWidget> createState() => _DiagnosisManagementWidgetState();
}

class _DiagnosisManagementWidgetState extends State<DiagnosisManagementWidget> {
  late final DiagnosisController controller;

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<DiagnosisController>()) {
      controller = Get.find<DiagnosisController>();
    } else {
      controller = Get.put(DiagnosisController());
    }
    controller.initEncounter(widget.encounterId, widget.patientId);
  }

  void _openAddDiagnosisDialog(BuildContext context) async {
    final result = await DiagnosisFormDialog.show(
      context,
      patientId: widget.patientId,
      encounterId: widget.encounterId,
    );
    if (result != null) {
      controller.addDiagnosis(result);
    }
  }

  void _openEditDiagnosisDialog(BuildContext context, DiagnosisModel diagnosis) async {
    final result = await DiagnosisFormDialog.show(
      context,
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      existingDiagnosis: diagnosis,
    );
    if (result != null) {
      controller.addDiagnosis(result); // updates doc
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Obx(() {
      final active = controller.activeDiagnoses;
      final differential = controller.differentialDiagnoses;
      final chronic = controller.chronicProblems;
      final resolved = controller.resolvedDiagnoses;
      final filtered = controller.filteredDiagnoses;
      final primary = controller.primaryDiagnosis;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Summary Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  theme.colorScheme.primaryContainer.withValues(alpha: 0.6),
                  theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.2)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.stethoscope, color: theme.colorScheme.primary, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Diagnosis & Problem List Module',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Longitudinal patient conditions, encounter diagnoses & structured clinical reasoning',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () => _openAddDiagnosisDialog(context),
                      icon: const Icon(LucideIcons.plus, size: 16),
                      label: const Text('Add Diagnosis'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Metrics Row
                Row(
                  children: [
                    _buildMetricCard(
                      context,
                      title: 'Active Diagnoses',
                      count: active.length.toString(),
                      icon: LucideIcons.activity,
                      color: const Color(0xFFEF4444),
                    ),
                    const SizedBox(width: 8),
                    _buildMetricCard(
                      context,
                      title: 'Primary Diagnosis',
                      count: primary?.diagnosisName ?? 'None Logged',
                      icon: LucideIcons.target,
                      color: const Color(0xFF10B981),
                      isTextValue: true,
                    ),
                    const SizedBox(width: 8),
                    _buildMetricCard(
                      context,
                      title: 'Differential',
                      count: differential.length.toString(),
                      icon: LucideIcons.search,
                      color: const Color(0xFF8B5CF6),
                    ),
                    const SizedBox(width: 8),
                    _buildMetricCard(
                      context,
                      title: 'Chronic Problems',
                      count: chronic.length.toString(),
                      icon: LucideIcons.heartPulse,
                      color: const Color(0xFF0284C7),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Search & Filter Tabs
          Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (val) => controller.searchQuery.value = val,
                  decoration: InputDecoration(
                    hintText: 'Filter diagnoses by name, ICD-10, symptom...',
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    isDense: true,
                    // 38px at 100%; taller, not clipped, as the text grows.
                    constraints: const BoxConstraints(minHeight: 38),
                    prefixIconConstraints: _fieldIconBox(context, 38),
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Category Tabs
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildTabChip('active', 'Active (${active.length})', LucideIcons.activity, const Color(0xFFEF4444)),
                const SizedBox(width: 8),
                _buildTabChip('differential', 'Differential (${differential.length})', LucideIcons.search, const Color(0xFF8B5CF6)),
                const SizedBox(width: 8),
                _buildTabChip('chronic', 'Chronic Problems (${chronic.length})', LucideIcons.heartPulse, const Color(0xFF0284C7)),
                const SizedBox(width: 8),
                _buildTabChip('resolved', 'Resolved (${resolved.length})', LucideIcons.checkCircle2, const Color(0xFF10B981)),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Diagnosis List Content
          if (controller.isLoading.value)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            )
          else if (filtered.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
              ),
              child: Column(
                children: [
                  Icon(LucideIcons.clipboardList, size: 40, color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
                  const SizedBox(height: 8),
                  Text(
                    'No ${controller.selectedTab.value} diagnoses found',
                    style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Click "+ Add Diagnosis" to log structured clinical reasoning.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8)),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final diag = filtered[index];
                return _DiagnosisCard(
                  diagnosis: diag,
                  onConfirm: () => controller.confirmDiagnosis(diag.id),
                  onResolve: () => controller.resolveDiagnosis(diag.id),
                  onRuleOut: () => controller.ruleOutDiagnosis(diag.id),
                  onEdit: () => _openEditDiagnosisDialog(context, diag),
                  onLinkOrder: () => LinkOrderToDiagnosisDialog.show(context, diag),
                  onConvertToChronic: () => controller.convertToChronicProblem(diag.id),
                  onDelete: () => controller.deleteDiagnosis(diag.id),
                );
              },
            ),
        ],
      );
    });
  }

  Widget _buildMetricCard(
    BuildContext context, {
    required String title,
    required String count,
    required IconData icon,
    required Color color,
    bool isTextValue = false,
  }) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    count,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: isTextValue ? 12 : 16,
                      color: color,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabChip(String tabKey, String label, IconData icon, Color activeColor) {
    final isSelected = controller.selectedTab.value == tabKey;
    return ChoiceChip(
      avatar: Icon(icon, size: 14, color: isSelected ? Colors.white : activeColor),
      label: Text(label),
      selected: isSelected,
      color: AppChip.fill(context, selected: activeColor),
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : Colors.black87,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      onSelected: (selected) {
        if (selected) controller.selectedTab.value = tabKey;
      },
    );
  }
}

class _DiagnosisCard extends StatefulWidget {
  final DiagnosisModel diagnosis;
  final VoidCallback onConfirm;
  final VoidCallback onResolve;
  final VoidCallback onRuleOut;
  final VoidCallback onEdit;
  final VoidCallback onLinkOrder;
  final VoidCallback onConvertToChronic;
  final VoidCallback onDelete;

  const _DiagnosisCard({
    required this.diagnosis,
    required this.onConfirm,
    required this.onResolve,
    required this.onRuleOut,
    required this.onEdit,
    required this.onLinkOrder,
    required this.onConvertToChronic,
    required this.onDelete,
  });

  @override
  State<_DiagnosisCard> createState() => _DiagnosisCardState();
}

class _DiagnosisCardState extends State<_DiagnosisCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = widget.diagnosis;
    final dateFormat = DateFormat('MMM dd, yyyy · HH:mm');

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: d.isPrimary ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
          width: d.isPrimary ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Primary badge, Name, Coding chips & Menu
            Row(
              children: [
                if (d.isPrimary)
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'PRIMARY',
                      style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                  ),
                Expanded(
                  child: Text(
                    d.diagnosisName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                // Stage & Status Badges
                _buildBadge(d.stage.displayName, d.stage.color),
                const SizedBox(width: 6),
                _buildBadge(d.status.displayName, d.status.color),
                const SizedBox(width: 6),
                PopupMenuButton<String>(
                  icon: const Icon(LucideIcons.moreVertical, size: 18),
                  onSelected: (val) {
                    switch (val) {
                      case 'confirm':
                        widget.onConfirm();
                        break;
                      case 'resolve':
                        widget.onResolve();
                        break;
                      case 'rule_out':
                        widget.onRuleOut();
                        break;
                      case 'edit':
                        widget.onEdit();
                        break;
                      case 'link_order':
                        widget.onLinkOrder();
                        break;
                      case 'convert_chronic':
                        widget.onConvertToChronic();
                        break;
                      case 'delete':
                        widget.onDelete();
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(value: 'confirm', child: Text('Confirm Diagnosis')),
                    const PopupMenuItem(value: 'resolve', child: Text('Mark as Resolved')),
                    const PopupMenuItem(value: 'rule_out', child: Text('Rule Out')),
                    const PopupMenuItem(value: 'edit', child: Text('Edit Details')),
                    const PopupMenuItem(value: 'link_order', child: Text('Link Order / Request')),
                    const PopupMenuItem(value: 'convert_chronic', child: Text('Convert to Chronic Problem')),
                    const PopupMenuDivider(),
                    const PopupMenuItem(value: 'delete', child: Text('Delete Record', style: TextStyle(color: Colors.red))),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Metadata row: ICD-10, SNOMED, Clinician, Timestamp
            Row(
              children: [
                if (d.icd10Code != null && d.icd10Code!.isNotEmpty) ...[
                  _buildCodeChip('ICD-10: ${d.icd10Code}', Colors.blue.shade800),
                  const SizedBox(width: 6),
                ],
                if (d.snomedCode != null && d.snomedCode!.isNotEmpty) ...[
                  _buildCodeChip('SNOMED: ${d.snomedCode}', Colors.purple.shade800),
                  const SizedBox(width: 6),
                ],
                _buildCodeChip('Severity: ${d.severity.displayName}', d.severity.color),
                const Spacer(),
                Icon(LucideIcons.user, size: 12, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Text(
                  d.diagnosedByName,
                  style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 10),
                Icon(LucideIcons.clock, size: 12, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Text(
                  dateFormat.format(d.createdAt),
                  style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),

            // Associated symptoms chips
            if (d.associatedSymptoms.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: d.associatedSymptoms.map((sym) {
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceVariant.withOpacity(0.6),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '• $sym',
                      style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                    ),
                  );
                }).toList(),
              ),
            ],

            // Quick One-Tap Action Buttons Bar
            const SizedBox(height: 10),
            const Divider(height: 1),
            const SizedBox(height: 8),
            Row(
              children: [
                if (d.stage == DiagnosisStage.working || d.stage == DiagnosisStage.differential)
                  _buildActionButton(
                    label: 'Confirm',
                    icon: LucideIcons.checkCheck,
                    color: const Color(0xFF10B981),
                    onTap: widget.onConfirm,
                  ),
                if (d.status != DiagnosisClinicalStatus.resolved)
                  _buildActionButton(
                    label: 'Resolve',
                    icon: LucideIcons.checkCircle,
                    color: const Color(0xFF0D9488),
                    onTap: widget.onResolve,
                  ),
                if (d.stage == DiagnosisStage.differential)
                  _buildActionButton(
                    label: 'Rule Out',
                    icon: LucideIcons.xCircle,
                    color: const Color(0xFF64748B),
                    onTap: widget.onRuleOut,
                  ),
                _buildActionButton(
                  label: 'Link Order',
                  icon: LucideIcons.link,
                  color: const Color(0xFF3B82F6),
                  onTap: widget.onLinkOrder,
                ),
                const Spacer(),
                InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Row(
                    children: [
                      Text(
                        _expanded ? 'Hide History & Links' : 'View History & Links',
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.primary, fontWeight: FontWeight.bold),
                      ),
                      Icon(
                        _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 14,
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Expandable Details (Audit History & Problem Links)
            if (_expanded) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceVariant.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (d.notes != null && d.notes!.isNotEmpty) ...[
                      Text('Notes: ${d.notes}', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                      const SizedBox(height: 8),
                    ],

                    // Linked Orders
                    const Text('Linked Activities & Orders:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (d.linkedLabRequestIds.isNotEmpty)
                          _buildLinkBadge('Labs (${d.linkedLabRequestIds.length})', LucideIcons.flaskConical),
                        if (d.linkedRadiologyRequestIds.isNotEmpty)
                          _buildLinkBadge('Radiology (${d.linkedRadiologyRequestIds.length})', LucideIcons.scan),
                        if (d.linkedMedicationOrderIds.isNotEmpty)
                          _buildLinkBadge('Meds (${d.linkedMedicationOrderIds.length})', LucideIcons.pill),
                        if (d.linkedProcedureIds.isNotEmpty)
                          _buildLinkBadge('Procedures (${d.linkedProcedureIds.length})', LucideIcons.syringe),
                        if (d.linkedConsultationIds.isNotEmpty)
                          _buildLinkBadge('Consults (${d.linkedConsultationIds.length})', LucideIcons.users),
                        if (d.linkedLabRequestIds.isEmpty &&
                            d.linkedRadiologyRequestIds.isEmpty &&
                            d.linkedMedicationOrderIds.isEmpty &&
                            d.linkedProcedureIds.isEmpty &&
                            d.linkedConsultationIds.isEmpty)
                          const Text('No activities linked yet.', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Audit Trail Timeline
                    const Text('Audit Trail:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                    const SizedBox(height: 4),
                    Column(
                      children: d.history.map((evt) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              const Icon(LucideIcons.gitCommit, size: 12, color: Colors.grey),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${dateFormat.format(evt.timestamp)} - ${Get.find<AuthController>().getUserName(evt.userId, fallback: evt.userName)}: ${evt.action} ${evt.note != null ? "(${evt.note})" : ""}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildCodeChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildLinkBadge(String text, IconData icon) {
    return Chip(
      avatar: Icon(icon, size: 12),
      label: Text(text, style: const TextStyle(fontSize: 10)),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: color.withOpacity(0.3)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The box a compact field's prefix or suffix icon sits in: the usual
/// density-adjusted width, and exactly [height] tall, so the icon does not
/// force a 40/48px row. The field then keeps its designed height at 100% text
/// and only grows when the text does.
BoxConstraints _fieldIconBox(BuildContext context, double height) =>
    BoxConstraints(
      minWidth: kMinInteractiveDimension +
          Theme.of(context).visualDensity.baseSizeAdjustment.dx,
      minHeight: height,
      maxHeight: height,
    );
