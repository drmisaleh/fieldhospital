import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../design_system/design_system.dart';

/// Compact, focused dialog optimized for rapid bedside medication titrations and adjustments.
class QuickTitrateMedicationDialog extends StatefulWidget {
  final MedicationOrder order;
  final Function(MedicationOrder newOrder, String reason) onStage;

  const QuickTitrateMedicationDialog({
    super.key,
    required this.order,
    required this.onStage,
  });

  @override
  State<QuickTitrateMedicationDialog> createState() => _QuickTitrateMedicationDialogState();
}

class _QuickTitrateMedicationDialogState extends State<QuickTitrateMedicationDialog> {
  late TextEditingController _doseOrRateController;
  late TextEditingController _reasonController;
  String? _reasonError;
  late String _selectedRoute;

  bool get _isContinuous => widget.order.schedule.kind == ScheduleKind.continuous;

  String get _dosingUnit => widget.order.dosingUnit ?? widget.order.schedule.dosingUnit ?? 'mL/hr';

  /// The number in a guardrail stored as "2000 units/hr". double.tryParse on
  /// the whole string gave null, so the limits never fired here and the 2x
  /// button could take heparin past its maximum without a word.
  static double? _guardrailValue(String? combined) {
    if (combined == null || combined.trim().isEmpty) return null;
    final match = RegExp(r'^[\d.]+').firstMatch(combined.trim());
    return match == null ? null : double.tryParse(match.group(0)!);
  }

  double? get _minRate => _guardrailValue(widget.order.minInfusionRate ?? widget.order.schedule.minInfusionRate);
  double? get _maxRate => _guardrailValue(widget.order.maxInfusionRate ?? widget.order.schedule.maxInfusionRate);

  @override
  void initState() {
    super.initState();
    if (_isContinuous) {
      final rateStr = widget.order.currentInfusionRate ?? widget.order.infusionRate ?? widget.order.schedule.infusionRate ?? '';
      final match = RegExp(r'^[\d.]+').firstMatch(rateStr);
      _doseOrRateController = TextEditingController(text: match?.group(0) ?? '');
    } else {
      _doseOrRateController = TextEditingController(text: widget.order.dose);
    }

    _selectedRoute = widget.order.route;
    // The reason is said, or picked from the chips below; not written in.
    _reasonController = TextEditingController();
  }

  @override
  void dispose() {
    _doseOrRateController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _applyDoseMultiplier(double factor) {
    final current = double.tryParse(_doseOrRateController.text.trim()) ?? 0;
    if (current <= 0) return;
    final updated = current * factor;
    final formatted = updated % 1 == 0 ? updated.toInt().toString() : updated.toStringAsFixed(2);
    setState(() {
      _doseOrRateController.text = formatted;
    });
  }

  void _applyRateDelta(double delta) {
    final current = double.tryParse(_doseOrRateController.text.trim()) ?? 0;
    final updated = (current + delta).clamp(0.01, 9999.0);
    final formatted = updated % 1 == 0 ? updated.toInt().toString() : updated.toStringAsFixed(2);
    setState(() {
      _doseOrRateController.text = formatted;
    });
  }

  Future<void> _stage() async {
    final newVal = _doseOrRateController.text.trim();
    if (newVal.isEmpty) return;

    var reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      setState(() => _reasonError = 'Say why it is titrated.');
      return;
    }

    final MedicationOrder updatedOrder;
    if (_isContinuous) {
      final unit = _dosingUnit;
      final entered = double.tryParse(newVal);
      final belowMin = entered != null && _minRate != null && entered < _minRate!;
      final aboveMax = entered != null && _maxRate != null && entered > _maxRate!;
      if (belowMin || aboveMax) {
        final limitText = belowMin
            ? 'below the prescribed minimum of $_minRate $unit'
            : 'above the prescribed maximum of $_maxRate $unit';
        final override = await _promptGuardrailOverrideReason('Rate $newVal $unit is $limitText.');
        if (!mounted) return;
        if (override == null || override.trim().isEmpty) return;
        reason = 'RATE GUARDRAIL OVERRIDDEN ($limitText): ${override.trim()} • $reason';
      }

      final combinedRate = '$newVal $unit';
      final newSchedule = widget.order.schedule.copyWith(infusionRate: combinedRate);
      final isCurrentlyPaused = widget.order.status == MedicationOrderStatus.onHold ||
          widget.order.currentInfusionStatus == 'paused';
      // The new version keeps the count and the bag; the volume rate is
      // worked out for the new rate, and the server restarts the clock.
      final previous = widget.order.infusionState ?? const MedicationInfusionState();
      updatedOrder = widget.order.copyWith(
        schedule: newSchedule,
        version: widget.order.version + 1,
        parentOrderId: widget.order.id,
        status: isCurrentlyPaused ? MedicationOrderStatus.onHold : MedicationOrderStatus.active,
        infusionState: isCurrentlyPaused
            ? previous.copyWith(
                status: 'paused',
                pausedAtRate: combinedRate,
                currentRate: null,
                rateMlPerHr: null,
              )
            : previous.copyWith(
                status: 'running',
                currentRate: combinedRate,
                pausedAtRate: null,
                rateMlPerHr: MedicationInfusionState.mlPerHour(
                  combinedRate,
                  dose: widget.order.dose,
                  unit: widget.order.unit,
                  carrierFluid: widget.order.carrierFluid,
                  concentration: widget.order.concentration,
                ),
              ),
      );
    } else {
      updatedOrder = widget.order.copyWith(
        dose: newVal,
        route: _selectedRoute,
        version: widget.order.version + 1,
        parentOrderId: widget.order.id,
        // From now: not from the first start, which back-filled past doses.
        startAt: DateTime.now(),
      );
    }

    widget.onStage(updatedOrder, reason);
    Navigator.of(context).pop();
  }

