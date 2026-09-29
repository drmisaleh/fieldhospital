import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/diagnosis_form_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../embedded_clinical_note_composer.dart';
import '../../../../../app/theme/app_theme.dart';

/// OPD SOAP note: the visit's progress note, written in the composer with
/// Subjective, Objective, Assessment and Plan as its sections.
class OpdSoapNoteSection extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<DiagnosisModel> diagnoses;
  final bool canEdit;

  const OpdSoapNoteSection({
    super.key,
    required this.encounter,
    required this.patient,
    this.diagnoses = const [],
    this.canEdit = true,
  });

  @override
  State<OpdSoapNoteSection> createState() => _OpdSoapNoteSectionState();
}

class _OpdSoapNoteSectionState extends State<OpdSoapNoteSection> {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            const Row(
              children: [
                Icon(
                  LucideIcons.fileSpreadsheet,
                  size: 18,
                  color: AppTheme.action,
                ),
                SizedBox(width: 8),
                Text(
                  'SOAP Consultation Note',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Diagnoses stay beside the note: the assessment section is
            // where they are reasoned about, the diagnosis record is where
            // they are coded.
            Row(
              children: [
                const Text(
                  'Diagnoses: ',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                Expanded(
                  child: widget.diagnoses.isEmpty
                      ? Text(
                          'No diagnosis logged yet',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade500,
                          ),
                        )
                      : Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: widget.diagnoses.map((d) {
                            return Chip(
                              avatar: const Icon(
                                LucideIcons.activity,
                                size: 12,
                                color: Color(0xFFEA580C),
                              ),
                              label: Text(
                                '${d.diagnosisName} (${d.icd10Code ?? "ICD"})',
                                style: const TextStyle(fontSize: 11),
                              ),
                              visualDensity: VisualDensity.compact,
                            );
                          }).toList(),
                        ),
                ),
                if (widget.canEdit)
                  TextButton.icon(
                    onPressed: () {
                      DiagnosisFormDialog.show(
                        context,
                        patientId: widget.patient.id,
                        encounterId: widget.encounter.id,
                      );
                    },
                    icon: const Icon(LucideIcons.plus, size: 13),
                    label: const Text('Add ICD Diagnosis'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),

            // The note itself: a progress note in the same composer as the
            // notes tab, with Subjective, Objective, Assessment and Plan as
            // its sections. It checkpoints as the clinician types and is
            // signed here, instead of being saved twice — once as a
            // progress note and once as a titled dump of the same text.
            EmbeddedClinicalNoteComposer(
              key: ValueKey('opd-soap-${widget.encounter.id}'),
              patientId: widget.patient.id,
              encounterId: widget.encounter.id,
              type: ClinicalEntryType.clinicalProgress,
              canEdit: widget.canEdit,
            ),
          ],
        ),
      ),
    );
  }
}
