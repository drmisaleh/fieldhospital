import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:intl/intl.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/surgical_dossier_models.dart';
import '../../../../data/models/consent.dart';
import '../../../design_system/design_system.dart';
import '../../patient/widgets/consents/consent_gate.dart';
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
        AppToast.snackbar(
          'Procedure Added',
          'Surgical procedure record added successfully.',
          backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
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

    // [isCorrect] carries only the team's flag. The arithmetic is derived by
    // SurgicalCountItem.reconciles, so baking it in here would leave a row
    // permanently marked as a discrepancy even after the count is corrected.
    final item = SurgicalCountItem(
      itemName: name,
      initialCount: initial,
      addedCount: added,
      finalCount: finalCount,
      isCorrect: _isCorrect,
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

  /// The assessment being amended, if any. Amending appends a new version of
  /// it rather than editing it in place, so a reason is required.
  final PacuObservation? amending;

  const QuickAldreteModalDialog({
    super.key,
    this.existingRecord,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    this.amending,
  });

  static Future<bool?> show(
    BuildContext context, {
    PacuRecoveryRecord? existingRecord,
    required String surgeryId,
    required String patientId,
    required String encounterId,
    PacuObservation? amending,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => QuickAldreteModalDialog(
        existingRecord: existingRecord,
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
        amending: amending,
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
  final TextEditingController _amendmentReasonCtrl = TextEditingController();
  bool _isSaving = false;
  bool _reasonMissing = false;

  bool get _isAmendment => widget.amending != null;

  @override
  void initState() {
    super.initState();
    final rec = widget.existingRecord;
    final amending = widget.amending;
    _activity = amending?.aldrete.activity ?? rec?.aldreteDetails.activity ?? 2;
    _respiration =
        amending?.aldrete.respiration ?? rec?.aldreteDetails.respiration ?? 2;
    _circulation =
        amending?.aldrete.circulation ?? rec?.aldreteDetails.circulation ?? 2;
    _consciousness = amending?.aldrete.consciousness ??
        rec?.aldreteDetails.consciousness ??
        2;
    _o2Sat = amending?.aldrete.o2Saturation ??
        rec?.aldreteDetails.o2Saturation ??
        2;
    _painScore = amending?.painScore ?? rec?.painScore ?? 0;
    _destination = rec?.dischargeDestination ?? 'Surgical Ward';
    _notesCtrl.text = rec?.pacuClinicalNotes ?? '';
    _nurseNameCtrl.text = rec?.pacuNurseName ?? '';
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    _nurseNameCtrl.dispose();
    _amendmentReasonCtrl.dispose();
    super.dispose();
  }

  AldreteScore get _score => AldreteScore(
    activity: _activity,
    respiration: _respiration,
    circulation: _circulation,
    consciousness: _consciousness,
    o2Saturation: _o2Sat,
  );

  int get totalScore => _score.totalScore;
  bool get isDischargeReady => _score.isDischargeReady;

  Future<void> _handleSave() async {
    if (_isAmendment && _amendmentReasonCtrl.text.trim().isEmpty) {
      // An amendment without a reason is an unexplained change to a clinical
      // record, which is what the trail exists to prevent.
      setState(() => _reasonMissing = true);
      return;
    }
    setState(() => _isSaving = true);
    try {
      // Start from the existing record so fields this form does not show
      // (airway patency, oxygen therapy, nausea, shivering, handover nurse,
      // attribution) survive the save.
      final base = widget.existingRecord ??
          PacuRecoveryRecord.seed(
            surgeryId: widget.surgeryId,
            patientId: widget.patientId,
            encounterId: widget.encounterId,
          );
      // Scoring the patient is an assessment, not a discharge. The discharge
      // fields are stamped once by the explicit discharge action in the PACU
      // tab — deriving them from the score marked a patient who arrived
      // already scoring 9 as discharged on arrival, and re-stamped the
      // discharge time on every later re-score.
      final clinician = _nurseNameCtrl.text.trim().isEmpty
          ? 'Clinician'
          : _nurseNameCtrl.text.trim();
      final withHeader = base.copyWith(
        pacuNurseName: _nurseNameCtrl.text.trim(),
        dischargeDestination: _destination,
        pacuClinicalNotes: _notesCtrl.text.trim(),
      );

      // Never edited in place: a new assessment is appended, and amending one
      // appends a further version of it. The superseded version stays in the
      // record so the chart can show what changed, by whom and why.
      final amending = widget.amending;
      final updated = amending == null
          ? withHeader.withObservation(
              PacuObservation(
                observationId: PacuObservation.newId(),
                recordedAt: DateTime.now(),
                enteredAt: DateTime.now(),
                aldrete: _score,
                painScore: _painScore,
                airwayPatency: base.airwayPatency,
                oxygenTherapy: base.oxygenTherapy,
                nauseaVomiting: base.nauseaVomiting,
                shivering: base.shivering,
                recordedBy: clinician,
              ),
            )
          : withHeader.withAmendedObservation(
              amending.copyWith(aldrete: _score, painScore: _painScore),
              reason: _amendmentReasonCtrl.text.trim(),
              amendedBy: clinician,
            );

      final saved = await _surgeryCtrl.savePacuRecord(updated);

      // Only report success if the record was actually written. The write is
      // refused for a closed case, a role without the permission, or a stale
      // version, and reporting "Saved" for those left the user believing an
      // entry existed that the dossier would never show.
      if (!saved) {
        if (mounted) setState(() => _isSaving = false);
        return;
      }

      if (mounted) {
        Navigator.of(context).pop(true);
        AppToast.snackbar(
          'PACU Score Updated',
          _isAmendment
              ? 'Amendment saved. The original entry is kept in the record.'
              : 'Aldrete score ($totalScore/10) added to the recovery timeline.',
          backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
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
                      if (_isAmendment) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFFF59E0B)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(LucideIcons.history,
                                      size: 15, color: Color(0xFFF59E0B)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Amending the assessment taken '
                                      '${DateFormat('dd MMM HH:mm').format(widget.amending!.recordedAt)}. '
                                      'The original is kept in the record.',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _amendmentReasonCtrl,
                                minLines: 2,
                                maxLines: 3,
                                style: const TextStyle(fontSize: 13),
                                onChanged: (_) {
                                  if (_reasonMissing) {
                                    setState(() => _reasonMissing = false);
                                  }
                                },
                                decoration: InputDecoration(
                                  labelText: 'Reason for amendment *',
                                  hintText:
                                      'What was wrong, and what is being corrected',
                                  errorText: _reasonMissing
                                      ? 'An amendment must say why'
                                      : null,
                                  isDense: true,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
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
                    label: Text(
                      _isSaving
                          ? 'Saving...'
                          : (_isAmendment
                                ? 'Save Amendment'
                                : 'Record Observation'),
                    ),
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

// ============================================================================
// 4. WHO SAFETY CHECKLIST MODAL DIALOG
// ============================================================================

class WhoChecklistFormDialog extends StatefulWidget {
  final WhoSurgicalChecklist? existingChecklist;
  final String surgeryId;
  final String patientId;
  final String encounterId;

  const WhoChecklistFormDialog({
    super.key,
    this.existingChecklist,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
  });

  static Future<bool?> show(
    BuildContext context, {
    WhoSurgicalChecklist? existingChecklist,
    required String surgeryId,
    required String patientId,
    required String encounterId,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => WhoChecklistFormDialog(
        existingChecklist: existingChecklist,
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
      ),
    );
  }

  @override
  State<WhoChecklistFormDialog> createState() => _WhoChecklistFormDialogState();
}

class _WhoChecklistFormDialogState extends State<WhoChecklistFormDialog>
    with SingleTickerProviderStateMixin {
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();
  late TabController _phaseTabController;

  late SignInChecklist _signIn;
  late TimeOutChecklist _timeOut;

  /// The case's consent, read from its record; null when the case is not on
  /// the board (then the sign-in is not held here).
  ConsentStanding? get _consent {
    final surgery = _surgeryCtrl.surgeries.firstWhereOrNull(
      (s) => s.id == widget.surgeryId,
    );
    return surgery == null ? null : _surgeryCtrl.consentFor(surgery);
  }
  late SignOutChecklist _signOut;
  bool _isSaving = false;

  // A flagged risk with no plan defeats the point of the checkbox, so these
  // are captured here and required before the checklist can be saved.
  final TextEditingController _allergyCtrl = TextEditingController();
  final TextEditingController _airwayPlanCtrl = TextEditingController();
  final TextEditingController _bloodAccessCtrl = TextEditingController();
  final TextEditingController _antibioticCtrl = TextEditingController();
  final TextEditingController _equipmentIssuesCtrl = TextEditingController();
  bool _validationAttempted = false;

  @override
  void initState() {
    super.initState();
    _phaseTabController = TabController(length: 3, vsync: this);
    final existing = widget.existingChecklist;
    _signIn = existing?.signIn ?? const SignInChecklist();
    _timeOut = existing?.timeOut ?? const TimeOutChecklist();
    _signOut = existing?.signOut ?? const SignOutChecklist();
    _allergyCtrl.text = _signIn.allergyDetails ?? '';
    _airwayPlanCtrl.text = _signIn.difficultAirwayPlan ?? '';
    _bloodAccessCtrl.text = _signIn.bloodAccessPlan ?? '';
    _antibioticCtrl.text = _timeOut.antibioticDetails ?? '';
    _equipmentIssuesCtrl.text = _signOut.equipmentIssuesDetails ?? '';
  }

  @override
  void dispose() {
    _phaseTabController.dispose();
    _allergyCtrl.dispose();
    _airwayPlanCtrl.dispose();
    _bloodAccessCtrl.dispose();
    _antibioticCtrl.dispose();
    _equipmentIssuesCtrl.dispose();
    super.dispose();
  }

  static String? _trimmedOrNull(TextEditingController c) {
    final text = c.text.trim();
    return text.isEmpty ? null : text;
  }

  bool _needsDetail(bool flagged, TextEditingController c) =>
      flagged && _trimmedOrNull(c) == null;

  /// The first flagged item whose supporting detail is still missing, or null.
  _MissingChecklistDetail? _firstMissingDetail() {
    if (_needsDetail(_signIn.knownAllergy, _allergyCtrl)) {
      return const _MissingChecklistDetail(
        0,
        'Record the allergy and how it is being managed.',
      );
    }
    if (_needsDetail(_signIn.difficultAirwayRisk, _airwayPlanCtrl)) {
      return const _MissingChecklistDetail(
        0,
        'Record the difficult-airway plan: equipment and assistance available.',
      );
    }
    if (_needsDetail(_signIn.bloodLossRisk, _bloodAccessCtrl)) {
      return const _MissingChecklistDetail(
        0,
        'Record the IV access and fluid/blood plan for the expected loss.',
      );
    }
    if (_needsDetail(_timeOut.antibioticWithin60Min, _antibioticCtrl)) {
      return const _MissingChecklistDetail(
        1,
        'Record the antibiotic given: drug, dose and time.',
      );
    }
    if (_needsDetail(_signOut.equipmentIssues, _equipmentIssuesCtrl)) {
      return const _MissingChecklistDetail(
        2,
        'Record the equipment problem and what was done about it.',
      );
    }
    return null;
  }

  Future<void> _handleSave() async {
    final missing = _firstMissingDetail();
    if (missing != null) {
      setState(() => _validationAttempted = true);
      _phaseTabController.animateTo(missing.phaseIndex);
      AppToast.snackbar(
        'Supporting Detail Required',
        missing.message,
        backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.9),
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      // Built explicitly rather than with copyWith: clearing a flag has to
      // clear its detail too, and copyWith cannot write null.
      final signIn = SignInChecklist(
        patientConfirmed: _signIn.patientConfirmed,
        siteMarked: _signIn.siteMarked,
        anesthesiaCheckDone: _signIn.anesthesiaCheckDone,
        pulseOxOn: _signIn.pulseOxOn,
        knownAllergy: _signIn.knownAllergy,
        allergyDetails:
            _signIn.knownAllergy ? _trimmedOrNull(_allergyCtrl) : null,
        difficultAirwayRisk: _signIn.difficultAirwayRisk,
        difficultAirwayPlan:
            _signIn.difficultAirwayRisk ? _trimmedOrNull(_airwayPlanCtrl) : null,
        bloodLossRisk: _signIn.bloodLossRisk,
        bloodAccessPlan:
            _signIn.bloodLossRisk ? _trimmedOrNull(_bloodAccessCtrl) : null,
      );
      final timeOut = TimeOutChecklist(
        teamIntroduced: _timeOut.teamIntroduced,
        patientProcedureConfirmed: _timeOut.patientProcedureConfirmed,
        surgeonCriticalReviewed: _timeOut.surgeonCriticalReviewed,
        anesthesiaCriticalReviewed: _timeOut.anesthesiaCriticalReviewed,
        nurseSterilityReviewed: _timeOut.nurseSterilityReviewed,
        antibioticWithin60Min: _timeOut.antibioticWithin60Min,
        antibioticDetails: _timeOut.antibioticWithin60Min
            ? _trimmedOrNull(_antibioticCtrl)
            : null,
        imagingDisplayed: _timeOut.imagingDisplayed,
      );
      final signOut = SignOutChecklist(
        procedureConfirmed: _signOut.procedureConfirmed,
        // Mirrors the count sheet so the stored checklist cannot claim
        // something the reconciliation table contradicts.
        countsCorrect: _countsReconciled,
        specimenLabeled: _signOut.specimenLabeled,
        equipmentIssues: _signOut.equipmentIssues,
        equipmentIssuesDetails: _signOut.equipmentIssues
            ? _trimmedOrNull(_equipmentIssuesCtrl)
            : null,
        recoveryKeyConcernsReviewed: _signOut.recoveryKeyConcernsReviewed,
      );

      // The three phase objects are built explicitly above because clearing a
      // flag must clear its detail, and copyWith cannot write null. The
      // checklist itself is then updated with copyWith so everything this form
      // does not touch — attribution, phase signatures and, critically, the
      // version this edit was made against — survives the save.
      final base = widget.existingChecklist ??
          WhoSurgicalChecklist(
            id: '',
            surgeryId: widget.surgeryId,
            patientId: widget.patientId,
            encounterId: widget.encounterId,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
      final updated = base.copyWith(
        signIn: signIn,
        timeOut: timeOut,
        signOut: signOut,
        // Sign In is not complete without consent on record, whatever is
        // ticked.
        signInCompleted:
            signIn.isComplete && (_consent?.coverage.allows ?? true),
        timeOutCompleted: timeOut.isComplete,
        signOutCompleted: signOut.isComplete,
        updatedAt: DateTime.now(),
      );

      final saved = await _surgeryCtrl.saveWhoChecklist(updated);

      // Only report success if the record was actually written. The write is
      // refused for a closed case, a role without the permission, or a stale
      // version, and reporting "Saved" for those left the user believing an
      // entry existed that the dossier would never show.
      if (!saved) {
        if (mounted) setState(() => _isSaving = false);
        return;
      }

      if (mounted) {
        Navigator.of(context).pop(true);
        AppToast.snackbar(
          'WHO Checklist Saved',
          'Safe Surgery checklist verified and saved.',
          backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Error',
          'Could not save WHO checklist: $e',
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
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 780),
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
                      color: const Color(0xFF06B6D4).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(LucideIcons.shieldCheck, color: Color(0xFF06B6D4), size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'WHO Safe Surgery Checklist',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'World Health Organization Perioperative Patient Safety Protocol',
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
              const SizedBox(height: 12),

              // Sub-Tabs for the 3 phases
              Container(
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: TabBar(
                  controller: _phaseTabController,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: BoxDecoration(
                    color: const Color(0xFF06B6D4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.grey[700],
                  labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  tabs: [
                    Tab(
                      text: '1. Sign In (${_signIn.isComplete ? "✓ Done" : "Pending"})',
                    ),
                    Tab(
                      text: '2. Time Out (${_timeOut.isComplete ? "✓ Done" : "Pending"})',
                    ),
                    Tab(
                      text: '3. Sign Out (${_signOut.isComplete ? "✓ Done" : "Pending"})',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Tab Views
              Expanded(
                child: TabBarView(
                  controller: _phaseTabController,
                  children: [
                    _buildSignInForm(),
                    _buildTimeOutForm(),
                    _buildSignOutForm(),
                  ],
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
                    label: Text(_isSaving ? 'Saving...' : 'Save WHO Checklist'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06B6D4),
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

  Widget _buildSignInForm() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF06B6D4).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              children: [
                Icon(LucideIcons.clock, size: 16, color: Color(0xFF06B6D4)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Phase 1: Sign In — Conducted Before Induction of Anesthesia (with nurse & anesthetist)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0E7490)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _consentLine(context),
          _buildCheckTile(
            title: 'Patient Confirmed Identity, Site & Procedure',
            value: _signIn.patientConfirmed,
            onChanged: (v) => setState(() => _signIn = _signIn.copyWith(patientConfirmed: v)),
          ),
          _buildCheckTile(
            title: 'Surgical Site Marked / Not Applicable',
            value: _signIn.siteMarked,
            onChanged: (v) => setState(() => _signIn = _signIn.copyWith(siteMarked: v)),
          ),
          _buildCheckTile(
            title: 'Pulse Oximeter on Patient and Functioning',
            value: _signIn.pulseOxOn,
            onChanged: (v) => setState(() => _signIn = _signIn.copyWith(pulseOxOn: v)),
          ),
          _buildCheckTile(
            title: 'Anesthesia Machine & Medication Check Complete',
            value: _signIn.anesthesiaCheckDone,
            onChanged: (v) => setState(() => _signIn = _signIn.copyWith(anesthesiaCheckDone: v)),
          ),
          _buildCheckTile(
            title: 'Does Patient Have a Known Allergy?',
            value: _signIn.knownAllergy,
            isRisk: true,
            onChanged: (v) => setState(() => _signIn = _signIn.copyWith(knownAllergy: v)),
          ),
          _buildDetailField(
            visible: _signIn.knownAllergy,
            controller: _allergyCtrl,
            label: 'Allergy & management plan',
            hint: 'Allergen, reaction, and precautions taken',
          ),
          _buildCheckTile(
            title: 'Difficult Airway or Aspiration Risk?',
            value: _signIn.difficultAirwayRisk,
            isRisk: true,
            onChanged: (v) => setState(() => _signIn = _signIn.copyWith(difficultAirwayRisk: v)),
          ),
          _buildDetailField(
            visible: _signIn.difficultAirwayRisk,
            controller: _airwayPlanCtrl,
            label: 'Difficult airway plan',
            hint: 'Equipment prepared and assistance available',
          ),
          _buildCheckTile(
            title: 'Risk of Blood Loss >500 mL (7 mL/kg in children)?',
            value: _signIn.bloodLossRisk,
            isRisk: true,
            onChanged: (v) => setState(() => _signIn = _signIn.copyWith(bloodLossRisk: v)),
          ),
          _buildDetailField(
            visible: _signIn.bloodLossRisk,
            controller: _bloodAccessCtrl,
            label: 'IV access & fluid/blood plan',
            hint: 'Access sited, cross-matched units, fluids planned',
          ),
        ],
      ),
    );
  }

  Widget _buildTimeOutForm() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF3B82F6).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              children: [
                Icon(LucideIcons.alertCircle, size: 16, color: Color(0xFF3B82F6)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Phase 2: Time Out — Conducted Before Skin Incision (with entire surgical team)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildCheckTile(
            title: 'Team Members Introduced Themselves by Name and Role',
            value: _timeOut.teamIntroduced,
            onChanged: (v) => setState(() => _timeOut = _timeOut.copyWith(teamIntroduced: v)),
          ),
          _buildCheckTile(
            title: 'Confirm Patient Identity, Procedure, and Incision Site',
            value: _timeOut.patientProcedureConfirmed,
            onChanged: (v) => setState(() => _timeOut = _timeOut.copyWith(patientProcedureConfirmed: v)),
          ),
          _buildCheckTile(
            title: 'Surgeon Reviews Anticipated Critical Events, Steps & Duration',
            value: _timeOut.surgeonCriticalReviewed,
            onChanged: (v) => setState(() => _timeOut = _timeOut.copyWith(surgeonCriticalReviewed: v)),
          ),
          _buildCheckTile(
            title: 'Anesthetist Reviews Patient-Specific Concerns & Resuscitation Plan',
            value: _timeOut.anesthesiaCriticalReviewed,
            onChanged: (v) => setState(() => _timeOut = _timeOut.copyWith(anesthesiaCriticalReviewed: v)),
          ),
          _buildCheckTile(
            title: 'Nursing Team Reviews Sterility Indicators & Equipment Availability',
            value: _timeOut.nurseSterilityReviewed,
            onChanged: (v) => setState(() => _timeOut = _timeOut.copyWith(nurseSterilityReviewed: v)),
          ),
          _buildCheckTile(
            title: 'Antibiotic Prophylaxis Given within the Last 60 Minutes',
            value: _timeOut.antibioticWithin60Min,
            onChanged: (v) => setState(() => _timeOut = _timeOut.copyWith(antibioticWithin60Min: v)),
          ),
          _buildDetailField(
            visible: _timeOut.antibioticWithin60Min,
            controller: _antibioticCtrl,
            label: 'Antibiotic given',
            hint: 'Drug, dose and time administered',
          ),
          _buildCheckTile(
            title: 'Essential Diagnostic Imaging Displayed in OR',
            value: _timeOut.imagingDisplayed,
            onChanged: (v) => setState(() => _timeOut = _timeOut.copyWith(imagingDisplayed: v)),
          ),
        ],
      ),
    );
  }

  Widget _buildSignOutForm() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              children: [
                Icon(LucideIcons.checkCircle2, size: 16, color: Color(0xFF10B981)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Phase 3: Sign Out — Conducted Before Patient Leaves Operating Room',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF047857)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildCheckTile(
            title: 'Nurse Verbally Confirms Recorded Name of the Procedure',
            value: _signOut.procedureConfirmed,
            onChanged: (v) => setState(() => _signOut = _signOut.copyWith(procedureConfirmed: v)),
          ),
          _buildDerivedCountsTile(),
          _buildCheckTile(
            title: 'Surgical Specimen Labeled Aloud (including patient name)',
            value: _signOut.specimenLabeled,
            onChanged: (v) => setState(() => _signOut = _signOut.copyWith(specimenLabeled: v)),
          ),
          _buildCheckTile(
            title: 'Any Equipment Malfunctions or Problems to Report?',
            value: _signOut.equipmentIssues,
            isRisk: true,
            onChanged: (v) => setState(() => _signOut = _signOut.copyWith(equipmentIssues: v)),
          ),
          _buildDetailField(
            visible: _signOut.equipmentIssues,
            controller: _equipmentIssuesCtrl,
            label: 'Equipment problem & action taken',
            hint: 'What failed, and how it was addressed or reported',
          ),
          _buildCheckTile(
            title: 'Key Concerns for Recovery and Post-Op Management Reviewed',
            value: _signOut.recoveryKeyConcernsReviewed,
            onChanged: (v) => setState(() => _signOut = _signOut.copyWith(recoveryKeyConcernsReviewed: v)),
          ),
        ],
      ),
    );
  }

  /// Consent as the record has it: not a tick, and not something this
  /// checklist can change.
  Widget _consentLine(BuildContext context) {
    final consent = _consent;
    if (consent == null) return const SizedBox.shrink();
    final record = consent.record;
    final text = consent.coverage.allows
        ? record!.summaryLine
        : '${consent.refusalFor('surgery')} Sign In cannot be completed '
              'until it is recorded.';
    return Padding(
      key: const Key('who-consent-line'),
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppInset(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(children: [ConsentBadge(consent)]),
            const SizedBox(height: AppSpacing.xs),
            Text(text, style: context.text.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _buildCheckTile({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool isRisk = false,
  }) {
    // A risk question answered "yes" is an alert, not a completed step, so it
    // must not be tinted the same green as the steps beside it.
    final accent = isRisk ? const Color(0xFFF59E0B) : const Color(0xFF10B981);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: value ? accent.withValues(alpha: 0.5) : Colors.grey.withValues(alpha: 0.25),
        ),
      ),
      child: CheckboxListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        title: Row(
          children: [
            if (isRisk) ...[
              Icon(
                value ? LucideIcons.alertTriangle : LucideIcons.shieldCheck,
                size: 14,
                color: value ? accent : Colors.grey,
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: value ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
        activeColor: accent,
        value: value,
        onChanged: (val) => onChanged(val ?? false),
      ),
    );
  }

  /// The count sheet as the nursing record actually holds it.
  PerioperativeNurseRecord? get _nurseRecord =>
      _surgeryCtrl.nurseRecordFor(widget.surgeryId);

  bool get _countsReconciled => _nurseRecord?.countsReconciled == true;

  /// Sign Out's counts item, read from the nursing count sheet rather than
  /// typed here.
  ///
  /// This used to be a free checkbox, so Sign Out could be signed off as
  /// "counts correct" while the reconciliation table showed a discrepancy —
  /// two records of the same fact, disagreeing. The count sheet is the record;
  /// this reports it.
  Widget _buildDerivedCountsTile() {
    final record = _nurseRecord;
    final documented = record?.countsData.isNotEmpty == true;
    final reconciled = _countsReconciled;

    final (Color accent, IconData icon, String status) = !documented
        ? (const Color(0xFF64748B), LucideIcons.fileQuestion,
            'No count sheet documented yet')
        : reconciled
            ? (const Color(0xFF10B981), LucideIcons.checkCircle2,
                'All ${record!.countsData.length} count items reconciled')
            : (const Color(0xFFEF4444), LucideIcons.alertTriangle,
                'Count discrepancy on the reconciliation table');

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: accent.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Instrument, Sponge, and Needle Counts are Correct & Reconciled',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$status — recorded on the Nursing Count tab, not here.',
                    style: TextStyle(
                      fontSize: 11,
                      color: accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Supporting detail for a flagged item. Shown only while the flag is set,
  /// and required before the checklist can be saved.
  Widget _buildDetailField({
    required bool visible,
    required TextEditingController controller,
    required String label,
    required String hint,
  }) {
    if (!visible) return const SizedBox.shrink();
    final showError =
        _validationAttempted && _trimmedOrNull(controller) == null;
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 4, bottom: 10),
      child: TextField(
        controller: controller,
        minLines: 2,
        maxLines: 3,
        style: const TextStyle(fontSize: 13),
        onChanged: (_) {
          if (_validationAttempted) setState(() {});
        },
        decoration: InputDecoration(
          labelText: '$label *',
          hintText: hint,
          errorText: showError ? 'Required once this item is flagged' : null,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

/// A flagged checklist item whose supporting detail has not been filled in.
class _MissingChecklistDetail {
  final int phaseIndex;
  final String message;

  const _MissingChecklistDetail(this.phaseIndex, this.message);
}

// ============================================================================
// 5. INTRAOPERATIVE ANESTHESIA RECORD MODAL DIALOG
// ============================================================================

class AnesthesiaRecordFormDialog extends StatefulWidget {
  final SurgicalAnesthesiaRecord? existingRecord;
  final String surgeryId;
  final String patientId;
  final String encounterId;
  final String defaultAnesthetist;

  const AnesthesiaRecordFormDialog({
    super.key,
    this.existingRecord,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    this.defaultAnesthetist = '',
  });

  static Future<bool?> show(
    BuildContext context, {
    SurgicalAnesthesiaRecord? existingRecord,
    required String surgeryId,
    required String patientId,
    required String encounterId,
    String defaultAnesthetist = '',
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AnesthesiaRecordFormDialog(
        existingRecord: existingRecord,
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
        defaultAnesthetist: defaultAnesthetist,
      ),
    );
  }

  @override
  State<AnesthesiaRecordFormDialog> createState() => _AnesthesiaRecordFormDialogState();
}

class _AnesthesiaRecordFormDialogState extends State<AnesthesiaRecordFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();

  final TextEditingController _anesthetistNameCtrl = TextEditingController();
  late String _asaGrade;
  late bool _isEmergency;
  late String _mallampatiClass;
  final TextEditingController _npoSolidsCtrl = TextEditingController();
  final TextEditingController _npoLiquidsCtrl = TextEditingController();
  late String _primaryTechnique;
  late String _airwayDevice;
  final TextEditingController _maintenanceAgentsCtrl = TextEditingController();
  final TextEditingController _crystalloidsCtrl = TextEditingController();
  final TextEditingController _colloidsCtrl = TextEditingController();
  final TextEditingController _bloodProductsCtrl = TextEditingController();
  final TextEditingController _eblCtrl = TextEditingController();
  final TextEditingController _urineOutputCtrl = TextEditingController();
  final TextEditingController _anesthesiaNotesCtrl = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final rec = widget.existingRecord;
    _anesthetistNameCtrl.text = rec?.anesthetistName ?? widget.defaultAnesthetist;
    _asaGrade = rec?.asaGrade ?? 'ASA I';
    _isEmergency = rec?.isEmergency ?? false;
    _mallampatiClass = rec?.mallampatiClass ?? 'Class I';
    _npoSolidsCtrl.text = rec?.npoHoursSolids?.toString() ?? '6';
    _npoLiquidsCtrl.text = rec?.npoHoursLiquids?.toString() ?? '2';
    _primaryTechnique = rec?.primaryTechnique ?? 'General Anesthesia (ETT)';
    _airwayDevice = rec?.airwayDevice ?? 'Endotracheal Tube';
    _maintenanceAgentsCtrl.text = rec?.maintenanceAgents ?? 'Sevoflurane, Fentanyl';
    _crystalloidsCtrl.text = rec?.crystalloidsMl.toString() ?? '1000';
    _colloidsCtrl.text = rec?.colloidsMl.toString() ?? '0';
    _bloodProductsCtrl.text = rec?.bloodProductsMl.toString() ?? '0';
    _eblCtrl.text = rec?.estimatedBloodLossMl.toString() ?? '100';
    _urineOutputCtrl.text = rec?.urineOutputMl.toString() ?? '150';
    _anesthesiaNotesCtrl.text = rec?.intraOpEvents ?? '';
  }

  @override
  void dispose() {
    _anesthetistNameCtrl.dispose();
    _npoSolidsCtrl.dispose();
    _npoLiquidsCtrl.dispose();
    _maintenanceAgentsCtrl.dispose();
    _crystalloidsCtrl.dispose();
    _colloidsCtrl.dispose();
    _bloodProductsCtrl.dispose();
    _eblCtrl.dispose();
    _urineOutputCtrl.dispose();
    _anesthesiaNotesCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      // Start from the existing record: this form shows a subset of the
      // anesthesia chart, and rebuilding it field-by-field reset the airway
      // detail, the induction/extubation times, attribution and the version
      // this edit was made against.
      final base = widget.existingRecord ??
          SurgicalAnesthesiaRecord(
            id: '',
            surgeryId: widget.surgeryId,
            patientId: widget.patientId,
            encounterId: widget.encounterId,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
      final updated = base.copyWith(
        asaGrade: _asaGrade,
        isEmergency: _isEmergency,
        mallampatiClass: _mallampatiClass,
        npoHoursSolids: int.tryParse(_npoSolidsCtrl.text),
        npoHoursLiquids: int.tryParse(_npoLiquidsCtrl.text),
        primaryTechnique: _primaryTechnique,
        airwayDevice: _airwayDevice,
        anesthetistName: _anesthetistNameCtrl.text.trim(),
        maintenanceAgents: _maintenanceAgentsCtrl.text.trim(),
        crystalloidsMl: int.tryParse(_crystalloidsCtrl.text) ?? 0,
        colloidsMl: int.tryParse(_colloidsCtrl.text) ?? 0,
        bloodProductsMl: int.tryParse(_bloodProductsCtrl.text) ?? 0,
        estimatedBloodLossMl: int.tryParse(_eblCtrl.text) ?? 0,
        urineOutputMl: int.tryParse(_urineOutputCtrl.text) ?? 0,
        intraOpEvents: _anesthesiaNotesCtrl.text.trim(),
        updatedAt: DateTime.now(),
      );

      final saved = await _surgeryCtrl.saveAnesthesiaRecord(updated);

      // Only report success if the record was actually written. The write is
      // refused for a closed case, a role without the permission, or a stale
      // version, and reporting "Saved" for those left the user believing an
      // entry existed that the dossier would never show.
      if (!saved) {
        if (mounted) setState(() => _isSaving = false);
        return;
      }

      if (mounted) {
        Navigator.of(context).pop(true);
        AppToast.snackbar(
          'Anesthesia Record Saved',
          'Intraoperative anesthesia record updated successfully.',
          backgroundColor: const Color(0xFF8B5CF6).withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Error',
          'Could not save anesthesia record: $e',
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
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 820),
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
                        color: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(LucideIcons.syringe, color: Color(0xFF8B5CF6), size: 20),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Intraoperative Anesthesia Record',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Pre-op risk grading, airway management, fluid balance & intraoperative vitals',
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

                // Form scrollable body
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Row 1: Anesthetist & Emergency
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _anesthetistNameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Anesthetist / Provider Name',
                                  prefixIcon: Icon(LucideIcons.user, size: 18),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: const Text('Emergency (E)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                subtitle: const Text('Add "E" suffix to ASA', style: TextStyle(fontSize: 11)),
                                value: _isEmergency,
                                activeThumbColor: Colors.red,
                                onChanged: (val) => setState(() => _isEmergency = val),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Row 2: ASA Grade & Mallampati
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _asaGrade,
                                decoration: const InputDecoration(
                                  labelText: 'ASA Physical Status',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  'ASA I',
                                  'ASA II',
                                  'ASA III',
                                  'ASA IV',
                                  'ASA V',
                                  'ASA VI',
                                ].map((a) => DropdownMenuItem(value: a, child: Text(a, style: const TextStyle(fontSize: 13)))).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _asaGrade = val);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _mallampatiClass,
                                decoration: const InputDecoration(
                                  labelText: 'Mallampati Airway Class',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  'Class I',
                                  'Class II',
                                  'Class III',
                                  'Class IV',
                                ].map((m) => DropdownMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 13)))).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _mallampatiClass = val);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _npoSolidsCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'NPO Solids (hrs)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _npoLiquidsCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'NPO Liquids (hrs)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Row 3: Technique & Airway
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _primaryTechnique,
                                decoration: const InputDecoration(
                                  labelText: 'Primary Anesthetic Technique',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  'General Anesthesia (ETT)',
                                  'General Anesthesia (LMA)',
                                  'Spinal Anesthesia',
                                  'Epidural Anesthesia',
                                  'Combined Spinal-Epidural',
                                  'Regional Nerve Block',
                                  'MAC / Procedural Sedation',
                                  'Local Infiltration Only',
                                ].map((t) => DropdownMenuItem(value: t, child: Text(t, style: const TextStyle(fontSize: 13)))).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _primaryTechnique = val);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _airwayDevice,
                                decoration: const InputDecoration(
                                  labelText: 'Airway Device',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  'Endotracheal Tube',
                                  'Laryngeal Mask Airway',
                                  'Face Mask / Oral Airway',
                                  'Tracheostomy',
                                  'Nasal Cannula / O2 Mask',
                                  'None / Spontaneous',
                                ].map((d) => DropdownMenuItem(value: d, child: Text(d, style: const TextStyle(fontSize: 13)))).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _airwayDevice = val);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Maintenance Agents
                        TextFormField(
                          controller: _maintenanceAgentsCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Maintenance Agents / Volatiles / Infusions',
                            hintText: 'e.g., Sevoflurane 2%, Propofol TCI, Fentanyl, Rocuronium',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Fluids Section Header
                        const Text(
                          'Intraoperative Fluid Intake & Output',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF8B5CF6)),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _crystalloidsCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Crystalloids (mL)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _colloidsCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Colloids (mL)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _bloodProductsCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Blood Products (mL)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _eblCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Est. Blood Loss (mL)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _urineOutputCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Urine Output (mL)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Intra-Op Notes
                        TextFormField(
                          controller: _anesthesiaNotesCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Intraoperative Events, Vitals Stability & Anesthesia Notes',
                            hintText: 'Hemodynamic events, vasopressors, blood gas values, emergence details...',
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
                      label: Text(_isSaving ? 'Saving...' : 'Save Anesthesia Record'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF8B5CF6),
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
      ),
    );
  }
}

// ============================================================================
// 6. OPERATIVE REPORT & PROCEDURES MODAL DIALOG
// ============================================================================

class OperativeReportFormDialog extends StatefulWidget {
  final SurgicalProcedure? primaryProcedure;
  final SurgeryActionOrder surgery;
  final String surgeryId;
  final String patientId;
  final String encounterId;

  const OperativeReportFormDialog({
    super.key,
    this.primaryProcedure,
    required this.surgery,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
  });

  static Future<bool?> show(
    BuildContext context, {
    SurgicalProcedure? primaryProcedure,
    required SurgeryActionOrder surgery,
    required String surgeryId,
    required String patientId,
    required String encounterId,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => OperativeReportFormDialog(
        primaryProcedure: primaryProcedure,
        surgery: surgery,
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
      ),
    );
  }

  @override
  State<OperativeReportFormDialog> createState() => _OperativeReportFormDialogState();
}

class _OperativeReportFormDialogState extends State<OperativeReportFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();

  final TextEditingController _procNameCtrl = TextEditingController();
  final TextEditingController _surgeonNameCtrl = TextEditingController();
  final TextEditingController _assistantNameCtrl = TextEditingController();
  final TextEditingController _preOpDiagCtrl = TextEditingController();
  final TextEditingController _postOpDiagCtrl = TextEditingController();
  final TextEditingController _findingsCtrl = TextEditingController();
  final TextEditingController _procedureDescriptionCtrl = TextEditingController();
  final TextEditingController _surgicalNotesCtrl = TextEditingController();
  final TextEditingController _postOpPlanCtrl = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.primaryProcedure;
    final s = widget.surgery;
    _procNameCtrl.text = (p != null && p.procedureName.isNotEmpty) ? p.procedureName : s.procedureName;
    _surgeonNameCtrl.text = (p != null && p.surgeonName != null && p.surgeonName!.isNotEmpty) ? p.surgeonName! : s.surgeonName;
    _assistantNameCtrl.text = p?.assistantName ?? s.assistantSurgeon ?? '';
    _preOpDiagCtrl.text = p?.preOpDiagnosis ?? s.preOpDiagnosis ?? '';
    _postOpDiagCtrl.text = p?.postOpDiagnosis ?? s.postOpDiagnosis ?? '';
    _findingsCtrl.text = p?.findings ?? s.findings ?? '';
    _procedureDescriptionCtrl.text = p?.procedureDescription ?? s.procedureDescription ?? '';
    _surgicalNotesCtrl.text = p?.surgicalNotes ?? s.surgicalNotes ?? '';
    _postOpPlanCtrl.text = p?.postOpPlan ?? s.postOpPlan ?? '';
  }

  @override
  void dispose() {
    _procNameCtrl.dispose();
    _surgeonNameCtrl.dispose();
    _assistantNameCtrl.dispose();
    _preOpDiagCtrl.dispose();
    _postOpDiagCtrl.dispose();
    _findingsCtrl.dispose();
    _procedureDescriptionCtrl.dispose();
    _surgicalNotesCtrl.dispose();
    _postOpPlanCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      final p = widget.primaryProcedure;
      if (p != null) {
        final updated = p.copyWith(
          procedureName: _procNameCtrl.text.trim().isNotEmpty ? _procNameCtrl.text.trim() : p.procedureName,
          surgeonName: _surgeonNameCtrl.text.trim().isNotEmpty ? _surgeonNameCtrl.text.trim() : p.surgeonName,
          assistantName: _assistantNameCtrl.text.trim(),
          preOpDiagnosis: _preOpDiagCtrl.text.trim(),
          postOpDiagnosis: _postOpDiagCtrl.text.trim(),
          findings: _findingsCtrl.text.trim(),
          procedureDescription: _procedureDescriptionCtrl.text.trim(),
          surgicalNotes: _surgicalNotesCtrl.text.trim(),
          postOpPlan: _postOpPlanCtrl.text.trim(),
        );
        await _surgeryCtrl.updateProcedure(updated);
      } else {
        await _surgeryCtrl.addProcedure(
          surgeryId: widget.surgeryId,
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          procedureName: _procNameCtrl.text.trim().isNotEmpty ? _procNameCtrl.text.trim() : 'Surgical Procedure',
          isPrimary: true,
          surgeonName: _surgeonNameCtrl.text.trim(),
          assistantName: _assistantNameCtrl.text.trim(),
          preOpDiagnosis: _preOpDiagCtrl.text.trim(),
          postOpDiagnosis: _postOpDiagCtrl.text.trim(),
          findings: _findingsCtrl.text.trim(),
          procedureDescription: _procedureDescriptionCtrl.text.trim(),
          surgicalNotes: _surgicalNotesCtrl.text.trim(),
          postOpPlan: _postOpPlanCtrl.text.trim(),
        );
      }

      if (mounted) {
        Navigator.of(context).pop(true);
        AppToast.snackbar(
          'Operative Report Saved',
          'Surgeon operative report updated successfully.',
          backgroundColor: const Color(0xFF3B82F6).withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Error',
          'Could not save operative report: $e',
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
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 860),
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
                      child: const Icon(LucideIcons.fileText, color: Color(0xFF3B82F6), size: 20),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Surgeon Operative Report',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Surgical procedure details, intra-op findings, technique & post-op instructions',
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

                // Body
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Procedure Name
                        TextFormField(
                          controller: _procNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Procedure Name *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (val) => (val == null || val.trim().isEmpty) ? 'Please enter procedure name' : null,
                        ),
                        const SizedBox(height: 14),

                        // Surgeons
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _surgeonNameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Lead Surgeon *',
                                  prefixIcon: Icon(LucideIcons.user, size: 18),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                validator: (val) => (val == null || val.trim().isEmpty) ? 'Please enter surgeon name' : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _assistantNameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Assistant Surgeon(s)',
                                  prefixIcon: Icon(LucideIcons.users, size: 18),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Diagnoses
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _preOpDiagCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Pre-operative Diagnosis',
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
                                  labelText: 'Post-operative Diagnosis',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Findings
                        TextFormField(
                          controller: _findingsCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Intraoperative Findings',
                            hintText: 'Tissue appearance, lesions, bleeding sources, anatomical anomalies...',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Operative Technique
                        TextFormField(
                          controller: _procedureDescriptionCtrl,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            labelText: 'Operative Technique & Procedure Description',
                            hintText: 'Incision, approach, dissection, resection/repair, hemostasis, closure technique...',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Surgical Notes
                        TextFormField(
                          controller: _surgicalNotesCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Intraoperative Surgical Notes & Specimen Handled',
                            hintText: 'Specimens sent for histology, frozen sections, implants inserted...',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Post-Op Plan
                        TextFormField(
                          controller: _postOpPlanCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Post-operative Plan, Orders & Drain Management',
                            hintText: 'Antibiotics, DVT prophylaxis, drain removal criteria, dressing changes, ward follow-up...',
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
                      label: Text(_isSaving ? 'Saving...' : 'Save Operative Report'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3B82F6),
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
      ),
    );
  }
}

// ============================================================================
// 7. PERIOPERATIVE NURSING MODAL DIALOG
// ============================================================================

class NursingRecordFormDialog extends StatefulWidget {
  final PerioperativeNurseRecord? existingRecord;
  final String surgeryId;
  final String patientId;
  final String encounterId;
  final List<SurgicalCountItem>? currentCounts;

  const NursingRecordFormDialog({
    super.key,
    this.existingRecord,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    this.currentCounts,
  });

  static Future<bool?> show(
    BuildContext context, {
    PerioperativeNurseRecord? existingRecord,
    required String surgeryId,
    required String patientId,
    required String encounterId,
    List<SurgicalCountItem>? currentCounts,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => NursingRecordFormDialog(
        existingRecord: existingRecord,
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
        currentCounts: currentCounts,
      ),
    );
  }

  @override
  State<NursingRecordFormDialog> createState() => _NursingRecordFormDialogState();
}

class _NursingRecordFormDialogState extends State<NursingRecordFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();

  final TextEditingController _scrubNurseCtrl = TextEditingController();
  final TextEditingController _circulatingNurseCtrl = TextEditingController();
  late String _patientPosition;
  late String _skinPrep;
  late String _woundClass;
  final TextEditingController _nurseNotesCtrl = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final rec = widget.existingRecord;
    _scrubNurseCtrl.text = rec?.scrubNurseName ?? '';
    _circulatingNurseCtrl.text = rec?.circulatingNurseName ?? '';
    _patientPosition = rec?.patientPosition ?? 'Supine';
    _skinPrep = rec?.skinPrepSolution ?? 'Chlorhexidine 2% in Alcohol';
    _woundClass = rec?.woundClassification ?? 'Class I (Clean)';
    _nurseNotesCtrl.text = rec?.nurseNotes ?? '';
  }

  @override
  void dispose() {
    _scrubNurseCtrl.dispose();
    _circulatingNurseCtrl.dispose();
    _nurseNotesCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      final counts = widget.currentCounts ??
          widget.existingRecord?.countsData ??
          PerioperativeNurseRecord.standardInitialCounts;
      // Start from the existing record so fields this form does not show
      // (drains, specimens, dressing, catheter, pad site, nurse ids,
      // attribution) survive the save.
      final base = widget.existingRecord ??
          PerioperativeNurseRecord.seed(
            surgeryId: widget.surgeryId,
            patientId: widget.patientId,
            encounterId: widget.encounterId,
          );
      final updated = base
          .copyWith(
            scrubNurseName: _scrubNurseCtrl.text.trim(),
            circulatingNurseName: _circulatingNurseCtrl.text.trim(),
            patientPosition: _patientPosition,
            skinPrepSolution: _skinPrep,
            woundClassification: _woundClass,
            nurseNotes: _nurseNotesCtrl.text.trim(),
          )
          .withCounts(counts);

      final saved = await _surgeryCtrl.saveNurseRecord(updated);

      // Only report success if the record was actually written. The write is
      // refused for a closed case, a role without the permission, or a stale
      // version, and reporting "Saved" for those left the user believing an
      // entry existed that the dossier would never show.
      if (!saved) {
        if (mounted) setState(() => _isSaving = false);
        return;
      }

      if (mounted) {
        Navigator.of(context).pop(true);
        AppToast.snackbar(
          'Nursing Record Saved',
          'Perioperative nursing setup and notes saved successfully.',
          backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.9),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Error',
          'Could not save nursing record: $e',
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
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 700),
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
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(LucideIcons.userCheck, color: Color(0xFF10B981), size: 20),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Perioperative Nursing Record',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Nursing personnel, patient positioning, skin antisepsis & wound classification',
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

                // Body
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Staff Row
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _scrubNurseCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Scrub Nurse Name',
                                  prefixIcon: Icon(LucideIcons.user, size: 18),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _circulatingNurseCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Circulating Nurse Name',
                                  prefixIcon: Icon(LucideIcons.userCheck, size: 18),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Position & Prep
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _patientPosition,
                                decoration: const InputDecoration(
                                  labelText: 'Patient Position',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  'Supine',
                                  'Prone',
                                  'Lateral (Left)',
                                  'Lateral (Right)',
                                  'Lithotomy',
                                  'Trendelenburg',
                                  'Reverse Trendelenburg',
                                  'Fowler / Semi-Fowler',
                                  'Jackknife',
                                ].map((p) => DropdownMenuItem(value: p, child: Text(p, style: const TextStyle(fontSize: 13)))).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _patientPosition = val);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _skinPrep,
                                decoration: const InputDecoration(
                                  labelText: 'Skin Prep Solution',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  'Chlorhexidine 2% in Alcohol',
                                  'Povidone-Iodine 10% Aqueous',
                                  'Alcohol 70% Isopropyl',
                                  'Aqueous Chlorhexidine 0.05%',
                                  'Sterile Saline Irrigation',
                                ].map((s) => DropdownMenuItem(value: s, child: Text(s, style: const TextStyle(fontSize: 13)))).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _skinPrep = val);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Wound Classification
                        DropdownButtonFormField<String>(
                          initialValue: _woundClass,
                          decoration: const InputDecoration(
                            labelText: 'Wound Classification',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            'Class I (Clean)',
                            'Class II (Clean-Contaminated)',
                            'Class III (Contaminated)',
                            'Class IV (Dirty-Infected)',
                          ].map((w) => DropdownMenuItem(value: w, child: Text(w, style: const TextStyle(fontSize: 13)))).toList(),
                          onChanged: (val) {
                            if (val != null) setState(() => _woundClass = val);
                          },
                        ),
                        const SizedBox(height: 14),

                        // Nursing Notes
                        TextFormField(
                          controller: _nurseNotesCtrl,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            labelText: 'Intraoperative Nursing Care Notes',
                            hintText: 'Skin integrity checks, warming blanket active, grounding pad placement, catheterization, drains...',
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
                      label: Text(_isSaving ? 'Saving...' : 'Save Nursing Record'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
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
      ),
    );
  }
}

// ============================================================================
// 8. COUNTS DISCREPANCY NOTE MODAL DIALOG
// ============================================================================

class CountsDiscrepancyDialog extends StatefulWidget {
  final String initialNote;
  final ValueChanged<String> onSave;

  const CountsDiscrepancyDialog({
    super.key,
    required this.initialNote,
    required this.onSave,
  });

  static Future<String?> show(
    BuildContext context, {
    required String initialNote,
    required ValueChanged<String> onSave,
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => CountsDiscrepancyDialog(
        initialNote: initialNote,
        onSave: onSave,
      ),
    );
  }

  @override
  State<CountsDiscrepancyDialog> createState() => _CountsDiscrepancyDialogState();
}

class _CountsDiscrepancyDialogState extends State<CountsDiscrepancyDialog> {
  late final TextEditingController _noteCtrl;

  @override
  void initState() {
    super.initState();
    _noteCtrl = TextEditingController(text: widget.initialNote);
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(LucideIcons.alertTriangle, color: Colors.orange, size: 20),
                  SizedBox(width: 10),
                  Text(
                    'Counts Discrepancy & Resolution',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const Divider(height: 20),
              const Text(
                'Document the search steps taken, wound exploration, team notification, and portable radiograph confirmation (if performed):',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Discrepancy & Resolution Notes',
                  hintText: 'e.g., Missing Ray-Tec sponge searched in cavity, found in kick bucket; count recounted and reconciled.',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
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
                    onPressed: () {
                      final note = _noteCtrl.text.trim();
                      widget.onSave(note);
                      Navigator.of(context).pop(note);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Save Note'),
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
// 9. EDIT COUNT ITEM MODAL DIALOG
// ============================================================================

class EditCountItemModalDialog extends StatefulWidget {
  final SurgicalCountItem item;
  final ValueChanged<SurgicalCountItem> onSave;
  final VoidCallback onDelete;

  const EditCountItemModalDialog({
    super.key,
    required this.item,
    required this.onSave,
    required this.onDelete,
  });

  static Future<void> show(
    BuildContext context, {
    required SurgicalCountItem item,
    required ValueChanged<SurgicalCountItem> onSave,
    required VoidCallback onDelete,
  }) {
    return showDialog(
      context: context,
      builder: (ctx) => EditCountItemModalDialog(
        item: item,
        onSave: onSave,
        onDelete: onDelete,
      ),
    );
  }

  @override
  State<EditCountItemModalDialog> createState() => _EditCountItemModalDialogState();
}

class _EditCountItemModalDialogState extends State<EditCountItemModalDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _initialCtrl;
  late final TextEditingController _addedCtrl;
  late final TextEditingController _finalCtrl;
  late bool _isCorrect;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.item.itemName);
    _initialCtrl = TextEditingController(text: '${widget.item.initialCount}');
    _addedCtrl = TextEditingController(text: '${widget.item.addedCount}');
    _finalCtrl = TextEditingController(text: '${widget.item.finalCount}');
    _isCorrect = widget.item.isCorrect;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _initialCtrl.dispose();
    _addedCtrl.dispose();
    _finalCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final initial = int.tryParse(_initialCtrl.text) ?? 0;
    final added = int.tryParse(_addedCtrl.text) ?? 0;
    final finalCount = int.tryParse(_finalCtrl.text) ?? 0;

    final updated = widget.item.copyWith(
      itemName: name,
      initialCount: initial,
      addedCount: added,
      finalCount: finalCount,
      isCorrect: _isCorrect,
    );
    widget.onSave(updated);
    Navigator.of(context).pop();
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
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Edit Count Item',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.trash2, color: Colors.red, size: 18),
                    tooltip: 'Delete Count Item',
                    onPressed: () {
                      widget.onDelete();
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
              const Divider(height: 20),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Item Name',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _initialCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Initial Count',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _addedCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Added',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _finalCtrl,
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
                    onPressed: _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Update Item'),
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

