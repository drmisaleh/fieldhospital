import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../workspace/widgets/patient_scope.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';

enum DocumentType {
  progressNote,
  consultationNote,
  dischargeSummary,
  referralLetter;

  String get displayName {
    switch (this) {
      case DocumentType.progressNote:
        return 'Progress Note';
      case DocumentType.consultationNote:
        return 'Consultation Note';
      case DocumentType.dischargeSummary:
        return 'Discharge Summary';
      case DocumentType.referralLetter:
        return 'Referral Letter';
    }
  }

  IconData get icon {
    switch (this) {
      case DocumentType.progressNote:
        return LucideIcons.fileText;
      case DocumentType.consultationNote:
        return LucideIcons.userCheck;
      case DocumentType.dischargeSummary:
        return LucideIcons.doorOpen;
      case DocumentType.referralLetter:
        return LucideIcons.send;
    }
  }
}

class GenerateDocumentDialog extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<ClinicalEntry> entries;

  const GenerateDocumentDialog({
    super.key,
    required this.encounter,
    required this.patient,
    required this.entries,
  });

  static Future<void> show({
    required BuildContext context,
    required ClinicalService encounter,
    required Patient patient,
    required List<ClinicalEntry> entries,
  }) async {
    return showDialog(
      context: context,
      builder: (context) => GenerateDocumentDialog(
        encounter: encounter,
        patient: patient,
        entries: entries,
      ),
    );
  }

  @override
  State<GenerateDocumentDialog> createState() => _GenerateDocumentDialogState();
}

class _GenerateDocumentDialogState extends State<GenerateDocumentDialog> {
  DocumentType _selectedType = DocumentType.progressNote;
  final DateFormat _dateFormatter = DateFormat('yyyy-MM-dd HH:mm');

  String _generateDocumentText() {
    switch (_selectedType) {
      case DocumentType.progressNote:
        return _buildProgressNote();
      case DocumentType.consultationNote:
        return _buildConsultationNote();
      case DocumentType.dischargeSummary:
        return _buildDischargeSummary();
      case DocumentType.referralLetter:
        return _buildReferralLetter();
    }
  }

