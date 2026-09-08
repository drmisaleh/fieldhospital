import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/models/user_profile.dart';
import '../../auth/controllers/auth_controller.dart';

class AdministerMedicationDialog extends StatefulWidget {
  final MedicationOrder order;
  final MedicationChartSlot? slot;
  final Function({
    required AdministrationStatus status,
    required String doseGiven,
    required String routeUsed,
    String? administeredBy,
    String? administeredById,
    String? witnessId,
    DateTime? actualTime,
    String? reasonNotGiven,
    String? notes,
    bool overrideHold,
    String? overrideReason,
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
  final _reasonNotGivenController = TextEditingController();
  final _notesController = TextEditingController();
  final _holdOverrideReasonController = TextEditingController();
  String? _administeredById;
  String? _selectedWitnessId;

  late AdministrationStatus _selectedStatus;
  DateTime _actualTime = DateTime.now();

  @override
  void initState() {
    super.initState();
    _doseGivenController = TextEditingController(text: widget.order.dose);
    _routeUsedController = TextEditingController(text: widget.order.route);
    _selectedStatus = widget.order.isOnHold
        ? AdministrationStatus.held
        : AdministrationStatus.given;
    if (widget.order.isOnHold) {
      _reasonNotGivenController.text =
          widget.order.instructions != null && widget.order.instructions!.isNotEmpty
              ? 'Order is on hold: ${widget.order.instructions}'
              : 'Medication order is on hold';
    }
    final currentUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    _administeredById = currentUser?.uid;
  }

  @override
  void dispose() {
    _doseGivenController.dispose();
    _routeUsedController.dispose();
    _reasonNotGivenController.dispose();
    _notesController.dispose();
    _holdOverrideReasonController.dispose();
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

                // On-Hold Warning Banner
                if (widget.order.isOnHold)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFF59E0B)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          LucideIcons.circlePause,
                          color: Color(0xFFD97706),
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'MEDICATION ORDER IS ON HOLD',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                widget.order.instructions != null &&
                                        widget.order.instructions!.isNotEmpty
                                    ? 'Hold Instructions: ${widget.order.instructions}'
                                    : 'Routine administrations are suspended per clinician order. Marking as Given requires a mandatory clinical override reason.',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFB45309),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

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
                          setState(() {
                            _selectedStatus = status;
                            if (status == AdministrationStatus.held &&
                                widget.order.isOnHold &&
                                _reasonNotGivenController.text.isEmpty) {
                              _reasonNotGivenController.text =
                                  widget.order.instructions != null &&
                                          widget.order.instructions!.isNotEmpty
                                      ? 'Order is on hold: ${widget.order.instructions}'
                                      : 'Medication order is on hold';
                            }
                          });
                        }
                      },
                    );
                  }).toList(),
                ),

                // Hold Override Justification Card (when Given is selected for an On-Hold order)
                if (widget.order.isOnHold && _selectedStatus == AdministrationStatus.given) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFEF4444)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: const [
                            Icon(LucideIcons.shieldAlert, size: 18, color: Color(0xFFDC2626)),
                            SizedBox(width: 8),
                            Text(
                              'Clinical Override Required for Held Order',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: Color(0xFF991B1B),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'You are administering a medication that is currently ON HOLD. Provide a mandatory clinical justification for the audit trail:',
                          style: TextStyle(fontSize: 12, color: Color(0xFF7F1D1D)),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            'Attending Verbal Order',
                            'Emergency Breakthrough Dose',
                            'Authorized Pre-Resume Dose',
                            'Patient Condition Stabilized',
                          ].map((chipReason) {
                            return ActionChip(
                              backgroundColor: Colors.white,
                              side: const BorderSide(color: Color(0xFFFCA5A5)),
                              label: Text(
                                chipReason,
                                style: const TextStyle(fontSize: 11, color: Color(0xFF991B1B)),
                              ),
                              onPressed: () {
                                setState(() {
                                  _holdOverrideReasonController.text = chipReason;
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _holdOverrideReasonController,
                          decoration: const InputDecoration(
                            labelText: 'Override Reason & Authorizing Clinician *',
                            hintText: 'e.g. Verbal order by Dr. Smith for breakthrough pain',
                            border: OutlineInputBorder(),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                          validator: (v) {
                            if (widget.order.isOnHold &&
                                _selectedStatus == AdministrationStatus.given &&
                                (v == null || v.trim().isEmpty)) {
                              return 'Clinical override reason is required';
                            }
                            return null;
                          },
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),

                // Actual Administration Time & Witness Dropdown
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
                      child: Builder(
                        builder: (context) {
                          final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
                          // Typed explicitly: an untyped [] fallback made this
                          // List<dynamic>, and displayName is a String extension,
                          // which the compiler cannot resolve on a dynamic receiver.
                          // The call below then failed at runtime instead of here.
                          final List<UserProfile> users =
                              authCtrl?.userCache.values.toList() ?? <UserProfile>[];
                          users.sort((a, b) => a.name.compareTo(b.name));

                          return DropdownButtonFormField<String?>(
                            value: _selectedWitnessId,
                            decoration: const InputDecoration(
                              labelText: 'Witness / Co-Signer',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(LucideIcons.shieldCheck, size: 18, color: Color(0xFF059669)),
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('None / Optional'),
                              ),
                              ...users.map(
                                (u) => DropdownMenuItem<String?>(
                                  value: u.uid,
                                  child: Text('${u.name} (${u.role.displayName})'),
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              setState(() {
                                _selectedWitnessId = val;
                              });
                            },
                          );
                        },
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
                          final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
                          final effectiveAdministeredById = _administeredById ?? authCtrl?.user.value?.uid;
                          final isHoldOverride = widget.order.isOnHold && _selectedStatus == AdministrationStatus.given;
                          widget.onDocumented(
                            status: _selectedStatus,
                            doseGiven: _doseGivenController.text.trim(),
                            routeUsed: _routeUsedController.text.trim(),
                            administeredById: effectiveAdministeredById,
                            witnessId: _selectedWitnessId,
                            actualTime: _actualTime,
                            reasonNotGiven: _reasonNotGivenController.text.trim(),
                            notes: _notesController.text.trim(),
                            overrideHold: isHoldOverride,
                            overrideReason: isHoldOverride
                                ? _holdOverrideReasonController.text.trim()
                                : null,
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
