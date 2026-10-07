import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../design_system/design_system.dart';

/// Compact adjustment dialog for dose, route, frequency, and duration
/// changes on an already-active order.
///
/// Deliberately has no medication/drug field at all — an adjustment must
/// never silently become a different prescription (see
/// UnifiedMedicationFormDialog's locked Medication Name field in adjust
/// mode, which enforces the same rule there as a backstop).
///
/// Frequency editing is intentionally limited to the common cases —
/// fixed-interval (Q4H/Q6H/...) and evenly-spaced times-per-day — since
/// those cover the vast majority of real adjustments. Anything this dialog
/// doesn't cover (weekly schedules, PRN dosing limits, custom uneven clock
/// times, or switching schedule type entirely) routes to the full
/// prescribing form via [onUseFullForm] instead of trying to cram every
/// schedule variant into a "quick" dialog.
class QuickAdjustMedicationDialog extends StatefulWidget {
  final MedicationOrder order;
  final void Function(
    MedicationOrder newOrder, {
    Map<String, Map<String, String>>? changes,
    String? adjustmentReason,
  }) onStage;
  final VoidCallback onUseFullForm;

  const QuickAdjustMedicationDialog({
    super.key,
    required this.order,
    required this.onStage,
    required this.onUseFullForm,
  });

  @override
  State<QuickAdjustMedicationDialog> createState() => _QuickAdjustMedicationDialogState();
}

class _QuickAdjustMedicationDialogState extends State<QuickAdjustMedicationDialog> {
  static const _commonRoutes = [
    'IV', 'PO', 'IM', 'SC', 'Sublingual', 'Inhalation', 'Topical', 'PR', 'NG',
  ];

  /// The common routes, and the order's own when it is none of them: a route
  /// not on the list was quietly turned into the first on it (IV).
  late final List<String> _routes = [
    ..._commonRoutes,
    if (!_commonRoutes.contains(widget.order.route) && widget.order.route.trim().isNotEmpty) widget.order.route,
  ];
  static const _intervalOptions = [4, 6, 8, 12, 24];
  static const Map<int, List<String>> _timesPerDayPresets = {
    1: ['08:00'],
    2: ['08:00', '20:00'],
    3: ['08:00', '14:00', '20:00'],
    4: ['08:00', '12:00', '16:00', '20:00'],
  };

  late final TextEditingController _doseController;
  late final TextEditingController _durationDaysController;
  late final TextEditingController _reasonController;
  late String _selectedRoute;
  int? _intervalHours;
  int? _timesPerDay;
  int? _maxDoseCount;
  DateTime? _endDate;

  bool get _supportsFrequencyEdit =>
      widget.order.schedule.kind == ScheduleKind.fixedInterval ||
      widget.order.schedule.kind == ScheduleKind.fixedTimes ||
      widget.order.schedule.kind == ScheduleKind.daily;

  @override
  void initState() {
    super.initState();
    final order = widget.order;
    _doseController = TextEditingController(text: order.dose);
    _selectedRoute = order.route;
    _intervalHours = order.schedule.intervalHours;
    _timesPerDay = order.schedule.clockTimes?.length ?? order.schedule.timesPerDay;
    _durationDaysController = TextEditingController(
      text: order.course.durationDays?.toString() ?? '',
    );
    _maxDoseCount = order.course.maxDoseCount;
    _endDate = order.course.endDateTime;
    _reasonController = TextEditingController();
  }

  @override
  void dispose() {
    _doseController.dispose();
    _durationDaysController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _stage() {
    final order = widget.order;
    final newDose = _doseController.text.trim();
    if (newDose.isEmpty) return;
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) return;

    var newSchedule = order.schedule;
    if (_supportsFrequencyEdit) {
      if (order.schedule.kind == ScheduleKind.fixedInterval) {
        newSchedule = newSchedule.copyWith(intervalHours: _intervalHours);
      } else {
        // The order's own clock times stay unless the number a day changed:
        // they were replaced with presets whenever the dialog was saved.
        final timesChanged = _timesPerDay != (order.schedule.clockTimes?.length ?? order.schedule.timesPerDay);
        newSchedule = newSchedule.copyWith(
          timesPerDay: _timesPerDay,
          clockTimes: timesChanged
              ? (_timesPerDayPresets[_timesPerDay] ?? newSchedule.clockTimes)
              : newSchedule.clockTimes,
        );
      }
    }

    var newCourse = order.course;
    switch (order.course.kind) {
      case CourseKind.duration:
        newCourse = MedicationCourse(
          kind: CourseKind.duration,
          durationDays: int.tryParse(_durationDaysController.text.trim()),
        );
        break;
      case CourseKind.doseCount:
        newCourse = MedicationCourse(kind: CourseKind.doseCount, maxDoseCount: _maxDoseCount);
        break;
      case CourseKind.endDate:
        newCourse = MedicationCourse(kind: CourseKind.endDate, endDateTime: _endDate);
        break;
      case CourseKind.untilDiscontinued:
      case CourseKind.singleDose:
        break;
    }

    final newOrder = order.copyWith(
      dose: newDose,
      route: _selectedRoute,
      schedule: newSchedule,
      course: newCourse,
      version: order.version + 1,
      parentOrderId: order.id,
      // From now: not from the first start, which back-filled past doses.
      startAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    widget.onStage(newOrder, adjustmentReason: reason);
    Navigator.of(context).pop();
  }

  Widget _buildReasonChip(String label, String fullReason) {
    final isSelected = _reasonController.text.trim() == fullReason;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => setState(() => _reasonController.text = fullReason),
    );
  }

