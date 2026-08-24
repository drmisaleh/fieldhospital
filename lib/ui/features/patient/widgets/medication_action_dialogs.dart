import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/medication_models.dart';
import '../../auth/controllers/auth_controller.dart';
import 'unified_medication_form_dialog.dart';

/// Modal for STOP action: Select active medication -> Detail preview -> Reason & Clinician input -> Confirm STOP.
class StopMedicationDialog extends StatefulWidget {
  final List<MedicationOrder> activeOrders;
  final String? initialSelectedOrderId;
  final Function(MedicationOrder order, String clinicianName, String? clinicianId, String? reason)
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
  final _clinicianController = TextEditingController(text: 'Dr. Clinician');

  @override
  void initState() {
    super.initState();
    if (widget.activeOrders.isNotEmpty) {
      if (widget.initialSelectedOrderId != null) {
        _selectedOrder = widget.activeOrders.firstWhere(
          (o) => o.id == widget.initialSelectedOrderId,
          orElse: () => widget.activeOrders.first,
        );
      } else {
        _selectedOrder = widget.activeOrders.first;
      }
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _clinicianController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 600,
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFEE2E2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.octagonAlert,
                      color: Color(0xFFDC2626),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Stop Medication Order',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Discontinue active medication order and cancel future dose occurrences',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 12),

              if (widget.activeOrders.isEmpty) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No active medication orders available to stop.',
                      style: TextStyle(fontSize: 14, color: Colors.grey),
                    ),
                  ),
                ),
              ] else ...[
                const Text(
                  'Select Active Medication to Stop *',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 160),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: widget.activeOrders.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, idx) {
                      final order = widget.activeOrders[idx];
                      final isSelected = _selectedOrder?.id == order.id;
                      return RadioListTile<MedicationOrder>(
                        value: order,
                        groupValue: _selectedOrder,
                        dense: true,
                        activeColor: const Color(0xFFDC2626),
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
                ),
                const SizedBox(height: 16),

                // Selected Order Detail Card
                if (_selectedOrder != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.red.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Current Order Details: ${_selectedOrder!.formattedRegimen}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: Color(0xFF991B1B),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Started: ${DateFormat('MMM dd, yyyy HH:mm').format(_selectedOrder!.startAt)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black87,
                          ),
                        ),
                        if (_selectedOrder!.instructions != null)
                          Text(
                            'Instructions: ${_selectedOrder!.instructions}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.black54,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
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
                    prefixIcon: Icon(LucideIcons.fileText, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _clinicianController,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Clinician name required'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Clinician Name *',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(LucideIcons.user, size: 18),
                  ),
                ),
              ],

              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  if (widget.activeOrders.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(LucideIcons.square, size: 18),
                      label: const Text('Confirm STOP Order'),
                      onPressed: () {
                        if (!_formKey.currentState!.validate() ||
                            _selectedOrder == null)
                          return;
                        widget.onStopConfirmed(
                          _selectedOrder!,
                          _clinicianController.text.trim(),
                          Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value?.uid : null,
                          _reasonController.text.trim(),
                        );
                        Navigator.of(context).pop();
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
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
  final _clinicianController = TextEditingController(text: 'Dr. Clinician');

  @override
  void initState() {
    super.initState();
    if (widget.activeOrders.isNotEmpty) {
      if (widget.initialSelectedOrderId != null) {
        _selectedOrder = widget.activeOrders.firstWhere(
          (o) => o.id == widget.initialSelectedOrderId,
          orElse: () => widget.activeOrders.first,
        );
      } else {
        _selectedOrder = widget.activeOrders.first;
      }
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _instructionsController.dispose();
    _clinicianController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 600,
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.pauseCircle,
                      color: Colors.amber.shade800,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Hold Medication Order',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Pause active medication administration temporarily',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 12),

              if (widget.activeOrders.isEmpty) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No active medication orders available to hold.',
                      style: TextStyle(fontSize: 14, color: Colors.grey),
                    ),
                  ),
                ),
              ] else ...[
                const Text(
                  'Select Active Medication to Hold *',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 160),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: widget.activeOrders.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, idx) {
                      final order = widget.activeOrders[idx];
                      final isSelected = _selectedOrder?.id == order.id;
                      return RadioListTile<MedicationOrder>(
                        value: order,
                        groupValue: _selectedOrder,
                        dense: true,
                        activeColor: Colors.amber.shade800,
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
                ),
                const SizedBox(height: 16),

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
                    prefixIcon: Icon(LucideIcons.helpCircle, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _instructionsController,
                  decoration: const InputDecoration(
                    labelText: 'Additional Instructions / Hold Until',
                    hintText:
                        'e.g. Hold until post-op clearance or doctor review...',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(LucideIcons.clock, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _clinicianController,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Clinician name required'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Clinician Name *',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(LucideIcons.user, size: 18),
                  ),
                ),
              ],

              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  if (widget.activeOrders.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber.shade800,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(LucideIcons.pause, size: 18),
                      label: const Text('Confirm HOLD Order'),
                      onPressed: () {
                        if (!_formKey.currentState!.validate() ||
                            _selectedOrder == null)
                          return;
                        widget.onHoldConfirmed(
                          _selectedOrder!,
                          _clinicianController.text.trim(),
                          Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value?.uid : null,
                          _reasonController.text.trim(),
                          _instructionsController.text.trim(),
                        );
                        Navigator.of(context).pop();
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal for RESUME action: Select held medication (showing "Held since...") -> Detail preview -> Confirm RESUME.
class ResumeMedicationDialog extends StatefulWidget {
  final List<MedicationOrder> heldOrders;
  final String? initialSelectedOrderId;
  final Function(MedicationOrder order, String clinicianName, String? clinicianId, String? notes)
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
  final _clinicianController = TextEditingController(text: 'Dr. Clinician');

  @override
  void initState() {
    super.initState();
    if (widget.heldOrders.isNotEmpty) {
      if (widget.initialSelectedOrderId != null) {
        _selectedOrder = widget.heldOrders.firstWhere(
          (o) => o.id == widget.initialSelectedOrderId,
          orElse: () => widget.heldOrders.first,
        );
      } else {
        _selectedOrder = widget.heldOrders.first;
      }
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    _clinicianController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 600,
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: Color(0xFFECFDF5),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.playCircle,
                      color: Color(0xFF059669),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Resume Medication Order',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Re-activate held medication schedule and restore administration tracking',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 12),

              if (widget.heldOrders.isEmpty) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No held medication orders available to resume.',
                      style: TextStyle(fontSize: 14, color: Colors.grey),
                    ),
                  ),
                ),
              ] else ...[
                const Text(
                  'Select Held Medication to Resume *',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 160),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: widget.heldOrders.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, idx) {
                      final order = widget.heldOrders[idx];
                      return RadioListTile<MedicationOrder>(
                        value: order,
                        groupValue: _selectedOrder,
                        dense: true,
                        activeColor: const Color(0xFF059669),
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
                ),
                const SizedBox(height: 16),

                if (_selectedOrder != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Resuming Regimen: ${_selectedOrder!.formattedRegimen}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: Color(0xFF065F46),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Original Start: ${DateFormat('MMM dd, yyyy').format(_selectedOrder!.startAt)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black87,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                TextFormField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    labelText: 'Resume Notes / Remarks',
                    hintText:
                        'e.g. Post-op recovery satisfactory, resumption approved...',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(LucideIcons.messageSquare, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _clinicianController,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Clinician name required'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Clinician Name *',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(LucideIcons.user, size: 18),
                  ),
                ),
              ],

              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  if (widget.heldOrders.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(LucideIcons.play, size: 18),
                      label: const Text('Confirm RESUME Order'),
                      onPressed: () {
                        if (!_formKey.currentState!.validate() ||
                            _selectedOrder == null)
                          return;
                        widget.onResumeConfirmed(
                          _selectedOrder!,
                          _clinicianController.text.trim(),
                          Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value?.uid : null,
                          _notesController.text.trim(),
                        );
                        Navigator.of(context).pop();
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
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
    if (widget.activeOrders.isNotEmpty) {
      _selectedOrder = widget.activeOrders.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 550,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    LucideIcons.sliders,
                    color: Colors.amber.shade800,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Adjust Active Medication Regimen',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Select an active medication to open the adjustment form',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 12),

            if (widget.activeOrders.isEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No active medication orders available to adjust.',
                    style: TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                ),
              ),
            ] else ...[
              const Text(
                'Active Medications *',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.activeOrders.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (ctx, idx) {
                    final order = widget.activeOrders[idx];
                    return RadioListTile<MedicationOrder>(
                      value: order,
                      groupValue: _selectedOrder,
                      dense: true,
                      activeColor: Colors.amber.shade800,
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
              ),
            ],

            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                if (widget.activeOrders.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber.shade800,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                    ),
                    icon: const Icon(LucideIcons.arrowRight, size: 18),
                    label: const Text('Proceed to Adjustment Form'),
                    onPressed: () {
                      if (_selectedOrder == null) return;
                      final selected = _selectedOrder!;
                      Navigator.of(context).pop();
                      widget.onSelected(selected);
                    },
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
