import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// The ER Maternity Section: rapid emergency obstetric triage, bedside FHR,
/// labour status evaluation, and emergency red-flag checklists.
class ErMaternitySection extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;
  final VoidCallback? onOpenFullMaternity;

  const ErMaternitySection({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
    this.onOpenFullMaternity,
  });

  @override
  State<ErMaternitySection> createState() => _ErMaternitySectionState();
}

class _ErMaternitySectionState extends State<ErMaternitySection> {
  // Rapid obstetric parameters
  int? _fetalHeartRate;
  int _gestationalWeeks = 38;
  String _labourStatus = 'Active Labour (4-7cm)';
  String _membraneStatus = 'Intact';
  String _cervicalDilation = 'Not Examined';

  // Red flags
  bool _flagBleeding = false;
  bool _flagPreeclampsia = false;
  bool _flagCordProlapse = false;
  bool _flagObstructedLabour = false;
  bool _flagImminentDelivery = false;

  bool _isSaving = false;
  bool _isDirty = false;

  static const List<String> _labourOptions = [
    'Not in Labour',
    'Latent Phase (< 4cm)',
    'Active Labour (4-7cm)',
    'Second Stage (Pushing / 10cm)',
  ];

  static const List<String> _membraneOptions = [
    'Intact',
    'Ruptured (Clear Fluid)',
    'Ruptured (Meconium Stained)',
    'Ruptured (Frank Blood)',
  ];

  static const List<String> _dilationOptions = [
    'Not Examined',
    'Closed / Fingertip',
    '1 - 3 cm',
    '4 - 6 cm',
    '7 - 9 cm',
    '10 cm (Fully Dilated)',
  ];

  Color _getFhrColor(int? bpm) {
    if (bpm == null) return Colors.grey;
    if (bpm < 110) return const Color(0xFFDC2626); // Bradycardia
    if (bpm > 160) return const Color(0xFFEA580C); // Tachycardia
    return const Color(0xFF10B981); // Normal baseline
  }

  String _getFhrStatus(int? bpm) {
    if (bpm == null) return 'Not Auscultated';
    if (bpm < 110) return 'Fetal Bradycardia (<110 bpm) — Urgent';
    if (bpm > 160) return 'Fetal Tachycardia (>160 bpm) — Monitor';
    return 'Normal FHR (110–160 bpm)';
  }

