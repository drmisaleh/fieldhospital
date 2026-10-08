import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/discharge_encounter_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../app/theme/app_theme.dart';

/// ER Fast Disposition Action Bar: provides immediate, high-contrast disposition
/// routing for emergency patients: Ward Admission, Emergency OR, Transfer,
/// Discharge Home, or Deceased.
class ErFastDispositionBar extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  const ErFastDispositionBar({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
  });

  @override
  State<ErFastDispositionBar> createState() => _ErFastDispositionBarState();
}

class _ErFastDispositionBarState extends State<ErFastDispositionBar> {
  bool _isProcessing = false;

  Future<void> _setDisposition({
    required EncounterDisposition disposition,
    required String label,
    required IconData icon,
    required Color color,
    String? defaultNotes,
  }) async {
    if (_isProcessing) return;

    final notesCtrl = TextEditingController(text: defaultNotes ?? '');

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 8),
            Text('Set Disposition: $label', style: const TextStyle(fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirm ER disposition for ${widget.patient.name}:\n\nDestination: $label',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Handover / Disposition Notes (Optional)',
                hintText: 'e.g. Bed 4 Ward A, Urgent lap for hemoperitoneum...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              maxLines: 2,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm Disposition'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isProcessing = true);
    try {
      final patientCtrl = Get.find<PatientController>();
      final updated = widget.encounter.copyWith(
        disposition: disposition,
        dischargeDateTime: (disposition == EncounterDisposition.dischargeHome ||
                disposition == EncounterDisposition.deceased)
            ? DateTime.now()
            : widget.encounter.dischargeDateTime,
      );

      await patientCtrl.updateEncounter(updated, before: widget.encounter);

      if (mounted) {
        AppToast.snackbar(
          'Disposition Updated',
          '${widget.patient.name} set to $label',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Disposition Error',
          'Failed to record disposition: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentDisp = widget.encounter.disposition;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.arrowRightCircle, size: 16, color: AppTheme.action),
                  const SizedBox(width: 8),
                  const Text(
                    'ER Disposition Station',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                  if (currentDisp != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.action.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Current: ${currentDisp.displayName}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.action,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Text(
                'Rapid Emergency Routing',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Action Buttons Row
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // Admit to Ward
              ElevatedButton.icon(
                onPressed: widget.canEdit && !_isProcessing
                    ? () => _setDisposition(
                          disposition: EncounterDisposition.inpatientAdmission,
                          label: 'Admit to Inpatient Ward',
                          icon: LucideIcons.bed,
                          color: const Color(0xFF2563EB),
                        )
                    : null,
                icon: const Icon(LucideIcons.bed, size: 15),
                label: const Text('Admit to Ward'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),

              // Emergency OR
              ElevatedButton.icon(
                onPressed: widget.canEdit && !_isProcessing
                    ? () => _setDisposition(
                          disposition: EncounterDisposition.inpatientAdmission,
                          label: 'Emergency Operating Room (OR)',
                          icon: LucideIcons.scissors,
                          color: const Color(0xFFDC2626),
                          defaultNotes: 'Urgent Surgical Intervention in Emergency OT',
                        )
                    : null,
                icon: const Icon(LucideIcons.scissors, size: 15),
                label: const Text('Emergency OR'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),

              // Transfer / Refer
              ElevatedButton.icon(
                onPressed: widget.canEdit && !_isProcessing
                    ? () => _setDisposition(
                          disposition: EncounterDisposition.referToHospital,
                          label: 'External Hospital Transfer / Referral',
                          icon: LucideIcons.share2,
                          color: const Color(0xFF7C3AED),
                        )
                    : null,
                icon: const Icon(LucideIcons.share2, size: 15),
                label: const Text('Transfer / Refer'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),

              // Discharge Home
              ElevatedButton.icon(
                onPressed: widget.canEdit && !_isProcessing
                    ? () => DischargeEncounterDialog.begin(
                          context,
                          encounter: widget.encounter,
                          patient: widget.patient,
                        )
                    : null,
                icon: const Icon(LucideIcons.home, size: 15),
                label: const Text('Discharge Home'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),

              // Deceased
              OutlinedButton.icon(
                onPressed: widget.canEdit && !_isProcessing
                    ? () => _setDisposition(
                          disposition: EncounterDisposition.deceased,
                          label: 'Deceased / Morgue',
                          icon: LucideIcons.skull,
                          color: Colors.grey.shade800,
                        )
                    : null,
                icon: const Icon(LucideIcons.skull, size: 14),
                label: const Text('Deceased'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
                  side: BorderSide(
                    color: isDark ? Colors.grey.shade600 : Colors.grey.shade400,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
