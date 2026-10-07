import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/theme/app_theme.dart';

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
    return InkWell(
      onTap: () => setState(() => _reasonController.text = fullReason),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.action : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? const Color(0xFF1D4ED8) : const Color(0xFFCBD5E1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.white : const Color(0xFF334155),
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) => Text(
        text,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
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
        return Row(
          children: [
            for (final n in [1, 3, 5, 7, 10])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text('$n doses'),
                  selected: _maxDoseCount == n,
                  onSelected: (_) => setState(() => _maxDoseCount = n),
                ),
              ),
          ],
        );
      case CourseKind.endDate:
        return OutlinedButton.icon(
          icon: const Icon(LucideIcons.calendar, size: 14),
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
        return const Text(
          'Continues until discontinued — nothing to change here.',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        );
      case CourseKind.singleDose:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 560,
        constraints: const BoxConstraints(maxHeight: 640),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(LucideIcons.pencilLine, color: AppTheme.action, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Medication name is shown, never editable — an
                      // adjustment cannot become a different prescription.
                      Text(
                        'Adjust: ${order.medicationName}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Active (v${order.version}): ${order.formattedRegimen}',
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x, size: 18),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Dose & Route
                    _sectionLabel('Dose & Route'),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _doseController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              isDense: true,
                              border: const OutlineInputBorder(),
                              suffixText: order.unit,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _selectedRoute,
                            isExpanded: true,
                            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                            items: _routes
                                .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                                .toList(),
                            onChanged: (val) {
                              if (val != null) setState(() => _selectedRoute = val);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Frequency (only for schedule kinds this dialog supports)
                    if (_supportsFrequencyEdit) ...[
                      _sectionLabel('Frequency'),
                      const SizedBox(height: 6),
                      if (order.schedule.kind == ScheduleKind.fixedInterval)
                        Wrap(
                          spacing: 6,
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
                          spacing: 6,
                          children: [
                            for (final n in [1, 2, 3, 4])
                              ChoiceChip(
                                label: Text('${n}x / day'),
                                selected: _timesPerDay == n,
                                onSelected: (_) => setState(() => _timesPerDay = n),
                              ),
                          ],
                        ),
                      const SizedBox(height: 16),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(LucideIcons.info, size: 14, color: Color(0xFF64748B)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'This order\'s schedule (${order.schedule.kind.displayName}) isn\'t editable here — use the full prescribing form to change its frequency.',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Duration / Course
                    _sectionLabel('Duration'),
                    const SizedBox(height: 6),
                    _buildDurationEditor(),
                    const SizedBox(height: 16),

                    // Reason
                    _sectionLabel('Adjustment Reason *'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _buildReasonChip('🎯 Titration', 'Dose titrated for clinical response'),
                        _buildReasonChip('🫘 Renal Adj.', 'Dose adjusted for renal clearance (eGFR/CrCl)'),
                        _buildReasonChip('💊 IV-to-PO', 'Step-down transition from IV to Oral formulation'),
                        _buildReasonChip('⚠️ Intolerance', 'Dose reduced due to patient tolerance'),
                        _buildReasonChip('🧫 Sensitivity', 'Adjusted per culture sensitivity results'),
                        _buildReasonChip('📉 Weaning', 'Tapering step-down protocol'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _reasonController,
                      decoration: const InputDecoration(
                        isDense: true,
                        border: OutlineInputBorder(),
                        hintText: 'Enter clinical justification...',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(LucideIcons.externalLink, size: 14),
                label: const Text(
                  'Need to switch schedule type entirely? Use the full prescribing form',
                  style: TextStyle(fontSize: 11),
                ),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onUseFullForm();
                },
              ),
            ),
            const SizedBox(height: 4),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.action,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                  icon: const Icon(LucideIcons.checkCheck, size: 16),
                  label: const Text('Stage Adjustment'),
                  onPressed: _stage,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
