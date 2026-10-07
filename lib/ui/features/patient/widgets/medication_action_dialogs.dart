import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/medication_models.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';

/// Modal for STOP action: Select active medication -> Detail preview -> Reason & Clinician input -> Confirm STOP.
class StopMedicationDialog extends StatefulWidget {
  final List<MedicationOrder> activeOrders;
  final String? initialSelectedOrderId;
  final Function(
    MedicationOrder order,
    String clinicianName,
    String? clinicianId,
    String? reason,
  )
  onStopConfirmed;

  const StopMedicationDialog({
    super.key,
    required this.activeOrders,
    this.initialSelectedOrderId,
    required this.onStopConfirmed,
  });

  @override
  State<StopMedicationDialog> createState() => _StopMedicationDialogState();
}

class _StopMedicationDialogState extends State<StopMedicationDialog> {
  final _formKey = GlobalKey<FormState>();
  MedicationOrder? _selectedOrder;
  final _reasonController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // The order the row was opened from, and no other: a fallback to the
    // first on the list put a different drug in front of the clinician.
    _selectedOrder = widget.activeOrders.firstWhereOrNull((o) => o.id == widget.initialSelectedOrderId);
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hue = colors.dangerStrong;
    return AppDialog(
      icon: LucideIcons.octagonAlert,
      color: hue,
      title: 'Stop Medication Order',
      subtitle:
          'Discontinue active medication order and cancel future dose occurrences',
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (widget.activeOrders.isNotEmpty)
          ElevatedButton.icon(
            style: _confirmStyle(context, hue),
            icon: const Icon(LucideIcons.square, size: AppDimensions.iconMd),
            label: const Text('Confirm STOP Order'),
            onPressed: () {
              if (!_formKey.currentState!.validate() || _selectedOrder == null)
                return;
              final authCtrl = Get.isRegistered<AuthController>()
                  ? Get.find<AuthController>()
                  : null;
              final clinicianId = authCtrl?.user.value?.uid;
              final clinicianName = authCtrl?.user.value?.name ?? 'Clinician';
              widget.onStopConfirmed(
                _selectedOrder!,
                clinicianName,
                clinicianId,
                _reasonController.text.trim(),
              );
              Navigator.of(context).pop();
            },
          ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(),
            const SizedBox(height: AppSpacing.md),

            if (widget.activeOrders.isEmpty) ...[
              _emptyMessage(
                context,
                'No active medication orders available to stop.',
              ),
            ] else ...[
              Text(
                'Select Active Medication to Stop *',
                style: context.text.cardTitle,
              ),
              const SizedBox(height: AppSpacing.sm),
              _orderList(
                context,
                maxHeight: 160,
                itemCount: widget.activeOrders.length,
                itemBuilder: (ctx, idx) {
                  final order = widget.activeOrders[idx];
                  return RadioListTile<MedicationOrder>(
                    value: order,
                    groupValue: _selectedOrder,
                    dense: true,
                    activeColor: hue,
                    title: Text(
                      order.medicationName,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${order.dose} ${order.unit} ${order.route} — ${order.frequency}',
                    ),
                    onChanged: (val) {
                      setState(() => _selectedOrder = val);
                    },
                  );
                },
              ),
              const SizedBox(height: AppSpacing.lg),

              // Selected Order Detail Card
              if (_selectedOrder != null) ...[
                _detailCard(
                  context,
                  hue: hue,
                  children: [
                    Text(
                      'Current Order Details: ${_selectedOrder!.formattedRegimen}',
                      style: context.text.bodySmall.copyWith(
                        fontWeight: FontWeight.bold,
                        color: hue,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Started: ${DateFormat('MMM dd, yyyy HH:mm').format(_selectedOrder!.startAt)}',
                      style: context.text.caption.copyWith(
                        color: colors.textBody,
                      ),
                    ),
                    if (_selectedOrder!.instructions != null)
                      Text(
                        'Instructions: ${_selectedOrder!.instructions}',
                        style: context.text.caption,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              TextFormField(
                controller: _reasonController,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Discontinuation reason is required'
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Stop / Discontinuation Reason *',
                  hintText:
                      'e.g. Adverse reaction, Course complete, Treatment goal achieved...',
                  border: OutlineInputBorder(),
                  isDense: true,
                  prefixIcon: Icon(
                    LucideIcons.fileText,
                    size: AppDimensions.iconMd,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Modal for HOLD action: Select active medication -> Hold reason & instructions -> Confirm HOLD.
class HoldMedicationDialog extends StatefulWidget {
  final List<MedicationOrder> activeOrders;
  final String? initialSelectedOrderId;
  final Function(
    MedicationOrder order,
    String clinicianName,
    String? clinicianId,
    String? reason,
    String? instructions,
  )
  onHoldConfirmed;

  const HoldMedicationDialog({
    super.key,
    required this.activeOrders,
    this.initialSelectedOrderId,
    required this.onHoldConfirmed,
  });

  @override
  State<HoldMedicationDialog> createState() => _HoldMedicationDialogState();
}

class _HoldMedicationDialogState extends State<HoldMedicationDialog> {
  final _formKey = GlobalKey<FormState>();
  MedicationOrder? _selectedOrder;
  final _reasonController = TextEditingController();
  final _instructionsController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // The order the row was opened from, and no other: a fallback to the
    // first on the list put a different drug in front of the clinician.
    _selectedOrder = widget.activeOrders.firstWhereOrNull((o) => o.id == widget.initialSelectedOrderId);
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hue = context.colors.warningStrong;
    return AppDialog(
      icon: LucideIcons.pauseCircle,
      color: hue,
      title: 'Hold Medication Order',
      subtitle: 'Pause active medication administration temporarily',
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (widget.activeOrders.isNotEmpty)
          ElevatedButton.icon(
            style: _confirmStyle(context, hue),
            icon: const Icon(LucideIcons.pause, size: AppDimensions.iconMd),
            label: const Text('Confirm HOLD Order'),
            onPressed: () {
              if (!_formKey.currentState!.validate() || _selectedOrder == null)
                return;
              final authCtrl = Get.isRegistered<AuthController>()
                  ? Get.find<AuthController>()
                  : null;
              final clinicianId = authCtrl?.user.value?.uid;
              final clinicianName = authCtrl?.user.value?.name ?? 'Clinician';
              widget.onHoldConfirmed(
                _selectedOrder!,
                clinicianName,
                clinicianId,
                _reasonController.text.trim(),
                _instructionsController.text.trim(),
              );
              Navigator.of(context).pop();
            },
          ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(),
            const SizedBox(height: AppSpacing.md),

            if (widget.activeOrders.isEmpty) ...[
              _emptyMessage(
                context,
                'No active medication orders available to hold.',
              ),
            ] else ...[
              Text(
                'Select Active Medication to Hold *',
                style: context.text.cardTitle,
              ),
              const SizedBox(height: AppSpacing.sm),
              _orderList(
                context,
                maxHeight: 160,
                itemCount: widget.activeOrders.length,
                itemBuilder: (ctx, idx) {
                  final order = widget.activeOrders[idx];
                  return RadioListTile<MedicationOrder>(
                    value: order,
                    groupValue: _selectedOrder,
                    dense: true,
                    activeColor: hue,
                    title: Text(
                      order.medicationName,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${order.dose} ${order.unit} ${order.route} — ${order.frequency}',
                    ),
                    onChanged: (val) {
                      setState(() => _selectedOrder = val);
                    },
                  );
                },
              ),
              const SizedBox(height: AppSpacing.lg),

              TextFormField(
                controller: _reasonController,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Hold reason is required'
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Hold Reason *',
                  hintText:
                      'e.g. NPO for surgery, Elevated creatinine, Pending lab results...',
                  border: OutlineInputBorder(),
                  isDense: true,
                  prefixIcon: Icon(
                    LucideIcons.helpCircle,
                    size: AppDimensions.iconMd,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.field),
              TextFormField(
                controller: _instructionsController,
                decoration: const InputDecoration(
                  labelText: 'Additional Instructions / Hold Until',
                  hintText:
                      'e.g. Hold until post-op clearance or doctor review...',
                  border: OutlineInputBorder(),
                  isDense: true,
                  prefixIcon: Icon(
                    LucideIcons.clock,
                    size: AppDimensions.iconMd,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Modal for RESUME action: Select held medication (showing "Held since...") -> Detail preview -> Confirm RESUME.
class ResumeMedicationDialog extends StatefulWidget {
  final List<MedicationOrder> heldOrders;
  final String? initialSelectedOrderId;
  final Function(
    MedicationOrder order,
    String clinicianName,
    String? clinicianId,
    String? notes,
  )
  onResumeConfirmed;

  const ResumeMedicationDialog({
    super.key,
    required this.heldOrders,
    this.initialSelectedOrderId,
    required this.onResumeConfirmed,
  });

  @override
  State<ResumeMedicationDialog> createState() => _ResumeMedicationDialogState();
}

class _ResumeMedicationDialogState extends State<ResumeMedicationDialog> {
  final _formKey = GlobalKey<FormState>();
  MedicationOrder? _selectedOrder;
  final _notesController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // The order the row was opened from, and no other: a fallback to the
    // first on the list put a different drug in front of the clinician.
    _selectedOrder = widget.heldOrders.firstWhereOrNull((o) => o.id == widget.initialSelectedOrderId);
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hue = colors.successStrong;
    return AppDialog(
      icon: LucideIcons.playCircle,
      color: hue,
      title: 'Resume Medication Order',
      subtitle:
          'Re-activate held medication schedule and restore administration tracking',
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (widget.heldOrders.isNotEmpty)
          ElevatedButton.icon(
            style: _confirmStyle(context, hue),
            icon: const Icon(LucideIcons.play, size: AppDimensions.iconMd),
            label: const Text('Confirm RESUME Order'),
            onPressed: () {
              if (!_formKey.currentState!.validate() || _selectedOrder == null)
                return;
              final authCtrl = Get.isRegistered<AuthController>()
                  ? Get.find<AuthController>()
                  : null;
              final clinicianId = authCtrl?.user.value?.uid;
              final clinicianName = authCtrl?.user.value?.name ?? 'Clinician';
              widget.onResumeConfirmed(
                _selectedOrder!,
                clinicianName,
                clinicianId,
                _notesController.text.trim(),
              );
              Navigator.of(context).pop();
            },
          ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(),
            const SizedBox(height: AppSpacing.md),

            if (widget.heldOrders.isEmpty) ...[
              _emptyMessage(
                context,
                'No held medication orders available to resume.',
              ),
            ] else ...[
              Text(
                'Select Held Medication to Resume *',
                style: context.text.cardTitle,
              ),
              const SizedBox(height: AppSpacing.sm),
              _orderList(
                context,
                maxHeight: 160,
                itemCount: widget.heldOrders.length,
                itemBuilder: (ctx, idx) {
                  final order = widget.heldOrders[idx];
                  return RadioListTile<MedicationOrder>(
                    value: order,
                    groupValue: _selectedOrder,
                    dense: true,
                    activeColor: hue,
                    title: Text(
                      order.medicationName,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${order.dose} ${order.unit} ${order.route} — Held since ${DateFormat('MMM dd, HH:mm').format(order.updatedAt)}',
                    ),
                    onChanged: (val) {
                      setState(() => _selectedOrder = val);
                    },
                  );
                },
              ),
              const SizedBox(height: AppSpacing.lg),

              if (_selectedOrder != null) ...[
                _detailCard(
                  context,
                  hue: hue,
                  children: [
                    Text(
                      'Resuming Regimen: ${_selectedOrder!.formattedRegimen}',
                      style: context.text.bodySmall.copyWith(
                        fontWeight: FontWeight.bold,
                        color: hue,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Original Start: ${DateFormat('MMM dd, yyyy').format(_selectedOrder!.startAt)}',
                      style: context.text.caption.copyWith(
                        color: colors.textBody,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              TextFormField(
                controller: _notesController,
                decoration: const InputDecoration(
                  labelText: 'Resume Notes / Remarks',
                  hintText:
                      'e.g. Post-op recovery satisfactory, resumption approved...',
                  border: OutlineInputBorder(),
                  isDense: true,
                  prefixIcon: Icon(
                    LucideIcons.messageSquare,
                    size: AppDimensions.iconMd,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Selector modal for ADJUST action: Select active medication to launch UnifiedMedicationFormDialog in ADJUST mode.
class SelectMedicationToAdjustDialog extends StatefulWidget {
  final List<MedicationOrder> activeOrders;
  final Function(MedicationOrder selectedOrder) onSelected;

  const SelectMedicationToAdjustDialog({
    super.key,
    required this.activeOrders,
    required this.onSelected,
  });

  @override
  State<SelectMedicationToAdjustDialog> createState() =>
      _SelectMedicationToAdjustDialogState();
}

class _SelectMedicationToAdjustDialogState
    extends State<SelectMedicationToAdjustDialog> {
  MedicationOrder? _selectedOrder;

  @override
  void initState() {
    super.initState();
    // Chosen, not assumed.
  }

  @override
  Widget build(BuildContext context) {
    final hue = context.colors.warningStrong;
    return AppDialog(
      icon: LucideIcons.sliders,
      color: hue,
      title: 'Adjust Active Medication Regimen',
      subtitle: 'Select an active medication to open the adjustment form',
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (widget.activeOrders.isNotEmpty)
          ElevatedButton.icon(
            style: _confirmStyle(context, hue),
            icon: const Icon(
              LucideIcons.arrowRight,
              size: AppDimensions.iconMd,
            ),
            label: const Text('Proceed to Adjustment Form'),
            onPressed: () {
              if (_selectedOrder == null) return;
              final selected = _selectedOrder!;
              Navigator.of(context).pop();
              widget.onSelected(selected);
            },
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          const SizedBox(height: AppSpacing.md),

          if (widget.activeOrders.isEmpty) ...[
            _emptyMessage(
              context,
              'No active medication orders available to adjust.',
            ),
          ] else ...[
            Text('Active Medications *', style: context.text.cardTitle),
            const SizedBox(height: AppSpacing.sm),
            _orderList(
              context,
              maxHeight: 220,
              itemCount: widget.activeOrders.length,
              itemBuilder: (ctx, idx) {
                final order = widget.activeOrders[idx];
                return RadioListTile<MedicationOrder>(
                  value: order,
                  groupValue: _selectedOrder,
                  dense: true,
                  activeColor: hue,
                  title: Text(
                    '${order.medicationName} (v${order.version})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    '${order.dose} ${order.unit} ${order.route} — ${order.frequency}',
                  ),
                  onChanged: (val) {
                    setState(() => _selectedOrder = val);
                  },
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

// The pieces the four medication action dialogs share. Each dialog is an
// [AppDialog]: its body scrolls and its buttons wrap, so a 200% text size on
// a phone neither overflows nor pushes the confirm button off the screen.

/// The confirm button in the dialog's hue.
ButtonStyle _confirmStyle(BuildContext context, Color hue) =>
    ElevatedButton.styleFrom(
      backgroundColor: hue,
      foregroundColor: context.colors.onAccent,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lgPlus,
        vertical: AppSpacing.md,
      ),
    );

/// Shown in place of the list when there is nothing to act on.
Widget _emptyMessage(BuildContext context, String message) => Padding(
  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
  child: Center(
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: context.text.body.copyWith(color: context.colors.textMuted),
    ),
  ),
);

/// The bordered list of orders to pick from. It scrolls inside [maxHeight].
Widget _orderList(
  BuildContext context, {
  required double maxHeight,
  required int itemCount,
  required NullableIndexedWidgetBuilder itemBuilder,
}) => Container(
  constraints: BoxConstraints(maxHeight: maxHeight),
  decoration: BoxDecoration(
    border: Border.all(color: context.colors.borderStrong),
    borderRadius: AppRadius.buttonAll,
  ),
  child: ListView.separated(
    shrinkWrap: true,
    itemCount: itemCount,
    separatorBuilder: (_, _) => const Divider(height: 1),
    itemBuilder: itemBuilder,
  ),
);

/// The chosen order's details, tinted in the dialog's hue.
Widget _detailCard(
  BuildContext context, {
  required Color hue,
  required List<Widget> children,
}) => Container(
  width: double.infinity,
  padding: AppInsets.cardDense,
  decoration: BoxDecoration(
    color: AppColors.tint(hue),
    borderRadius: AppRadius.buttonAll,
    border: Border.all(color: AppColors.tintBorder(hue)),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: children,
  ),
);