  String _buildProgressNote() {
    final sb = StringBuffer();
    sb.writeln('=====================================================');
    sb.writeln('                 CLINICAL PROGRESS NOTE               ');
    sb.writeln('=====================================================');
    sb.writeln('Patient Name: ${widget.patient.name}');
    sb.writeln('National ID / Visit ID: ${widget.patient.nationalId} / ${widget.encounter.visitId ?? "N/A"}');
    sb.writeln('Age / Gender: ${widget.patient.ageFormatted} / ${widget.patient.gender.displayName}');
    sb.writeln('Encounter ID: ${widget.encounter.id} (${widget.encounter.type.displayName})');
    sb.writeln('Date & Time: ${_dateFormatter.format(widget.encounter.timestamp)}');
    sb.writeln('-----------------------------------------------------\n');

    final assessment = widget.entries
        .firstWhereOrNull((e) => e.type == ClinicalEntryType.initialAssessment && e.initialAssessment != null)
        ?.initialAssessment;

    sb.writeln('[ SUBJECTIVE ]');
    if (assessment != null) {
      sb.writeln('Chief Complaint: ${assessment.chiefComplaint}');
      sb.writeln('HPI: ${assessment.hpi}');
      if (assessment.pastMedicalHistory.isNotEmpty) {
        sb.writeln('Past History: ${assessment.pastMedicalHistory}');
      }
      // Always said: NKDA and not recorded are both things a reader needs.
      sb.writeln('Allergies: ${widget.patient.allergiesDisplay}');
    } else {
      sb.writeln('Chief Complaint: N/A');
    }
    sb.writeln('');

    sb.writeln('[ OBJECTIVE ]');
    if (assessment != null) {
      sb.writeln('General Appearance: ${assessment.physicalExam.generalAppearance}');
      sb.writeln('Vitals: ${assessment.physicalExam.vitalsReference ?? _formatVitals(widget.encounter)}');
      if (assessment.physicalExam.systemExam.isNotEmpty) {
        sb.writeln('System Exam:');
        assessment.physicalExam.systemExam.forEach((sys, val) {
          sb.writeln('  - $sys: $val');
        });
      }
    } else {
      sb.writeln('Vitals: ${_formatVitals(widget.encounter)}');
    }
    sb.writeln('');

    sb.writeln('[ ASSESSMENT / DIAGNOSES ]');
    final diags = widget.entries
        .where((e) => e.type == ClinicalEntryType.diagnosis && e.diagnosis != null)
        .map((e) => e.diagnosis!)
        .toList();

    if (diags.isNotEmpty) {
      for (final d in diags) {
        sb.writeln('• ${d.diagnosisName} ${d.icd10Code != null ? "(${d.icd10Code})" : ""} [${d.status.displayName} - ${d.priority.displayName}]');
        if (d.notes != null && d.notes!.isNotEmpty) {
          sb.writeln('   Notes: ${d.notes}');
        }
      }
    } else {
      sb.writeln('No active diagnoses documented.');
    }
    sb.writeln('');

    sb.writeln('[ PLAN & ORDERS ]');
    final plan = widget.entries
        .lastWhereOrNull((e) => e.type == ClinicalEntryType.planOrders && e.planOrders != null)
        ?.planOrders;

    if (plan != null) {
      if (plan.medications.isNotEmpty) {
        sb.writeln('Medication Orders:');
        for (final m in plan.medications) {
          sb.writeln('  - ${m.drug} ${m.dose} via ${m.route} (${m.frequency} x ${m.duration})');
        }
      }
      if (plan.investigations.labOrders.isNotEmpty) {
        sb.writeln('Lab Orders: ${plan.investigations.labOrders.join(", ")}');
      }
      if (plan.investigations.imagingOrders.isNotEmpty) {
        sb.writeln('Imaging Orders: ${plan.investigations.imagingOrders.join(", ")}');
      }
      if (plan.procedures.surgicalProcedures.isNotEmpty) {
        sb.writeln('Surgical Procedures: ${plan.procedures.surgicalProcedures.join(", ")}');
      }
      if (plan.nursingInstructions != null && plan.nursingInstructions!.isNotEmpty) {
        sb.writeln('Nursing Instructions: ${plan.nursingInstructions}');
      }
      if (plan.admissionDispositionPlan != null && plan.admissionDispositionPlan!.isNotEmpty) {
        sb.writeln('Disposition Plan: ${plan.admissionDispositionPlan}');
      }
    } else {
      sb.writeln('Treatment Plan: Standard supportive care.');
    }

    final cpNotes = widget.entries
        .where((e) => e.type == ClinicalEntryType.clinicalProgress && e.clinicalProgress != null)
        .toList();
    if (cpNotes.isNotEmpty) {
      sb.writeln('\n[ CLINICAL PROGRESS NOTES ]');
      for (final e in cpNotes) {
        final cp = e.clinicalProgress!;
        sb.writeln('Date: ${_dateFormatter.format(e.createdAt)} | Author: ${e.authorName} (${e.authorRole})');
        if (cp.patientCondition != null) sb.writeln('Condition: ${cp.patientCondition}');
        sb.writeln('S: ${cp.subjective}');
        sb.writeln('O: ${cp.objective}');
        sb.writeln('A: ${cp.assessment}');
        sb.writeln('P: ${cp.plan}');
        sb.writeln('---');
      }
    }

    final npNotes = widget.entries
        .where((e) => e.type == ClinicalEntryType.nurseProgress && e.nurseProgress != null)
        .toList();
    if (npNotes.isNotEmpty) {
      sb.writeln('\n[ NURSE PROGRESS NOTES ]');
      for (final e in npNotes) {
        final np = e.nurseProgress!;
        sb.writeln('Date: ${_dateFormatter.format(e.createdAt)} | Shift: ${np.shift} | Nurse: ${e.authorName}');
        if (np.patientCondition != null) sb.writeln('Condition: ${np.patientCondition}');
        sb.writeln('Assessment: ${np.nursingAssessment}');
        sb.writeln('Interventions: ${np.interventions}');
        if (np.vitalSignsSummary != null && np.vitalSignsSummary!.isNotEmpty) {
          sb.writeln('Vitals & I/O: ${np.vitalSignsSummary}');
        }
        sb.writeln('Handover: ${np.nursingPlanHandover}');
        sb.writeln('---');
      }
    }

    final gnNotes = widget.entries
        .where((e) => e.type == ClinicalEntryType.genericNote && e.genericNote != null)
        .toList();
    if (gnNotes.isNotEmpty) {
      sb.writeln('\n[ GENERIC & OTHER CLINICAL NOTES ]');
      for (final e in gnNotes) {
        final gn = e.genericNote!;
        sb.writeln('Date: ${_dateFormatter.format(e.createdAt)} | Title: ${gn.title} ${gn.category != null ? "(${gn.category})" : ""} | Author: ${e.authorName}');
        sb.writeln('Content: ${gn.content}');
        if (gn.attachments.isNotEmpty) {
          sb.writeln('Attachments: ${gn.attachments.length} document(s)/photo(s)');
        }
        sb.writeln('---');
      }
    }

    sb.writeln('\n=====================================================');
    return sb.toString();
  }