  Widget _sectionLabel(String text) => Text(
        text,
        style: context.text.label.copyWith(fontWeight: FontWeight.bold, color: context.colors.textSecondary),
      );

  Widget _buildDurationEditor() {
    switch (widget.order.course.kind) {
      case CourseKind.duration:
        return TextFormField(
          controller: _durationDaysController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
            suffixText: 'days',
          ),
        );
      case CourseKind.doseCount:
        return Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xsPlus,
          children: [
            for (final n in [1, 3, 5, 7, 10])
              ChoiceChip(
                label: Text('$n doses'),
                selected: _maxDoseCount == n,
                onSelected: (_) => setState(() => _maxDoseCount = n),
              ),
          ],
        );
      case CourseKind.endDate:
        return OutlinedButton.icon(
          icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconXs),
          label: Text(
            _endDate != null
                ? _endDate!.toLocal().toString().substring(0, 10)
                : 'Select end date',
          ),
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _endDate ?? DateTime.now().add(const Duration(days: 7)),
              firstDate: DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (picked != null) setState(() => _endDate = picked);
          },
        );
      case CourseKind.untilDiscontinued:
        return Text(
          'Continues until discontinued — nothing to change here.',
          style: context.text.helper,
        );
      case CourseKind.singleDose:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final colors = context.colors;

    // Medication name is shown, never editable — an adjustment cannot
    // become a different prescription.
    return AppDialog(
      title: 'Adjust: ${order.medicationName}',
      subtitle: 'Active (v${order.version}): ${order.formattedRegimen}',
      icon: LucideIcons.pencilLine,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          icon: const Icon(LucideIcons.checkCheck, size: AppDimensions.iconSm),
          label: const Text('Stage Adjustment'),
          onPressed: _stage,
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Dose & Route
          _sectionLabel('Dose & Route'),
          const SizedBox(height: AppSpacing.xsPlus),
          LayoutBuilder(
            builder: (context, constraints) {
              final dose = TextFormField(
                controller: _doseController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixText: order.unit,
                ),
              );
              final route = DropdownButtonFormField<String>(
                initialValue: _selectedRoute,
                isExpanded: true,
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                items: _routes
                    .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedRoute = val);
                },
              );
              // Narrow at the user's text size: the route goes under the
              // dose, so neither the dose nor the route name is squeezed.
              if (constraints.maxWidth / AppDimensions.textFactor(context) < 400) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [dose, const SizedBox(height: AppSpacing.sm), route],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 2, child: dose),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: route),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.lg),

          // Frequency (only for schedule kinds this dialog supports)
          if (_supportsFrequencyEdit) ...[
            _sectionLabel('Frequency'),
            const SizedBox(height: AppSpacing.xsPlus),
            if (order.schedule.kind == ScheduleKind.fixedInterval)
              Wrap(
                spacing: AppSpacing.xsPlus,
                runSpacing: AppSpacing.xsPlus,
                children: [
                  for (final hrs in _intervalOptions)
                    ChoiceChip(
                      label: Text('Q${hrs}H'),
                      selected: _intervalHours == hrs,
                      onSelected: (_) => setState(() => _intervalHours = hrs),
                    ),
                ],
              )
            else
              Wrap(
                spacing: AppSpacing.xsPlus,
                runSpacing: AppSpacing.xsPlus,
                children: [
                  for (final n in [1, 2, 3, 4])
                    ChoiceChip(
                      label: Text('${n}x / day'),
                      selected: _timesPerDay == n,
                      onSelected: (_) => setState(() => _timesPerDay = n),
                    ),
                ],
              ),
            const SizedBox(height: AppSpacing.lg),
          ] else ...[
            AppInset(
              padding: const EdgeInsets.all(AppSpacing.smPlus),
              child: Row(
                children: [
                  Icon(LucideIcons.info, size: AppDimensions.iconXs, color: colors.textMuted),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'This order\'s schedule (${order.schedule.kind.displayName}) isn\'t editable here — use the full prescribing form to change its frequency.',
                      style: context.text.caption,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],

          // Duration / Course
          _sectionLabel('Duration'),
          const SizedBox(height: AppSpacing.xsPlus),
          _buildDurationEditor(),
          const SizedBox(height: AppSpacing.lg),

          // Reason
          _sectionLabel('Adjustment Reason *'),
          const SizedBox(height: AppSpacing.xsPlus),
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              _buildReasonChip('🎯 Titration', 'Dose titrated for clinical response'),
              _buildReasonChip('🫘 Renal Adj.', 'Dose adjusted for renal clearance (eGFR/CrCl)'),
              _buildReasonChip('💊 IV-to-PO', 'Step-down transition from IV to Oral formulation'),
              _buildReasonChip('⚠️ Intolerance', 'Dose reduced due to patient tolerance'),
              _buildReasonChip('🧫 Sensitivity', 'Adjusted per culture sensitivity results'),
              _buildReasonChip('📉 Weaning', 'Tapering step-down protocol'),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          TextFormField(
            controller: _reasonController,
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              hintText: 'Enter clinical justification...',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(LucideIcons.externalLink, size: AppDimensions.iconXs),
              label: const Text(
                'Need to switch schedule type entirely? Use the full prescribing form',
                style: AppTypography.caption,
              ),
              onPressed: () {
                Navigator.of(context).pop();
                widget.onUseFullForm();
              },
            ),
          ),
        ],
      ),
    );
  }
}
