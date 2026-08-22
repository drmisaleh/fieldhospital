import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/medication_models.dart';

class AdministerMedicationDialog extends StatefulWidget {
  final MedicationOrder order;
  final MedicationChartSlot? slot;
  final Function({
    required AdministrationStatus status,
    required String doseGiven,
    required String routeUsed,
    required String administeredBy,
    DateTime? actualTime,
    String? reasonNotGiven,
    String? notes,
  }) onDocumented;

  const AdministerMedicationDialog({
    super.key,
    required this.order,
    this.slot,
    required this.onDocumented,
  });

  @override
  State<AdministerMedicationDialog> createState() =>
      _AdministerMedicationDialogState();
}

class _AdministerMedicationDialogState
    extends State<AdministerMedicationDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _doseGivenController;
  late TextEditingController _routeUsedController;
  final _nurseNameController = TextEditingController(text: 'Nurse Practitioner');
  final _reasonNotGivenController = TextEditingController();
  final _notesController = TextEditingController();

  AdministrationStatus _selectedStatus = AdministrationStatus.given;
  DateTime _actualTime = DateTime.now();

  @override
  void initState() {
    super.initState();
    // Amount only — the unit is captured separately via administeredDoseUnit
    // and persisted alongside this record, so it must not be duplicated here
    // (this field also feeds PRN cumulative-dose parsing, which expects a
    // clean number here when a structured unit is present).
    _doseGivenController = TextEditingController(text: widget.order.dose);
    _routeUsedController = TextEditingController(text: widget.order.route);
  }

  @override
  void dispose() {
    _doseGivenController.dispose();
    _routeUsedController.dispose();
    _nurseNameController.dispose();
    _reasonNotGivenController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 620,
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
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
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(LucideIcons.syringe, color: Colors.blue, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Medication Administration Record (MAR)',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Nursing Documentation • ${widget.order.formattedRegimen}',
                            style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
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
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 12),

                // Scheduled Slot Info Banner
                if (widget.slot != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.clock, size: 18, color: Colors.grey),
                        const SizedBox(width: 8),
                        Text(
                          'Scheduled Target Time: ${_formatTime(widget.slot!.scheduledTime)} (${widget.slot!.shiftName} Shift)',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),

                // Status Selection Grid
                const Text(
                  'Administration Status *',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: AdministrationStatus.values
                      .where((s) => s != AdministrationStatus.scheduled)
                      .map((status) {
                    final isSel = _selectedStatus == status;
                    MaterialColor color;
                    switch (status) {
                      case AdministrationStatus.given:
                        color = Colors.green;
                        break;
                      case AdministrationStatus.held:
                        color = Colors.amber;
                        break;
                      case AdministrationStatus.refused:
                        color = Colors.red;
                        break;
                      case AdministrationStatus.missed:
                        color = Colors.orange;
                        break;
                      case AdministrationStatus.delayed:
                        color = Colors.purple;
                        break;
                      case AdministrationStatus.notAvailable:
                        color = Colors.grey;
                        break;
                      default:
                        color = Colors.blue;
                    }

                    return ChoiceChip(
                      selected: isSel,
                      label: Text(
                        status.displayName,
                        style: TextStyle(
                          color: isSel ? Colors.white : color.shade900,
                          fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      selectedColor: color,
                      backgroundColor: color.shade50,
                      onSelected: (selected) {
                        if (selected) {
                          setState(() => _selectedStatus = status);
                        }
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 16),

                // Actual Administration Time & Clinician Name
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final time = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay.fromDateTime(_actualTime),
                          );
                          if (time != null) {
                            setState(() {
                              _actualTime = DateTime(
                                _actualTime.year,
                                _actualTime.month,
                                _actualTime.day,
                                time.hour,
                                time.minute,
                              );
                            });
                          }
                        },
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Actual Administration Time',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(LucideIcons.clock, size: 18),
                          ),
                          child: Text(_formatTime(_actualTime)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _nurseNameController,
                        decoration: const InputDecoration(
                          labelText: 'Administering Clinician / Nurse *',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(LucideIcons.userCheck, size: 18),
                        ),
                        validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // Dose Given & Route Used
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _doseGivenController,
                        decoration: InputDecoration(
                          labelText: 'Dose Given (${widget.order.unit}) *',
                          border: const OutlineInputBorder(),
                        ),
                        validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _routeUsedController,
                        decoration: const InputDecoration(
                          labelText: 'Route Used *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                      ),
                    ),
                  ],
                ),

                // Reason Not Given (if Held/Refused/Missed/Not Available)
                if (_selectedStatus != AdministrationStatus.given) ...[
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _reasonNotGivenController,
                    decoration: InputDecoration(
                      labelText: 'Reason Not Given (${_selectedStatus.displayName}) *',
                      hintText: 'e.g. NPO for procedure, Patient refused, Low BP',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (_selectedStatus != AdministrationStatus.given && (v == null || v.isEmpty))
                            ? 'Please state reason'
                            : null,
                  ),
                ],

                const SizedBox(height: 14),
                TextFormField(
                  controller: _notesController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Clinical Notes / Adverse Reactions',
                    hintText: 'e.g. Tolerated well, site clean, no reaction noted',
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 20),

                // Notice: Immutable record
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    children: [
                      Icon(LucideIcons.lock, size: 16, color: Colors.blue),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Audit Notice: Administration events create immutable MAR records.',
                          style: TextStyle(fontSize: 12, color: Colors.blue),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // Action buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      ),
                      icon: const Icon(LucideIcons.save, size: 18),
                      label: const Text('Finalize MAR Event'),
                      onPressed: () {
                        if (_formKey.currentState!.validate()) {
                          widget.onDocumented(
                            status: _selectedStatus,
                            doseGiven: _doseGivenController.text.trim(),
                            routeUsed: _routeUsedController.text.trim(),
                            administeredBy: _nurseNameController.text.trim(),
                            actualTime: _actualTime,
                            reasonNotGiven: _reasonNotGivenController.text.trim(),
                            notes: _notesController.text.trim(),
                          );
                          Navigator.of(context).pop();
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