  String _buildConsultationNote() {
    final sb = StringBuffer();
    sb.writeln('=====================================================');
    sb.writeln('               SPECIALTY CONSULTATION NOTE           ');
    sb.writeln('=====================================================');
    sb.writeln('Patient Name: ${widget.patient.name}');
    sb.writeln('National ID: ${widget.patient.nationalId}');
    sb.writeln('Encounter ID: ${widget.encounter.id}');
    sb.writeln('Date: ${_dateFormatter.format(DateTime.now())}');
    sb.writeln('-----------------------------------------------------\n');

    final consults = widget.entries
        .where((e) => e.type == ClinicalEntryType.consultation && e.consultation != null)
        .toList();

    if (consults.isEmpty) {
      sb.writeln('No specialty consultations documented for this encounter.');
    } else {
      for (final entry in consults) {
        final c = entry.consultation!;
        sb.writeln('Specialty: ${c.specialty}');
        sb.writeln('Consultant: ${c.consultantName}');
        sb.writeln('Status: ${c.status.displayName}');
        sb.writeln('Requested By: ${entry.authorName} (${entry.authorRole})');
        sb.writeln('Reason for Consult: ${c.reasonForConsultation}');
        if (c.assessment != null && c.assessment!.isNotEmpty) {
          sb.writeln('Specialist Assessment: ${c.assessment}');
        }
        if (c.recommendations != null && c.recommendations!.isNotEmpty) {
          sb.writeln('Recommendations: ${c.recommendations}');
        }
        if (c.followUpRequired) {
          sb.writeln('Follow-up Details: ${c.followUpDetails ?? "Required"}');
        }
        sb.writeln('-----------------------------------------------------');
      }
    }

    return sb.toString();
  }

  String _buildDischargeSummary() {
    final sb = StringBuffer();
    sb.writeln('=====================================================');
    sb.writeln('                 PATIENT DISCHARGE SUMMARY           ');
    sb.writeln('=====================================================');
    sb.writeln('Patient Name: ${widget.patient.name}');
    sb.writeln('National ID / Visit ID: ${widget.patient.nationalId} / ${widget.encounter.visitId ?? "N/A"}');
    sb.writeln('Age / Gender: ${widget.patient.ageFormatted} / ${widget.patient.gender.displayName}');
    sb.writeln('Admission Date: ${_dateFormatter.format(widget.encounter.admissionDateTime ?? widget.encounter.timestamp)}');
    sb.writeln('Discharge Date: ${_dateFormatter.format(widget.encounter.dischargeDateTime ?? DateTime.now())}');
    sb.writeln('Disposition: ${widget.encounter.disposition?.displayName ?? "Discharged Home"}');
    sb.writeln('-----------------------------------------------------\n');

    sb.writeln('[ ADMISSION DIAGNOSIS & REASON ]');
    final assessment = widget.entries
        .firstWhereOrNull((e) => e.type == ClinicalEntryType.initialAssessment && e.initialAssessment != null)
        ?.initialAssessment;
    sb.writeln('Reason for Admission: ${assessment?.chiefComplaint ?? "N/A"}');
    sb.writeln('');

    sb.writeln('[ CONFIRMED DIAGNOSES ]');
    final diags = widget.entries
        .where((e) => e.type == ClinicalEntryType.diagnosis && e.diagnosis != null)
        .map((e) => e.diagnosis!)
        .toList();
    if (diags.isNotEmpty) {
      for (final d in diags) {
        sb.writeln('• ${d.diagnosisName} (${d.status.displayName})');
      }
    } else {
      sb.writeln('• N/A');
    }
    sb.writeln('');

    sb.writeln('[ PROCEDURES PERFORMED ]');
    final plan = widget.entries
        .lastWhereOrNull((e) => e.type == ClinicalEntryType.planOrders && e.planOrders != null)
        ?.planOrders;
    if (plan != null && (plan.procedures.surgicalProcedures.isNotEmpty || plan.procedures.bedsideProcedures.isNotEmpty)) {
      for (final p in [...plan.procedures.surgicalProcedures, ...plan.procedures.bedsideProcedures]) {
        sb.writeln('• $p');
      }
    } else {
      sb.writeln('None');
    }
    sb.writeln('');

    sb.writeln('[ DISCHARGE MEDICATIONS & INSTRUCTIONS ]');
    if (plan != null && plan.medications.isNotEmpty) {
      for (final m in plan.medications) {
        sb.writeln('• ${m.drug} ${m.dose} ${m.route} ${m.frequency} x ${m.duration}');
      }
    } else {
      sb.writeln('Continue home medications as prescribed.');
    }
    final followUp = plan?.followUpPlan;
    if (followUp != null && followUp.isNotEmpty) {
      sb.writeln('\nFollow-up Instructions: $followUp');
    }

    sb.writeln('\n=====================================================');
    return sb.toString();
  }

