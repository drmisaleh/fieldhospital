import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../../../data/models/lab_models.dart';
import '../../../../../design_system/design_system.dart';
import '../../order_history_sheet.dart';
import '../../../../../../data/models/user_profile.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../encounter_detail_shared.dart';

/// The timeline cards for everything that was ordered: the plan that asked
/// for it, the action it became, and the lab and imaging results that came
/// back.
///
/// Each card states what was ordered, who ordered it, and where it has got
/// to, so the timeline can be read without opening anything. They share one
/// shell, [EncounterTimelineCard].

/// The lab request's hue, a category's.
const _labHue = AppPalette.violet500;

/// The imaging request's hue, a category's.
const _imagingHue = AppPalette.sky600;

/// Supporting text on a card: a specimen, an indication, who did it.
TextStyle _meta(BuildContext context) =>
    context.text.bodySmall.copyWith(color: context.colors.textMuted);

/// Where an order has got to, as a pill: done, or still waiting (in
/// [pending], the waiting hue of its kind).
Widget _progressBadge(
  BuildContext context, {
  required bool completed,
  required String label,
  Color? pending,
  IconData? icon,
  bool withdrawn = false,
}) {
  final colors = context.colors;
  // Cancelled before it was done: neither waiting nor done.
  if (withdrawn) {
    return AppBadge(label: 'CANCELLED', color: colors.textMuted, icon: icon, outlined: true);
  }
  return AppBadge(
    label: label,
    color: completed ? colors.success : (pending ?? colors.warning),
    icon: icon,
    outlined: true,
  );
}

Widget buildEncounterPlanTimelineCard(BuildContext context, ClinicalPlan plan) {
  final colors = context.colors;
  final color = plan.planType.color;

  return EncounterTimelineCard(
    icon: plan.planType.icon,
    color: color,
    title: plan.title,
    caps: false,
    borderColor: AppColors.tintBorder(color),
    date: plan.createdAt,
    badges: [
      AppBadge(
        label: plan.status.displayName,
        color: plan.status.color,
        outlined: true,
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Created By: ${Get.find<AuthController>().getUserName(plan.createdById)}${Get.find<AuthController>().userById(plan.createdById)?.role.displayName != null ? " (${Get.find<AuthController>().userById(plan.createdById)?.role.displayName})" : ""}',
          style: context.text.label.copyWith(color: colors.textBody),
        ),
        if (plan.summary != null && plan.summary!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(plan.summary!, style: context.text.body),
        ],
      ],
    ),
  );
}

Widget buildEncounterActionTimelineCard(
  BuildContext context,
  ClinicalAction action,
) {
  final colors = context.colors;
  final color = action.actionCategory.color;

  return EncounterTimelineCard(
    icon: action.actionCategory.icon,
    color: color,
    title: action.title,
    caps: false,
    date: action.createdAt,
    badges: [
      AppBadge(
        label: action.priority.displayName,
        color: action.priority.color,
        outlined: true,
      ),
      // Shows the order's standing and opens its history.
      // It used to flip the order between completed and
      // requested on one tap - no permission check, no
      // confirmation, no consent gate and no error when the
      // server refused. Orders move on Orders & Plan, through
      // the steps each one allows.
      GestureDetector(
        onTap: () => OrderHistorySheet.show(context, action),
        child: _progressBadge(
          context,
          completed: action.isCompleted,
          label: action.status.toUpperCase(),
          icon: action.isCompleted
              ? LucideIcons.checkCircle2
              : LucideIcons.clock,
        ),
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Requested By: ${action.requestedBy}',
          style: context.text.caption.copyWith(
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.xsPlus),
        _buildActionDetailsBody(context, action),
      ],
    ),
  );
}