  Future<String?> _promptGuardrailOverrideReason(String message) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: const Key('titrate-guardrail-dialog'),
        scrollable: true,
        title: Row(
          children: [
            Icon(LucideIcons.shieldAlert, color: ctx.colors.dangerStrong),
            const SizedBox(width: AppSpacing.sm),
            const Expanded(child: Text('Rate Outside Prescribed Limits')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Going outside the prescribed range needs a reason. It is recorded on the order\'s audit trail.',
              style: ctx.text.bodySmall.copyWith(color: ctx.colors.textMuted),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('titrate-guardrail-reason'),
              controller: controller,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Override Reason *',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('titrate-guardrail-confirm'),
            style: AppButtonStyles.destructive(ctx),
            onPressed: () {
              if (controller.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(controller.text.trim());
            },
            child: const Text('Override & Stage'),
          ),
        ],
      ),
    );
  }

  Widget _buildReasonChip(String label, String fullReason) {
    final isSelected = _reasonController.text.trim() == fullReason;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) {
        setState(() {
          _reasonController.text = fullReason;
        });
      },
    );
  }

  Widget _sectionLabel(String text) => Text(
        text,
        style: context.text.label.copyWith(fontWeight: FontWeight.bold, color: context.colors.textSecondary),
      );

  /// The value field and its stepper buttons: side by side while they fit,
  /// the buttons wrapping under the field when the dialog is narrow at the
  /// user's text size. The value itself keeps the full width.
  Widget _valueWithSteppers(Widget field, List<Widget> steppers) {
    final buttons = Wrap(spacing: AppSpacing.xs, runSpacing: AppSpacing.xs, children: steppers);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth / AppDimensions.textFactor(context) < 400) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [field, const SizedBox(height: AppSpacing.sm), buttons],
          );
        }
        return Row(
          children: [
            Expanded(child: field),
            const SizedBox(width: AppSpacing.sm),
            buttons,
          ],
        );
      },
    );
  }

  Widget _stepper(String label, VoidCallback onPressed) => OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm)),
        child: Text(label),
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final minRate = _minRate;
    final maxRate = _maxRate;
    final currentVal = double.tryParse(_doseOrRateController.text.trim()) ?? 0;
    final isBelowMin = minRate != null && currentVal < minRate;
    final isAboveMax = maxRate != null && currentVal > maxRate;

    return AppDialog(
      title: 'Quick Titrate: ${widget.order.medicationName}',
      subtitle: 'Active (v${widget.order.version}): ${widget.order.formattedRegimen}',
      icon: LucideIcons.slidersHorizontal,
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
          // Value & Stepper Row
          if (_isContinuous) ...[
            _sectionLabel('Infusion Rate'),
            const SizedBox(height: AppSpacing.xsPlus),
            _valueWithSteppers(
              TextFormField(
                controller: _doseOrRateController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixText: widget.order.schedule.dosingUnit ?? 'mL/hr',
                ),
                onChanged: (_) => setState(() {}),
              ),
              [
                _stepper('-5', () => _applyRateDelta(-5)),
                _stepper('-1', () => _applyRateDelta(-1)),
                _stepper('+1', () => _applyRateDelta(1)),
                _stepper('+5', () => _applyRateDelta(5)),
              ],
            ),
            if (isBelowMin || isAboveMax) ...[
              const SizedBox(height: AppSpacing.xsPlus),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: AppColors.tint(colors.danger),
                  borderRadius: const BorderRadius.all(Radius.circular(AppRadius.xs)),
                  border: Border.all(color: AppColors.tintBorder(colors.danger)),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.triangleAlert, size: AppDimensions.iconXs, color: colors.dangerStrong),
                    const SizedBox(width: AppSpacing.xsPlus),
                    Expanded(
                      child: Text(
                        isBelowMin
                            ? 'Warning: Rate is below the prescribed minimum ($minRate $_dosingUnit)'
                            : 'Warning: Rate exceeds the prescribed maximum ($maxRate $_dosingUnit)',
                        style: context.text.caption.copyWith(color: colors.dangerStrong, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ] else ...[
            _sectionLabel('Adjust Dose'),
            const SizedBox(height: AppSpacing.xsPlus),
            _valueWithSteppers(
              TextFormField(
                controller: _doseOrRateController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixText: widget.order.unit,
                ),
                onChanged: (_) => setState(() {}),
              ),
              [
                _stepper('½x', () => _applyDoseMultiplier(0.5)),
                _stepper('+50%', () => _applyDoseMultiplier(1.5)),
                _stepper('2x', () => _applyDoseMultiplier(2.0)),
              ],
            ),
          ],

          const SizedBox(height: AppSpacing.mdPlus),

          // Fast-Pick Reason Chips
          _sectionLabel('Adjustment Reason'),
          const SizedBox(height: AppSpacing.xsPlus),
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              _buildReasonChip('🎯 Titration', 'Dose titrated for clinical response'),
              _buildReasonChip('🫘 Renal Adj.', 'Dose adjusted for renal clearance (eGFR/CrCl)'),
              _buildReasonChip('⚠️ Intolerance', 'Dose reduced due to patient tolerance'),
              _buildReasonChip('🧫 Sensitivity', 'Adjusted per culture sensitivity results'),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          TextFormField(
            key: const Key('titrate-reason'),
            controller: _reasonController,
            onChanged: (_) {
              if (_reasonError != null) setState(() => _reasonError = null);
            },
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              labelText: 'Reason *',
              hintText: 'Enter clinical justification...',
              errorText: _reasonError,
            ),
          ),
        ],
      ),
    );
  }
}
