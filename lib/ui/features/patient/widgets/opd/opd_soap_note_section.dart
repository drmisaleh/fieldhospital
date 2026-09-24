import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/diagnosis_form_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../smart_tools/smart_text_editing_controller.dart';
import '../smart_tools/clinical_copy_forward_dialog.dart';

/// OPD SOAP Note Section: Single-page linear documentation capturing
/// Subjective, Objective, Assessment, and Plan for outpatient visits.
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
  late final TextEditingController _subjectiveCtrl;
  late final TextEditingController _objectiveCtrl;
  late final TextEditingController _assessmentCtrl;
  late final TextEditingController _planCtrl;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    // SOAP is the narrative this whole markdown effort exists for, so these
    // four get styled as they are typed like the composer's sections do.
    // SmartTextEditingController is a TextEditingController, so nothing else
    // in this form has to know.
    _subjectiveCtrl = SmartTextEditingController();
    _objectiveCtrl = SmartTextEditingController();
    _assessmentCtrl = SmartTextEditingController();
    _planCtrl = SmartTextEditingController();
  }

  @override
  void dispose() {
    _subjectiveCtrl.dispose();
    _objectiveCtrl.dispose();
    _assessmentCtrl.dispose();
    _planCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveSoapNote() async {
    final s = _subjectiveCtrl.text.trim();
    final o = _objectiveCtrl.text.trim();
    final a = _assessmentCtrl.text.trim();
    final p = _planCtrl.text.trim();

    if (s.isEmpty && o.isEmpty && a.isEmpty && p.isEmpty) {
      AppToast.snackbar(
        'Nothing to Save',
        'Please enter consultation notes before saving',
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final authCtrl = Get.find<AuthController>();
      final patientCtrl = Get.find<PatientController>();

      final fullNote =
          '''
[SUBJECTIVE]
${s.isNotEmpty ? s : 'Not recorded'}

[OBJECTIVE]
${o.isNotEmpty ? o : 'Not recorded'}

[ASSESSMENT]
${a.isNotEmpty ? a : 'Not recorded'}

[PLAN]
${p.isNotEmpty ? p : 'Not recorded'}
''';

      final entry = ClinicalEntry(
        id: '',
        patientId: widget.patient.id,
        encounterId: widget.encounter.id,
        type: ClinicalEntryType.clinicalProgress,
        authorId: authCtrl.user.value?.uid ?? '',
        authorName: authCtrl.user.value?.name ?? '',
        authorRole:
            authCtrl.user.value?.roleDisplayName ??
            authCtrl.user.value?.role ??
            'Clinician',
        createdAt: DateTime.now(),
        clinicalProgress: ClinicalProgressNoteData(
          subjective: s,
          objective: o,
          assessment: a,
          plan: p,
          patientCondition: 'Stable',
        ),
        genericNote: GenericNoteData(
          title: s.isNotEmpty ? 'OPD SOAP: $s' : 'OPD Consultation Note',
          content: fullNote,
          category: 'OPD Consultation',
        ),
      );

      await patientCtrl.addClinicalEntry(entry);
      if (mounted) {
        AppToast.snackbar(
          'SOAP Note Saved',
          'Outpatient consultation recorded for ${widget.patient.name}',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Error Saving',
          'Could not record SOAP note: $e',
          backgroundColor: Colors.red,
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(
                      LucideIcons.fileSpreadsheet,
                      size: 18,
                      color: Color(0xFF2563EB),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Structured SOAP Consultation',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                if (widget.canEdit)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(LucideIcons.copy, size: 14),
                        label: const Text('Import Context'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF2563EB),
                          side: const BorderSide(color: Color(0xFF2563EB)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          textStyle: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final draft = await ClinicalCopyForwardDialog.show(
                            context: context,
                            patient: widget.patient,
                            currentEncounterId: widget.encounter.id,
                          );
                          if (draft != null) {
                            final p = draft.draft.payload;
                            if (p['subjective'] != null || p['hpi'] != null) {
                              _subjectiveCtrl.text =
                                  (p['subjective'] ?? p['hpi'])?.toString() ??
                                      '';
                            }
                            if (p['assessment'] != null ||
                                p['initialImpression'] != null) {
                              _assessmentCtrl.text =
                                  (p['assessment'] ?? p['initialImpression'])
                                          ?.toString() ??
                                      '';
                            }
                            if (p['plan'] != null) {
                              _planCtrl.text = p['plan']?.toString() ?? '';
                            }
                            AppToast.success(
                              'Imported',
                              'Clinical context loaded into SOAP note',
                            );
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _isSaving ? null : _saveSoapNote,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(LucideIcons.save, size: 14),
                        label: const Text('Save Note'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          textStyle: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // S - Subjective
            _buildSoapField(
              letter: 'S',
              title: 'Subjective (Reason for Visit & History)',
              hintText:
                  'Presenting symptoms, duration, history of presenting illness, functional complaint...',
              controller: _subjectiveCtrl,
              badgeColor: const Color(0xFF2563EB),
              lines: 2,
            ),
            const SizedBox(height: 12),

            // O - Objective
            _buildSoapField(
              letter: 'O',
              title: 'Objective (Physical Examination & Vital Review)',
              hintText:
                  'Clinical examination observations, palpation, auscultation, wound inspection...',
              controller: _objectiveCtrl,
              badgeColor: const Color(0xFF10B981),
              lines: 2,
            ),
            const SizedBox(height: 12),

            // A - Assessment
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        _buildBadge('A', const Color(0xFFEA580C)),
                        const SizedBox(width: 8),
                        const Text(
                          'Assessment & Working Diagnosis',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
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
                if (widget.diagnoses.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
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
                ],
                const SizedBox(height: 6),
                TextFormField(
                  controller: _assessmentCtrl,
                  enabled: widget.canEdit,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText:
                        'Clinical impression, differential diagnoses, progression since last visit...',
                    border: OutlineInputBorder(),
                    isDense: true,
                    contentPadding: EdgeInsets.all(10),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // P - Plan
            _buildSoapField(
              letter: 'P',
              title: 'Plan (Management, Counseling & Instructions)',
              hintText:
                  'Treatment rationale, medication instructions, lifestyle advice, when to return immediately...',
              controller: _planCtrl,
              badgeColor: const Color(0xFF7C3AED),
              lines: 2,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSoapField({
    required String letter,
    required String title,
    required String hintText,
    required TextEditingController controller,
    required Color badgeColor,
    int lines = 2,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _buildBadge(letter, badgeColor),
            const SizedBox(width: 8),
            Text(
              title,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          enabled: widget.canEdit,
          maxLines: lines,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            hintText: hintText,
            border: const OutlineInputBorder(),
            isDense: true,
            contentPadding: const EdgeInsets.all(10),
          ),
        ),
      ],
    );
  }

  Widget _buildBadge(String letter, Color color) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        letter,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }
}
