import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/theme/app_theme.dart';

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
        title: const Row(
          children: [
            Icon(LucideIcons.shieldAlert, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(child: Text('Rate Outside Prescribed Limits')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: 12),
            const Text(
              'Going outside the prescribed range needs a reason. It is recorded on the order\'s audit trail.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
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
          ElevatedButton(
            key: const Key('titrate-guardrail-confirm'),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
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
    return InkWell(
      onTap: () {
        setState(() {
          _reasonController.text = fullReason;
        });
      },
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

  @override
  Widget build(BuildContext context) {
    final minRate = _minRate;
    final maxRate = _maxRate;
    final currentVal = double.tryParse(_doseOrRateController.text.trim()) ?? 0;
    final isBelowMin = minRate != null && currentVal < minRate;
    final isAboveMax = maxRate != null && currentVal > maxRate;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(LucideIcons.slidersHorizontal, color: AppTheme.action, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quick Titrate: ${widget.order.medicationName}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Active (v${widget.order.version}): ${widget.order.formattedRegimen}',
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

            // Value & Stepper Row
            if (_isContinuous) ...[
              const Text(
                'Infusion Rate',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _doseOrRateController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        isDense: true,
                        border: const OutlineInputBorder(),
                        suffixText: widget.order.schedule.dosingUnit ?? 'mL/hr',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Wrap(
                    spacing: 4,
                    children: [
                      OutlinedButton(
                        onPressed: () => _applyRateDelta(-5),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: const Text('-5'),
                      ),
                      OutlinedButton(
                        onPressed: () => _applyRateDelta(-1),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: const Text('-1'),
                      ),
                      OutlinedButton(
                        onPressed: () => _applyRateDelta(1),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: const Text('+1'),
                      ),
                      OutlinedButton(
                        onPressed: () => _applyRateDelta(5),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: const Text('+5'),
                      ),
                    ],
                  ),
                ],
              ),
              if (isBelowMin || isAboveMax) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.triangleAlert, size: 14, color: Color(0xFFDC2626)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          isBelowMin
                              ? 'Warning: Rate is below the prescribed minimum ($minRate $_dosingUnit)'
                              : 'Warning: Rate exceeds the prescribed maximum ($maxRate $_dosingUnit)',
                          style: const TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ] else ...[
              const Text(
                'Adjust Dose',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _doseOrRateController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        isDense: true,
                        border: const OutlineInputBorder(),
                        suffixText: widget.order.unit,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Wrap(
                    spacing: 4,
                    children: [
                      OutlinedButton(
                        onPressed: () => _applyDoseMultiplier(0.5),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: const Text('½x'),
                      ),
                      OutlinedButton(
                        onPressed: () => _applyDoseMultiplier(1.5),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: const Text('+50%'),
                      ),
                      OutlinedButton(
                        onPressed: () => _applyDoseMultiplier(2.0),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: const Text('2x'),
                      ),
                    ],
                  ),
                ],
              ),
            ],

            const SizedBox(height: 14),

            // Fast-Pick Reason Chips
            const Text(
              'Adjustment Reason',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _buildReasonChip('🎯 Titration', 'Dose titrated for clinical response'),
                _buildReasonChip('🫘 Renal Adj.', 'Dose adjusted for renal clearance (eGFR/CrCl)'),
                _buildReasonChip('⚠️ Intolerance', 'Dose reduced due to patient tolerance'),
                _buildReasonChip('🧫 Sensitivity', 'Adjusted per culture sensitivity results'),
              ],
            ),
            const SizedBox(height: 8),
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

            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),

            // Actions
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
