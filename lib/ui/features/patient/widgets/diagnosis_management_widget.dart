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

  /// A closed visit's diagnoses are shown, not changed: no adding, editing
  /// or moving one on (encounter_is_closed).
  final bool readOnly;

  const DiagnosisManagementWidget({
    super.key,
    required this.patientId,
    required this.encounterId,
    this.readOnly = false,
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

  @override
  void didUpdateWidget(DiagnosisManagementWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounterId != widget.encounterId || oldWidget.patientId != widget.patientId) {
      controller.initEncounter(widget.encounterId, widget.patientId);
    }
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
    final colors = context.colors;

    return Obx(() {
      // One controller serves every chart: until it holds this encounter's
      // diagnoses, none are shown rather than another patient's.
      if (controller.diagnosesOf(widget.encounterId) == null) {
        return const AppLoadingState();
      }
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
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSectionHeader(
                  icon: LucideIcons.stethoscope,
                  title: 'Diagnosis & Problem List Module',
                  subtitle:
                      'Longitudinal patient conditions, encounter diagnoses & structured clinical reasoning',
                  tintTitle: false,
                  trailing: widget.readOnly
                      ? null
                      : FilledButton.icon(
                          onPressed: () => _openAddDiagnosisDialog(context),
                          icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                          label: const Text('Add Diagnosis'),
                        ),
                ),
                const SizedBox(height: AppSpacing.lg),

                // Metrics: four across when there is room for them at the
                // user's text size, then two, then one.
                LayoutBuilder(
                  builder: (context, constraints) {
                    final room =
                        constraints.maxWidth / AppDimensions.textFactor(context);
                    final columns = room >= 720 ? 4 : (room >= 360 ? 2 : 1);
                    const gap = AppSpacing.sm;
                    final tileWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    Widget tile(Widget child) =>
                        SizedBox(width: tileWidth, child: child);
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        tile(_buildMetricCard(
                          title: 'Active Diagnoses',
                          count: active.length.toString(),
                          icon: LucideIcons.activity,
                          color: colors.danger,
                        )),
                        tile(_buildMetricCard(
                          title: 'Primary Diagnosis',
                          count: primary?.diagnosisName ?? 'None Logged',
                          icon: LucideIcons.target,
                          color: colors.success,
                        )),
                        tile(_buildMetricCard(
                          title: 'Differential',
                          count: differential.length.toString(),
                          icon: LucideIcons.search,
                          color: AppPalette.violet500,
                        )),
                        tile(_buildMetricCard(
                          title: 'Chronic Problems',
                          count: chronic.length.toString(),
                          icon: LucideIcons.heartPulse,
                          color: AppPalette.sky600,
                        )),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Search & Filter Tabs
          Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (val) => controller.searchQuery.value = val,
                  decoration: InputDecoration(
                    hintText: 'Filter diagnoses by name, ICD-10, symptom...',
                    prefixIcon: const Icon(LucideIcons.search, size: AppDimensions.iconSm),
                    isDense: true,
                    // 38px at 100%; taller, not clipped, as the text grows.
                    constraints: const BoxConstraints(minHeight: 38),
                    prefixIconConstraints: _fieldIconBox(context, 38),
                    contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Category Tabs
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _buildTabChip('active', 'Active (${active.length})', LucideIcons.activity, colors.danger),
              _buildTabChip('differential', 'Differential (${differential.length})', LucideIcons.search, AppPalette.violet500),
              _buildTabChip('chronic', 'Chronic Problems (${chronic.length})', LucideIcons.heartPulse, AppPalette.sky600),
              _buildTabChip('resolved', 'Resolved (${resolved.length})', LucideIcons.checkCircle2, colors.success),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),

          // Diagnosis List Content
          if (controller.isLoading.value)
            const AppLoadingState()
          else if (filtered.isEmpty)
            SizedBox(
              width: double.infinity,
              child: AppEmptyState.card(
                icon: LucideIcons.clipboardList,
                title: 'No ${controller.selectedTab.value} diagnoses found',
                message: widget.readOnly
                    ? null
                    : 'Click "+ Add Diagnosis" to log structured clinical reasoning.',
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.md),
              itemBuilder: (context, index) {
                final diag = filtered[index];
                return _DiagnosisCard(
                  diagnosis: diag,
                  readOnly: widget.readOnly,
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

  /// A count, or the primary diagnosis's name, which is never cut.
  Widget _buildMetricCard({
    required String title,
    required String count,
    required IconData icon,
    required Color color,
  }) {
    return AppStatCard(
      title: title,
      value: count,
      icon: icon,
      color: color,
      padding: AppInsets.cardDense,
    );
  }

  Widget _buildTabChip(String tabKey, String label, IconData icon, Color activeColor) {
    final colors = context.colors;
    final isSelected = controller.selectedTab.value == tabKey;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: AppDimensions.iconXs,
        color: isSelected ? colors.onAccent : activeColor,
      ),
      label: Text(label),
      selected: isSelected,
      color: AppChip.fill(context, selected: activeColor),
      labelStyle: AppTypography.bodySmall.copyWith(
        color: isSelected ? colors.onAccent : colors.textBody,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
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
  final bool readOnly;

  const _DiagnosisCard({
    required this.diagnosis,
    required this.readOnly,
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
    final colors = context.colors;
    final d = widget.diagnosis;
    final dateFormat = DateFormat('MMM dd, yyyy · HH:mm');

    return AppCard(
      borderColor: d.isPrimary ? colors.accent : null,
      padding: const EdgeInsets.all(AppSpacing.mdPlus),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Primary badge, Name, Stage & Status badges, and the menu.
          // The name and badges wrap; the menu keeps its place.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.xsPlus,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (d.isPrimary)
                      AppBadge(label: 'PRIMARY', color: colors.accent),
                    Text(d.diagnosisName, style: context.text.sectionTitle),
                    AppBadge(
                      label: d.stage.displayName,
                      color: d.stage.color,
                      outlined: true,
                    ),
                    AppBadge(
                      label: d.status.displayName,
                      color: d.status.color,
                      outlined: true,
                    ),
                  ],
                ),
              ),
              if (!widget.readOnly)
              PopupMenuButton<String>(
                icon: const Icon(LucideIcons.moreVertical, size: AppDimensions.iconMd),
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
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'Delete Record',
                      style: TextStyle(color: context.colors.dangerStrong),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xsPlus),

          // Metadata: ICD-10, SNOMED and severity, then who and when, pushed
          // to the right while they fit on one line.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              Wrap(
                spacing: AppSpacing.xsPlus,
                runSpacing: AppSpacing.xs,
                children: [
                  if (d.icd10Code != null && d.icd10Code!.isNotEmpty)
                    AppBadge(label: 'ICD-10: ${d.icd10Code}', color: colors.infoStrong),
                  if (d.snomedCode != null && d.snomedCode!.isNotEmpty)
                    AppBadge(label: 'SNOMED: ${d.snomedCode}', color: AppPalette.violet600),
                  AppBadge(
                    label: 'Severity: ${d.severity.displayName}',
                    color: d.severity.color,
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.smPlus,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _metaItem(context, LucideIcons.user, d.diagnosedByName),
                  _metaItem(context, LucideIcons.clock, dateFormat.format(d.createdAt)),
                ],
              ),
            ],
          ),

          // Associated symptoms chips
          if (d.associatedSymptoms.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: d.associatedSymptoms
                  .map((sym) => AppBadge.neutral(context, '• $sym'))
                  .toList(),
            ),
          ],

          // Quick One-Tap Action Buttons Bar
          const SizedBox(height: AppSpacing.smPlus),
          const Divider(height: 1),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              if (!widget.readOnly)
              Wrap(
                spacing: AppSpacing.xsPlus,
                runSpacing: AppSpacing.xs,
                children: [
                  if (d.stage == DiagnosisStage.working || d.stage == DiagnosisStage.differential)
                    _buildActionButton(
                      label: 'Confirm',
                      icon: LucideIcons.checkCheck,
                      color: colors.success,
                      onTap: widget.onConfirm,
                    ),
                  if (d.status != DiagnosisClinicalStatus.resolved)
                    _buildActionButton(
                      label: 'Resolve',
                      icon: LucideIcons.checkCircle,
                      color: colors.accent,
                      onTap: widget.onResolve,
                    ),
                  if (d.stage == DiagnosisStage.differential)
                    _buildActionButton(
                      label: 'Rule Out',
                      icon: LucideIcons.xCircle,
                      color: colors.textMuted,
                      onTap: widget.onRuleOut,
                    ),
                  _buildActionButton(
                    label: 'Link Order',
                    icon: LucideIcons.link,
                    // The link hue (test/action_colour_test.dart).
                    color: const Color(0xFF3B82F6),
                    onTap: widget.onLinkOrder,
                  ),
                ],
              ),
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _expanded ? 'Hide History & Links' : 'View History & Links',
                        style: AppTypography.badge.copyWith(color: colors.accent),
                      ),
                    ),
                    Icon(
                      _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: AppDimensions.iconXs,
                      color: colors.accent,
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Expandable Details (Audit History & Problem Links)
          if (_expanded) ...[
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: AppInset(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (d.notes != null && d.notes!.isNotEmpty) ...[
                      Text(
                        'Notes: ${d.notes}',
                        style: context.text.bodySmall.copyWith(
                          fontStyle: FontStyle.italic,
                          color: colors.textBody,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],

                    // Linked Orders
                    Text(
                      'Linked Activities & Orders:',
                      style: AppTypography.badge.copyWith(color: colors.textBody),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xsPlus,
                      runSpacing: AppSpacing.xs,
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
                          Text('No activities linked yet.', style: context.text.caption),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.smPlus),

                    // Audit Trail Timeline
                    Text(
                      'Audit Trail:',
                      style: AppTypography.badge.copyWith(color: colors.textBody),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Column(
                      children: d.history.map((evt) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.gitCommit,
                                size: AppDimensions.iconXs,
                                color: colors.textMuted,
                              ),
                              const SizedBox(width: AppSpacing.xsPlus),
                              Expanded(
                                child: Text(
                                  '${dateFormat.format(evt.timestamp)} - ${Get.find<AuthController>().getUserName(evt.userId, fallback: evt.userName)}: ${evt.action} ${evt.note != null ? "(${evt.note})" : ""}',
                                  style: context.text.caption.copyWith(color: colors.textBody),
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
            ),
          ],
        ],
      ),
    );
  }

  /// Who or when, with its icon.
  Widget _metaItem(BuildContext context, IconData icon, String text) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: AppDimensions.iconXs, color: colors.textMuted),
        const SizedBox(width: AppSpacing.xs),
        Flexible(child: Text(text, style: context.text.caption)),
      ],
    );
  }

  Widget _buildLinkBadge(String text, IconData icon) =>
      AppBadge.neutral(context, text, icon: icon);

  /// A one-tap action in its hue, as a badge that can be pressed.
  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.badgeAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
        child: AppBadge(label: label, icon: icon, color: color, outlined: true),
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