Widget _buildActionDetailsBody(BuildContext context, ClinicalAction action) {
  final colors = context.colors;
  final meta = _meta(context);

  if (action is LabActionOrder) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (action.tests.isNotEmpty)
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xs,
            children: action.tests.map((t) {
              return Chip(
                label: Text(t, style: AppTypography.caption),
                padding: EdgeInsets.zero,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                color: AppChip.fill(
                  context,
                  unselected: AppColors.tint(AppPalette.sky600),
                ),
                side: BorderSide(
                  color: AppColors.tintBorder(AppPalette.sky600),
                ),
              );
            }).toList(),
          ),
        if (action.specimenSource != null &&
            action.specimenSource!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xsPlus),
          Text('Specimen: ${action.specimenSource}', style: meta),
        ],
        if (action.testResults.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          AppInset(
            bordered: false,
            padding: const EdgeInsets.all(AppSpacing.smPlus),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: action.testResults.entries.map((e) {
                return Wrap(
                  spacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${e.key}:', style: context.text.bodySmall),
                    _labValue(context, action.id, e.key, e.value),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  } else if (action is RadiologyActionOrder) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Modality: ${action.modality} • Body Site: ${action.bodySite}${action.contrast ? " (Contrast)" : ""}',
          style: context.text.label.copyWith(
            fontWeight: FontWeight.bold,
            color: colors.textBody,
          ),
        ),
        if (action.clinicalIndication != null &&
            action.clinicalIndication!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text('Indication: ${action.clinicalIndication}', style: meta),
        ],
        if (action.reportSummary != null &&
            action.reportSummary!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          AppInset(
            bordered: false,
            padding: const EdgeInsets.all(AppSpacing.smPlus),
            child: Text(
              'Report: ${action.reportSummary}',
              style: context.text.bodySmall.copyWith(
                color: colors.textBody,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ],
    );
  } else if (action is SurgeryActionOrder) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Procedure: ${action.procedureName}',
          style: context.text.clinicalValue.copyWith(
            color: colors.dangerStrong,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Surgeon: ${action.operatingSurgeon ?? "Unassigned"} | Urgency: ${action.urgency} | Anesthesia: ${action.anesthesiaType ?? "TBD"}',
          style: meta,
        ),
        if (action.operatingRoomBooking != null)
          Text('Operating Room: ${action.operatingRoomBooking}', style: meta),
      ],
    );
  } else if (action is MedicationActionOrder) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${action.orderType.toUpperCase()}: ${action.medication} ${action.dose} ${action.route} ${action.frequency}',
          style: context.text.clinicalValue.copyWith(
            color: AppPalette.emerald600,
          ),
        ),
        if (action.indication != null && action.indication!.isNotEmpty)
          Text('Indication: ${action.indication}', style: meta),
      ],
    );
  }

  if (action.description != null && action.description!.isNotEmpty) {
    return Text(
      action.description!,
      style: context.text.bodySmall.copyWith(color: colors.textBody),
    );
  }

  return const SizedBox.shrink();
}

/// The tests or scans a request asked for, each a pill in the request's hue.
Widget _requestedItems(List<String> items, Color hue) {
  return Wrap(
    spacing: AppSpacing.xsPlus,
    runSpacing: AppSpacing.xsPlus,
    children: items
        .map((t) => AppBadge(label: t, color: hue, outlined: true))
        .toList(),
  );
}