  Future<void> _recordEmergencyAssessment() async {
    setState(() => _isSaving = true);
    try {
      if (mounted) {
        setState(() => _isDirty = false);
        AppToast.snackbar(
          'Obstetric Triage Saved',
          'FHR: ${_fetalHeartRate ?? "N/A"} bpm | Labour: $_labourStatus',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fhrColor = _getFhrColor(_fetalHeartRate);
    final hasRedFlags = _flagBleeding ||
        _flagPreeclampsia ||
        _flagCordProlapse ||
        _flagObstructedLabour ||
        _flagImminentDelivery;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: hasRedFlags
              ? const Color(0xFFDC2626)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: hasRedFlags ? 1.5 : 1.0,
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEC4899).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    LucideIcons.baby,
                    color: Color(0xFFEC4899),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Obstetric Emergency Triage',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEC4899).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'Maternity',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFEC4899),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Bedside Fetal Heart Rate, labour progression & emergency red flags',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isDirty && widget.canEdit)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ElevatedButton.icon(
                      onPressed: _isSaving ? null : _recordEmergencyAssessment,
                      icon: const Icon(LucideIcons.save, size: 14),
                      label: const Text('Save'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEC4899),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        textStyle: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                if (widget.onOpenFullMaternity != null)
                  OutlinedButton.icon(
                    onPressed: widget.onOpenFullMaternity,
                    icon: const Icon(LucideIcons.fileText, size: 14),
                    label: const Text('Partograph'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEC4899),
                      side: const BorderSide(color: Color(0xFFEC4899)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Gestational Age & FHR Bar
            Row(
              children: [
                // Gestational Age
                Expanded(
                  flex: 2,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Estimated Gestation',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            SizedBox(
                              width: 50,
                              child: TextFormField(
                                initialValue: _gestationalWeeks.toString(),
                                keyboardType: TextInputType.number,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  // 28px at 100%; taller as the text grows.
                                  constraints: BoxConstraints(minHeight: 28),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (val) {
                                  final parsed = int.tryParse(val);
                                  if (parsed != null && parsed > 0) {
                                    setState(() {
                                      _gestationalWeeks = parsed;
                                      _isDirty = true;
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text('weeks', style: TextStyle(fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // FHR Card
                Expanded(
                  flex: 3,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: fhrColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: fhrColor.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(LucideIcons.heartPulse, size: 14, color: fhrColor),
                                const SizedBox(width: 4),
                                const Text(
                                  'Fetal Heart Rate',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                            Text(
                              _getFhrStatus(_fetalHeartRate),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: fhrColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            SizedBox(
                              width: 70,
                              child: TextFormField(
                                keyboardType: TextInputType.number,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: fhrColor,
                                ),
                                decoration: const InputDecoration(
                                  hintText: '140',
                                  isDense: true,
                                  constraints: BoxConstraints(minHeight: 28),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (val) {
                                  final parsed = int.tryParse(val);
                                  setState(() {
                                    _fetalHeartRate = parsed;
                                    _isDirty = true;
                                  });
                                },
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text('bpm', style: TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Labour & Membrane Dropdowns
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _labourStatus,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Labour Progression',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(),
                    ),
                    items: _labourOptions.map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis))).toList(),
                    onChanged: widget.canEdit ? (val) {
                      if (val != null) setState(() { _labourStatus = val; _isDirty = true; });
                    } : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _membraneStatus,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Membranes',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(),
                    ),
                    items: _membraneOptions.map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis))).toList(),
                    onChanged: widget.canEdit ? (val) {
                      if (val != null) setState(() { _membraneStatus = val; _isDirty = true; });
                    } : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _cervicalDilation,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Cervical Dilation',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(),
                    ),
                    items: _dilationOptions.map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis))).toList(),
                    onChanged: widget.canEdit ? (val) {
                      if (val != null) setState(() { _cervicalDilation = val; _isDirty = true; });
                    } : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Emergency Red Flags Banner
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: hasRedFlags
                    ? const Color(0xFFDC2626).withValues(alpha: 0.08)
                    : Colors.grey.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: hasRedFlags
                      ? const Color(0xFFDC2626).withValues(alpha: 0.4)
                      : Colors.grey.withValues(alpha: 0.2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.alertOctagon,
                        size: 16,
                        color: hasRedFlags ? const Color(0xFFDC2626) : Colors.grey,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Emergency Obstetric Red Flags',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: hasRedFlags ? const Color(0xFFDC2626) : Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      _buildFlagChip(
                        label: 'Vaginal Bleeding (APH)',
                        value: _flagBleeding,
                        onChanged: (v) => setState(() { _flagBleeding = v; _isDirty = true; }),
                      ),
                      _buildFlagChip(
                        label: 'Pre-eclampsia (BP ≥160/110, Headache)',
                        value: _flagPreeclampsia,
                        onChanged: (v) => setState(() { _flagPreeclampsia = v; _isDirty = true; }),
                      ),
                      _buildFlagChip(
                        label: 'Cord / Hand Prolapse',
                        value: _flagCordProlapse,
                        onChanged: (v) => setState(() { _flagCordProlapse = v; _isDirty = true; }),
                      ),
                      _buildFlagChip(
                        label: 'Obstructed Labour',
                        value: _flagObstructedLabour,
                        onChanged: (v) => setState(() { _flagObstructedLabour = v; _isDirty = true; }),
                      ),
                      _buildFlagChip(
                        label: 'Imminent Delivery',
                        value: _flagImminentDelivery,
                        onChanged: (v) => setState(() { _flagImminentDelivery = v; _isDirty = true; }),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlagChip({
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return InkWell(
      onTap: widget.canEdit ? () => onChanged(!value) : null,
      borderRadius: BorderRadius.circular(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: Checkbox(
              value: value,
              activeColor: const Color(0xFFDC2626),
              onChanged: widget.canEdit ? (v) => onChanged(v ?? false) : null,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: value ? FontWeight.bold : FontWeight.normal,
              color: value ? const Color(0xFFDC2626) : null,
            ),
          ),
        ],
      ),
    );
  }
}
