import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';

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
  late String _selectedRoute;

  bool get _isContinuous => widget.order.schedule.kind == ScheduleKind.continuous;

  @override
  void initState() {
    super.initState();
    if (_isContinuous) {
      final rateStr = widget.order.currentInfusionRate ?? widget.order.infusionRate ?? widget.order.schedule.infusionRate ?? '10';
      final match = RegExp(r'^[\d.]+').firstMatch(rateStr);
      _doseOrRateController = TextEditingController(text: match?.group(0) ?? '10');
    } else {
      _doseOrRateController = TextEditingController(text: widget.order.dose);
    }

    _selectedRoute = widget.order.route;
    _reasonController = TextEditingController(text: 'Dose titrated for clinical response');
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

  void _stage() {
    final newVal = _doseOrRateController.text.trim();
    if (newVal.isEmpty) return;

    final reason = _reasonController.text.trim().isNotEmpty
        ? _reasonController.text.trim()
        : 'Titrated regimen';

    final MedicationOrder updatedOrder;
    if (_isContinuous) {
      final unit = widget.order.schedule.dosingUnit ?? 'mL/hr';
      final combinedRate = '$newVal $unit';
      final newSchedule = widget.order.schedule.copyWith(infusionRate: combinedRate);
      final isCurrentlyPaused = widget.order.status == MedicationOrderStatus.onHold ||
          widget.order.currentInfusionStatus == 'paused';
      updatedOrder = widget.order.copyWith(
        schedule: newSchedule,
        version: widget.order.version + 1,
        parentOrderId: widget.order.id,
        status: isCurrentlyPaused ? MedicationOrderStatus.onHold : MedicationOrderStatus.active,
        infusionState: isCurrentlyPaused
            ? MedicationInfusionState(
                status: 'paused',
                pausedAtRate: combinedRate,
                currentRate: null,
                totalVolumeInfusedMl: widget.order.infusionState?.totalVolumeInfusedMl,
              )
            : MedicationInfusionState(
                status: 'running',
                currentRate: combinedRate,
                pausedAtRate: null,
                totalVolumeInfusedMl: widget.order.infusionState?.totalVolumeInfusedMl,
              ),
      );
    } else {
      updatedOrder = widget.order.copyWith(
        dose: newVal,
        route: _selectedRoute,
        version: widget.order.version + 1,
        parentOrderId: widget.order.id,
      );
    }

    widget.onStage(updatedOrder, reason);
    Navigator.of(context).pop();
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
          color: isSelected ? const Color(0xFF2563EB) : const Color(0xFFF1F5F9),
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
    final minRate = double.tryParse(widget.order.schedule.minInfusionRate ?? '');
    final maxRate = double.tryParse(widget.order.schedule.maxInfusionRate ?? '');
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
                  child: const Icon(LucideIcons.slidersHorizontal, color: Color(0xFF2563EB), size: 20),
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
                      Text(
                        isBelowMin ? 'Warning: Rate is below catalog minimum ($minRate)' : 'Warning: Rate exceeds safety limit ($maxRate)',
                        style: const TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.bold),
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
              controller: _reasonController,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
                hintText: 'Enter clinical justification...',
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
                    backgroundColor: const Color(0xFF2563EB),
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