// --- DETAILED LAB TIMELINE CARD ---
Widget buildEncounterLabTimelineCard(BuildContext context, LabActionOrder lab) {
  final colors = context.colors;
  final meta = _meta(context);

  return EncounterTimelineCard(
    icon: LucideIcons.flaskConical,
    color: _labHue,
    title: 'LABORATORY REQUEST',
    date: lab.timestamp,
    badges: [
      _progressBadge(
        context,
        completed: lab.isCompleted,
        withdrawn: lab.isWithdrawn,
        label: lab.isCompleted ? 'COMPLETED' : 'PENDING LAB',
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Requested Tests Chips
        _requestedItems(lab.tests, _labHue),

        // Detailed Test Results (If available)
        if (lab.testResults.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.mdPlus),
          Text(
            'Laboratory Results:',
            style: context.text.label.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: AppSpacing.xsPlus),
          SizedBox(
            width: double.infinity,
            child: AppInset(
              child: Column(
                children: lab.testResults.entries.map<Widget>((entry) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xxs,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            entry.key,
                            style: context.text.bodySmall.copyWith(
                              fontWeight: FontWeight.w500,
                              color: colors.textBody,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Flexible(
                          child: _labValue(
                            context,
                            lab.id,
                            entry.key,
                            entry.value.toString(),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],

        if (lab.result != null &&
            lab.result!.isNotEmpty &&
            lab.testResults.isEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          buildEncounterTextSection(context, 'Result Summary', lab.result!),
        ],

        if (lab.technicianNotes != null && lab.technicianNotes!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.smPlus),
          Text(
            'Tech Notes: ${lab.technicianNotes}',
            style: meta.copyWith(fontStyle: FontStyle.italic),
          ),
        ],
      ],
    ),
  );
}

// --- DETAILED RADIOLOGY TIMELINE CARD ---
Widget buildEncounterRadiologyTimelineCard(
  BuildContext context,
  RadiologyActionOrder rad,
) {
  final meta = _meta(context);

  return EncounterTimelineCard(
    icon: LucideIcons.fileImage,
    color: _imagingHue,
    title: 'RADIOLOGY IMAGING REQUEST',
    date: rad.timestamp,
    badges: [
      _progressBadge(
        context,
        completed: rad.isCompleted,
        withdrawn: rad.isWithdrawn,
        label: rad.isCompleted ? 'COMPLETED' : 'PENDING SCAN',
        // Imaging that is still to be done is "scheduled", not "attention".
        pending: const Color(0xFF3B82F6),
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Requested Imaging Modalities
        _requestedItems(rad.tests, _imagingHue),

        if (rad.result != null && rad.result!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          buildEncounterTextSection(
            context,
            'Radiologist Report / Findings',
            rad.result!,
          ),
        ],

        if (rad.technicianNotes != null && rad.technicianNotes!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.smPlus),
          Text(
            'Tech Notes: ${rad.technicianNotes}',
            style: meta.copyWith(fontStyle: FontStyle.italic),
          ),
        ],
      ],
    ),
  );
}

/// The encounter's structured lab results, for the timeline's lab cards to
/// flag each value. Provided once above the timeline; a card without it
/// shows values unflagged, never as normal.
class EncounterLabResults extends InheritedWidget {
  final List<LabResult> results;

  const EncounterLabResults({
    super.key,
    required this.results,
    required super.child,
  });

  static List<LabResult> of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<EncounterLabResults>()
          ?.results ??
      const [];

  /// The result reported for [component] on order [actionId], matched by
  /// name or code; null when none is on record.
  static LabResult? find(
    BuildContext context,
    String actionId,
    String component,
  ) {
    final name = component.trim().toLowerCase();
    for (final r in of(context)) {
      if (r.actionId != actionId) continue;
      if (r.componentName.trim().toLowerCase() == name ||
          r.componentCode.trim().toLowerCase() == name) {
        return r;
      }
    }
    return null;
  }

  @override
  bool updateShouldNotify(EncounterLabResults oldWidget) =>
      !identical(results, oldWidget.results);
}

/// One reported value with its flag: in the flag's hue with its label when
/// it is out of range, plain otherwise. Values used to be painted green
/// whatever they were, which read as "normal".
Widget _labValue(
  BuildContext context,
  String actionId,
  String name,
  String value,
) {
  final result = EncounterLabResults.find(context, actionId, name);
  final abnormal = result != null && result.isAbnormal;
  return Wrap(
    spacing: AppSpacing.xs,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        value,
        style: context.text.clinicalValue.copyWith(
          color: abnormal ? result.flag.color : null,
        ),
      ),
      if (abnormal)
        AppBadge(
          label: result.flag.label,
          color: result.flag.color,
          icon: result.isCritical ? LucideIcons.triangleAlert : null,
        ),
    ],
  );
}
