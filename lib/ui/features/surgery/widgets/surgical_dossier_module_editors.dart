import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/surgical_dossier_models.dart';
import '../controllers/surgery_controller.dart';

// ============================================================================
// 1. ADD SURGICAL PROCEDURE MODAL DIALOG
// ============================================================================

class AddProcedureModalDialog extends StatefulWidget {
  final String surgeryId;
  final String patientId;
  final String encounterId;
  final String defaultSurgeon;
  final String defaultAssistant;

  const AddProcedureModalDialog({
    super.key,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    this.defaultSurgeon = '',
    this.defaultAssistant = '',
  });

  static Future<bool?> show(
    BuildContext context, {
    required String surgeryId,
    required String patientId,
    required String encounterId,
    String defaultSurgeon = '',
    String defaultAssistant = '',
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AddProcedureModalDialog(
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
        defaultSurgeon: defaultSurgeon,
        defaultAssistant: defaultAssistant,
      ),
    );
  }

  @override
  State<AddProcedureModalDialog> createState() => _AddProcedureModalDialogState();
}

class _AddProcedureModalDialogState extends State<AddProcedureModalDialog> {
  final _formKey = GlobalKey<FormState>();
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _surgeonCtrl = TextEditingController();
  final TextEditingController _assistantCtrl = TextEditingController();
  final TextEditingController _preOpDiagCtrl = TextEditingController();
  final TextEditingController _postOpDiagCtrl = TextEditingController();
  final TextEditingController _findingsCtrl = TextEditingController();
  final TextEditingController _descriptionCtrl = TextEditingController();

  AnatomicalRegion _region = AnatomicalRegion.abdomen;
  Laterality _laterality = Laterality.na;
  bool _isPrimary = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _surgeonCtrl.text = widget.defaultSurgeon;
    _assistantCtrl.text = widget.defaultAssistant;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _surgeonCtrl.dispose();
    _assistantCtrl.dispose();
    _preOpDiagCtrl.dispose();
    _postOpDiagCtrl.dispose();
    _findingsCtrl.dispose();
    _descriptionCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      await _surgeryCtrl.addProcedure(
        surgeryId: widget.surgeryId,
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        procedureName: _nameCtrl.text.trim(),
        anatomicalRegion: _region,
        laterality: _laterality,
        isPrimary: _isPrimary,
        surgeonName: _surgeonCtrl.text.trim(),
        assistantName: _assistantCtrl.text.trim(),
        preOpDiagnosis: _preOpDiagCtrl.text.trim(),
        postOpDiagnosis: _postOpDiagCtrl.text.trim(),
        findings: _findingsCtrl.text.trim(),
        procedureDescription: _descriptionCtrl.text.trim(),
      );