  String _buildReferralLetter() {
    final sb = StringBuffer();
    sb.writeln('=====================================================');
    sb.writeln('             FORMAL MEDICAL REFERRAL LETTER          ');
    sb.writeln('=====================================================');
    sb.writeln('Date: ${DateFormat('yyyy-MM-dd').format(DateTime.now())}');
    sb.writeln('To: Receiving Hospital / Specialist Team');
    sb.writeln('From: ${FacilityIdentity.currentName} Medical Team');
    sb.writeln('-----------------------------------------------------\n');

    sb.writeln('PATIENT INFORMATION:');
    sb.writeln('Name: ${widget.patient.name}');
    sb.writeln('National ID / Visit ID: ${widget.patient.nationalId} / ${widget.encounter.visitId ?? "N/A"}');
    sb.writeln('DOB / Age: ${DateFormat('yyyy-MM-dd').format(widget.patient.dateOfBirth)} (${widget.patient.ageFormatted})');
    sb.writeln('Gender: ${widget.patient.gender.displayName}');
    sb.writeln('');

    final assessment = widget.entries
        .firstWhereOrNull((e) => e.type == ClinicalEntryType.initialAssessment && e.initialAssessment != null)
        ?.initialAssessment;

    sb.writeln('REASON FOR REFERRAL:');
    sb.writeln(widget.encounter.referredHospitalName != null
        ? 'Referral to ${widget.encounter.referredHospitalName} for higher level of specialized care.'
        : 'Specialist consultation and further management.');
    sb.writeln('');

    sb.writeln('CLINICAL SUMMARY:');
    sb.writeln('Chief Complaint: ${assessment?.chiefComplaint ?? "N/A"}');
    if (assessment != null) {
      sb.writeln('History of Present Illness: ${assessment.hpi}');
      sb.writeln('Current Vitals: ${assessment.physicalExam.vitalsReference ?? _formatVitals(widget.encounter)}');
    } else {
      sb.writeln('Current Vitals: ${_formatVitals(widget.encounter)}');
    }
    sb.writeln('');

    sb.writeln('DIAGNOSIS:');
    sb.writeln('Under evaluation');
    sb.writeln('');

    sb.writeln('Thank you for providing ongoing care for this patient.');
    sb.writeln('\nSincerely,\n${FacilityIdentity.currentName} Medical Staff');
    sb.writeln('=====================================================');
    return sb.toString();
  }

  String _formatVitals(ClinicalService enc) {
    final vitals = PatientScope.sessionFor(widget.patient.id).selectedEncounterVitals;
    if (vitals.isEmpty) return 'BP: N/A, HR: N/A, Temp: N/A°C, Wt: N/Akg';
    final v = vitals.first;
    return 'BP: ${v.bloodPressure ?? "N/A"}, HR: ${v.heartRate ?? "N/A"}, Temp: ${v.temperature ?? "N/A"}°C, Wt: ${v.weight ?? "N/A"}kg';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final docText = _generateDocumentText();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 750, maxHeight: 800),
        child: Column(
          children: [
            // HEADER
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.fileText, color: Color(0xFF6366F1), size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Generate Clinical Document',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          'Automated document compilation for ${widget.patient.name}',
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                          ),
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
            ),

            // DOCUMENT TYPE SELECTOR
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: DocumentType.values.map((type) {
                    final isSelected = _selectedType == type;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        selected: isSelected,
                        showCheckmark: false,
                        avatar: Icon(type.icon, size: 16, color: isSelected ? Colors.white : const Color(0xFF6366F1)),
                        label: Text(type.displayName),
                        color: AppChip.fill(context, selected: const Color(0xFF6366F1)),
                        labelStyle: TextStyle(
                          color: isSelected ? Colors.white : (isDark ? Colors.grey[300] : const Color(0xFF334155)),
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        ),
                        onSelected: (_) => setState(() => _selectedType = type),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),

            // DOCUMENT PREVIEW CONTAINER
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(20),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    docText,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      height: 1.4,
                      color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
                    ),
                  ),
                ),
              ),
            ),

            // FOOTER ACTIONS
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: docText));
                      AppToast.snackbar('Copied', 'Document text copied to clipboard', snackPosition: SnackPosition.BOTTOM);
                    },
                    icon: const Icon(LucideIcons.copy, size: 16),
                    label: const Text('Copy to Clipboard'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