      if (mounted) {
        Navigator.of(context).pop(true);
        Get.snackbar(
          'Procedure Added',
          'Surgical procedure record added successfully.',
          backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (mounted) {
        Get.snackbar(
          'Error',
          'Failed to add procedure: $e',
          backgroundColor: Colors.red.withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(LucideIcons.plusCircle, color: Color(0xFF3B82F6), size: 20),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add Surgical Procedure',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Log an additional primary or secondary procedure for this surgical case',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const Divider(height: 24),

                // Form body
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Procedure Name
                        TextFormField(
                          controller: _nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Procedure Name *',
                            hintText: 'e.g., Exploratory Laparotomy, External Fixation, Wound Debridement',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(LucideIcons.activity, size: 18),
                            isDense: true,
                          ),
                          validator: (val) =>
                              (val == null || val.trim().isEmpty) ? 'Please enter procedure name' : null,
                        ),
                        const SizedBox(height: 14),

                        // Region & Laterality
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<AnatomicalRegion>(
                                initialValue: _region,
                                decoration: const InputDecoration(
                                  labelText: 'Anatomical Region',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: AnatomicalRegion.values.map((r) {
                                  return DropdownMenuItem(
                                    value: r,
                                    child: Text(r.label, style: const TextStyle(fontSize: 13)),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _region = val);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<Laterality>(
                                initialValue: _laterality,
                                decoration: const InputDecoration(
                                  labelText: 'Laterality',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: Laterality.values.map((l) {
                                  return DropdownMenuItem(
                                    value: l,
                                    child: Text(l.label, style: const TextStyle(fontSize: 13)),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _laterality = val);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Surgeon & Assistant
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _surgeonCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Lead Operating Surgeon',
                                  border: OutlineInputBorder(),
                                  prefixIcon: Icon(LucideIcons.user, size: 18),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _assistantCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Assistant Surgeon',
                                  border: OutlineInputBorder(),
                                  prefixIcon: Icon(LucideIcons.userCheck, size: 18),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Pre-Op & Post-Op Diagnosis
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _preOpDiagCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Pre-Op Diagnosis',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _postOpDiagCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Post-Op Diagnosis',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Findings & Description
                        TextFormField(
                          controller: _findingsCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Intraoperative Findings',
                            hintText: 'Describe anatomical pathology, tissue integrity, contaminated areas...',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 14),

                        TextFormField(
                          controller: _descriptionCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Procedure Technique & Steps',
                            hintText: 'Incision, mobilization, dissection, repair, hemostasis, closure...',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // IsPrimary Toggle
                        Row(
                          children: [
                            Checkbox(
                              value: _isPrimary,
                              onChanged: (val) => setState(() => _isPrimary = val ?? false),
                            ),
                            const Text(
                              'Set as Primary Procedure',
                              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 24),

                // Actions
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      onPressed: _isSaving ? null : _handleSave,
                      icon: _isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(LucideIcons.check, size: 16),
                      label: Text(_isSaving ? 'Adding...' : 'Add Procedure'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3B82F6),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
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
}

// ============================================================================
// 2. QUICK ADD COUNT ITEM MODAL DIALOG
// ============================================================================

class AddCountItemModalDialog extends StatefulWidget {
  final Function(SurgicalCountItem item) onAdd;

  const AddCountItemModalDialog({super.key, required this.onAdd});

  static Future<SurgicalCountItem?> show(
    BuildContext context, {
    required Function(SurgicalCountItem item) onAdd,
  }) {
    return showDialog<SurgicalCountItem>(
      context: context,
      builder: (ctx) => AddCountItemModalDialog(onAdd: onAdd),
    );
  }

  @override
  State<AddCountItemModalDialog> createState() => _AddCountItemModalDialogState();
}

class _AddCountItemModalDialogState extends State<AddCountItemModalDialog> {
  final TextEditingController _itemNameCtrl = TextEditingController();
  final TextEditingController _initialCountCtrl = TextEditingController(text: '5');
  final TextEditingController _addedCountCtrl = TextEditingController(text: '0');
  final TextEditingController _finalCountCtrl = TextEditingController(text: '5');
  bool _isCorrect = true;

  @override
  void dispose() {
    _itemNameCtrl.dispose();
    _initialCountCtrl.dispose();
    _addedCountCtrl.dispose();
    _finalCountCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _itemNameCtrl.text.trim();
    if (name.isEmpty) return;
    final initial = int.tryParse(_initialCountCtrl.text) ?? 0;
    final added = int.tryParse(_addedCountCtrl.text) ?? 0;
    final finalCount = int.tryParse(_finalCountCtrl.text) ?? 0;
    final isCorrect = _isCorrect && (initial + added == finalCount);

    final item = SurgicalCountItem(
      itemName: name,
      initialCount: initial,
      addedCount: added,
      finalCount: finalCount,
      isCorrect: isCorrect,
    );

    widget.onAdd(item);
    Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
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
                      color: const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(LucideIcons.clipboardList, color: Color(0xFF10B981), size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Add Surgical Count Item',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const Divider(height: 24),
              TextFormField(
                controller: _itemNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Item Name *',
                  hintText: 'e.g., Laparotomy Tape, Ray-Tec 4x4, Hemostat Clamps, Suture Needles',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _initialCountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Initial Count',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _addedCountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Added in Field',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _finalCountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Final Count',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Reconciled and Verified Correct', style: TextStyle(fontSize: 13)),
                value: _isCorrect,
                onChanged: (v) => setState(() => _isCorrect = v ?? true),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Add Item'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 3. QUICK ALDRETE SCORING MODAL DIALOG
// ============================================================================

class QuickAldreteModalDialog extends StatefulWidget {
  final PacuRecoveryRecord? existingRecord;
  final String surgeryId;
  final String patientId;
  final String encounterId;

  const QuickAldreteModalDialog({
    super.key,
    this.existingRecord,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
  });

  static Future<bool?> show(
    BuildContext context, {
    PacuRecoveryRecord? existingRecord,
    required String surgeryId,
    required String patientId,
    required String encounterId,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => QuickAldreteModalDialog(
        existingRecord: existingRecord,
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
      ),
    );
  }

  @override
  State<QuickAldreteModalDialog> createState() => _QuickAldreteModalDialogState();
}

class _QuickAldreteModalDialogState extends State<QuickAldreteModalDialog> {
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();

  late int _activity;
  late int _respiration;
  late int _circulation;
  late int _consciousness;
  late int _o2Sat;
  late int _painScore;
  late String _destination;
  final TextEditingController _notesCtrl = TextEditingController();
  final TextEditingController _nurseNameCtrl = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final rec = widget.existingRecord;
    _activity = rec?.aldreteDetails.activity ?? 2;
    _respiration = rec?.aldreteDetails.respiration ?? 2;
    _circulation = rec?.aldreteDetails.circulation ?? 2;
    _consciousness = rec?.aldreteDetails.consciousness ?? 2;
    _o2Sat = rec?.aldreteDetails.o2Saturation ?? 2;
    _painScore = rec?.painScore ?? 0;
    _destination = rec?.dischargeDestination ?? 'Surgical Ward';
    _notesCtrl.text = rec?.pacuClinicalNotes ?? '';
    _nurseNameCtrl.text = rec?.pacuNurseName ?? '';
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    _nurseNameCtrl.dispose();
    super.dispose();
  }

  int get totalScore => _activity + _respiration + _circulation + _consciousness + _o2Sat;
  bool get isDischargeReady => totalScore >= 9;

  Future<void> _handleSave() async {
    setState(() => _isSaving = true);
    try {
      final updated = PacuRecoveryRecord(
        id: widget.existingRecord?.id ?? '',
        surgeryId: widget.surgeryId,
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        pacuNurseName: _nurseNameCtrl.text.trim(),
        admissionTime: widget.existingRecord?.admissionTime ?? DateTime.now(),
        dischargeTime: isDischargeReady ? DateTime.now() : widget.existingRecord?.dischargeTime,
        initialAldreteScore: widget.existingRecord?.initialAldreteScore ?? totalScore,
        dischargeAldreteScore: totalScore,
        aldreteDetails: AldreteScore(
          activity: _activity,
          respiration: _respiration,
          circulation: _circulation,
          consciousness: _consciousness,
          o2Saturation: _o2Sat,
        ),
        painScore: _painScore,
        dischargeDestination: _destination,
        dischargeCriteriaMet: isDischargeReady,
        pacuClinicalNotes: _notesCtrl.text.trim(),
        createdAt: widget.existingRecord?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await _surgeryCtrl.savePacuRecord(updated);

      if (mounted) {
        Navigator.of(context).pop(true);
        Get.snackbar(
          'PACU Score Updated',
          'Aldrete score ($totalScore/10) logged modularly.',
          backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (mounted) {
        Get.snackbar(
          'Error',
          'Could not update PACU score: $e',
          backgroundColor: Colors.red.withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 750),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(LucideIcons.heartPulse, color: Color(0xFFF59E0B), size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Aldrete Post-Anesthesia Recovery Scoring',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Score: $totalScore / 10 • ${isDischargeReady ? "Meets Discharge Criteria (≥9)" : "Ongoing PACU Monitoring"}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isDischargeReady ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Divider(height: 24),

              // Form items
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      _buildAldreteCriteriaRow(
                        title: '1. Motor Activity',
                        currentValue: _activity,
                        items: const [
                          DropdownMenuItem(value: 2, child: Text('2 - Moves 4 extremities voluntarily or on command')),
                          DropdownMenuItem(value: 1, child: Text('1 - Moves 2 extremities')),
                          DropdownMenuItem(value: 0, child: Text('0 - Unable to move extremities')),
                        ],
                        onChanged: (val) => setState(() => _activity = val),
                      ),
                      const SizedBox(height: 12),
                      _buildAldreteCriteriaRow(
                        title: '2. Respiration',
                        currentValue: _respiration,
                        items: const [
                          DropdownMenuItem(value: 2, child: Text('2 - Deep breath and cough freely')),
                          DropdownMenuItem(value: 1, child: Text('1 - Dyspnea, shallow, or limited breathing')),
                          DropdownMenuItem(value: 0, child: Text('0 - Apneic / required airway support')),
                        ],
                        onChanged: (val) => setState(() => _respiration = val),
                      ),
                      const SizedBox(height: 12),
                      _buildAldreteCriteriaRow(
                        title: '3. Circulation (Blood Pressure)',
                        currentValue: _circulation,
                        items: const [
                          DropdownMenuItem(value: 2, child: Text('2 - BP within ±20% of pre-anesthetic level')),
                          DropdownMenuItem(value: 1, child: Text('1 - BP ±20% to 49% of pre-anesthetic level')),
                          DropdownMenuItem(value: 0, child: Text('0 - BP ±50% of pre-anesthetic level')),
                        ],
                        onChanged: (val) => setState(() => _circulation = val),
                      ),
                      const SizedBox(height: 12),
                      _buildAldreteCriteriaRow(
                        title: '4. Consciousness',
                        currentValue: _consciousness,
                        items: const [
                          DropdownMenuItem(value: 2, child: Text('2 - Fully awake, alert and oriented')),
                          DropdownMenuItem(value: 1, child: Text('1 - Arousable on calling')),
                          DropdownMenuItem(value: 0, child: Text('0 - Unresponsive')),
                        ],
                        onChanged: (val) => setState(() => _consciousness = val),
                      ),
                      const SizedBox(height: 12),
                      _buildAldreteCriteriaRow(
                        title: '5. Oxygen Saturation (O₂)',
                        currentValue: _o2Sat,
                        items: const [
                          DropdownMenuItem(value: 2, child: Text('2 - Maintains SpO₂ >92% on room air')),
                          DropdownMenuItem(value: 1, child: Text('1 - Requires supplemental O₂ to maintain SpO₂ >90%')),
                          DropdownMenuItem(value: 0, child: Text('0 - SpO₂ <90% even with supplemental O₂')),
                        ],
                        onChanged: (val) => setState(() => _o2Sat = val),
                      ),
                      const Divider(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _nurseNameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'PACU Handover Nurse',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _destination,
                              decoration: const InputDecoration(
                                labelText: 'Discharge Destination',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: ['Surgical Ward', 'ICU', 'HDU', 'Discharge Home']
                                  .map((d) => DropdownMenuItem(value: d, child: Text(d, style: const TextStyle(fontSize: 13))))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _destination = v);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Text('Pain Score (0 - 10 NRS):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Slider(
                              value: _painScore.toDouble(),
                              min: 0,
                              max: 10,
                              divisions: 10,
                              label: '$_painScore',
                              activeColor: _painScore > 6
                                  ? Colors.red
                                  : _painScore > 3
                                      ? Colors.orange
                                      : Colors.green,
                              onChanged: (val) => setState(() => _painScore = val.round()),
                            ),
                          ),
                          Text('$_painScore / 10', style: const TextStyle(fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _notesCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'PACU Recovery Notes / Handover Details',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 24),

              // Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _handleSave,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(LucideIcons.save, size: 16),
                    label: Text(_isSaving ? 'Saving...' : 'Save PACU Score Only'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAldreteCriteriaRow({
    required String title,
    required int currentValue,
    required List<DropdownMenuItem<int>> items,
    required ValueChanged<int> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        const SizedBox(height: 6),
        DropdownButtonFormField<int>(
          initialValue: currentValue,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: items,
          onChanged: (val) {
            if (val != null) onChanged(val);
          },
        ),
      ],
    );
  }
}
