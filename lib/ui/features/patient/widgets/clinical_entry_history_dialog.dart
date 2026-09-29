import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:get/get.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_note_version.dart';
import '../../../../data/services/database_service.dart';
import 'encounter/timeline/encounter_clinical_entry_card.dart'
    show getEffectiveClinicalDocument;
import 'smart_tools/clinical_markdown_view.dart';

class ClinicalEntryHistoryDialog extends StatelessWidget {
  final ClinicalEntry entry;

  /// The note's committed versions, oldest first, as
  /// `clinical_note_versions` recorded them. Empty when the trail could not
  /// be read — see [show].
  final List<ClinicalNoteVersion> versions;

  const ClinicalEntryHistoryDialog({
    super.key,
    required this.entry,
    this.versions = const [],
  });

  /// Reads the version trail, then opens the dialog.
  ///
  /// The history used to travel on the note itself, as
  /// `ClinicalEntry.editHistory`. 20260923300000 moved it to a table only the
  /// database writes, so it has to be fetched — which also means it can fail.
  /// A failure opens the dialog on the live version alone rather than not
  /// opening it: a clinician asking what a note says now is better served by
  /// an answer with a caveat than by a dialog that does not appear.
  static Future<void> show({
    required BuildContext context,
    required ClinicalEntry entry,
  }) async {
    var versions = <ClinicalNoteVersion>[];
    if (Get.isRegistered<DatabaseService>()) {
      try {
        versions =
            await Get.find<DatabaseService>().getClinicalNoteVersions(entry);
      } catch (_) {
        versions = const [];
      }
    }
    if (!context.mounted) return;
    return showDialog(
      context: context,
      builder: (context) =>
          ClinicalEntryHistoryDialog(entry: entry, versions: versions),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final DateFormat formatter = DateFormat('MMM dd, yyyy • HH:mm');

    // Each version rebuilds the note as it stood, so the snapshots render
    // with the same widgets the live note does. An unreadable trail falls
    // back to the live note alone.
    final allVersions = versions.isEmpty
        ? [entry]
        : versions.map((v) => v.snapshot).toList();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700, maxHeight: 750),
        child: Column(
          children: [
            // HEADER
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: entry.type.color.withValues(alpha: isDark ? 0.2 : 0.1),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                border: Border(
                  bottom: BorderSide(
                    color: entry.type.color.withValues(alpha: 0.3),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: entry.type.color.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(LucideIcons.history, color: entry.type.color, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Audit History & Version Log',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          '${entry.entryTitle} • ID: ${entry.id} • Total ${allVersions.length} Version(s)',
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

            // VERSION TIMELINE LIST
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(20),
                itemCount: allVersions.length,
                separatorBuilder: (context, index) => const SizedBox(height: 16),
                itemBuilder: (context, index) {
                  final item = allVersions[index];
                  final isLatest = index == allVersions.length - 1;

                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isLatest
                            ? entry.type.color
                            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        width: isLatest ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // BADGE & METADATA ROW
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isLatest ? entry.type.color : Colors.grey[600],
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                isLatest ? 'v${item.version} (Active Current)' : 'v${item.version}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item.authorName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            Text(
                              formatter.format(item.updatedAt ?? item.createdAt),
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.grey[400] : Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // ROLE & DEPARTMENT
                        Row(
                          children: [
                            Icon(LucideIcons.userCheck, size: 14, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                            const SizedBox(width: 6),
                            Text(
                              'Author ID: ${item.authorId} • Role: ${item.authorRole} ${item.authorDepartment != null ? "(${item.authorDepartment})" : ""}',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.grey[400] : Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(height: 1),
                        const SizedBox(height: 12),

                        // CONTENT SNAPSHOT
                        _buildVersionContentSnapshot(context, item, isDark),
                      ],
                    ),
                  );
                },
              ),
            ),

            // FOOTER
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close Audit Log'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVersionContentSnapshot(BuildContext context, ClinicalEntry item, bool isDark) {
    switch (item.type) {
      case ClinicalEntryType.initialAssessment:
        final data = item.initialAssessment;
        if (data == null) return const Text('No initial assessment data.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Chief Complaint: ${data.chiefComplaint}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('HPI: ${data.hpi}', style: TextStyle(fontSize: 13, color: isDark ? Colors.grey[300] : Colors.grey[800])),
            if (data.pastMedicalHistory.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Past History: ${data.pastMedicalHistory}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
            ],
            if (data.physicalExam.generalAppearance.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Physical Exam: ${data.physicalExam.generalAppearance}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
            ],
          ],
        );

      case ClinicalEntryType.fullHxEx:
        final data = item.fullHxEx;
        if (data == null) return const Text('No full Hx & Ex data.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Chief Complaint: ${data.chiefComplaint}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('HPI: ${data.hpi}', style: TextStyle(fontSize: 13, color: isDark ? Colors.grey[300] : Colors.grey[800])),
            if (data.pastMedicalHistory.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Past History: ${data.pastMedicalHistory}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
            ],
            if (data.rosNarrative != null && data.rosNarrative!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('ROS: ${data.rosNarrative}', style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: isDark ? Colors.blue[300] : Colors.blue[800])),
            ],
            if (data.physicalExam.generalAppearance.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Physical Exam: ${data.physicalExam.generalAppearance}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
            ],
            if (data.assessmentAndPlan != null && data.assessmentAndPlan!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Assessment & Plan: ${data.assessmentAndPlan}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isDark ? Colors.blue[200] : Colors.blue[900])),
            ],
          ],
        );

      case ClinicalEntryType.diagnosis:
        final data = item.diagnosis;
        if (data == null) return const Text('No diagnosis data.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${data.diagnosisName} ${data.icd10Code != null ? "(${data.icd10Code})" : ""}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Row(
              children: [
                Text('Status: ${data.status.displayName}', style: TextStyle(color: data.status.color, fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(width: 12),
                Text('Priority: ${data.priority.displayName}', style: const TextStyle(fontSize: 13)),
              ],
            ),
            if (data.notes != null && data.notes!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Notes: ${data.notes}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
            ],
          ],
        );

      case ClinicalEntryType.consultation:
        final data = item.consultation;
        if (data == null) return const Text('No consultation data.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${data.specialty} Consult by ${data.consultantName} (${data.status.displayName})', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Reason: ${data.reasonForConsultation}', style: const TextStyle(fontSize: 13)),
            if (data.assessment != null && data.assessment!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Assessment: ${data.assessment}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
            ],
            if (data.recommendations != null && data.recommendations!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Recommendations: ${data.recommendations}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
            ],
          ],
        );

      case ClinicalEntryType.planOrders:
        final data = item.planOrders;
        if (data == null) return const Text('No plan/orders data.');
        final medsText = data.medications.map((m) => '${m.drug} ${m.dose} ${m.route} ${m.frequency}').join(', ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data.medications.isNotEmpty)
              Text('Medications: $medsText', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            if (data.investigations.labOrders.isNotEmpty || data.investigations.imagingOrders.isNotEmpty)
              Text('Investigations: ${[...data.investigations.labOrders, ...data.investigations.imagingOrders].join(", ")}', style: const TextStyle(fontSize: 13)),
            if (data.procedures.surgicalProcedures.isNotEmpty || data.procedures.bedsideProcedures.isNotEmpty)
              Text('Procedures: ${[...data.procedures.surgicalProcedures, ...data.procedures.bedsideProcedures].join(", ")}', style: const TextStyle(fontSize: 13)),
            if (data.nursingInstructions != null && data.nursingInstructions!.isNotEmpty)
              Text('Nursing: ${data.nursingInstructions}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
          ],
        );

      case ClinicalEntryType.clinicalProgress:
        final data = item.clinicalProgress;
        final doc = getEffectiveClinicalDocument(item);
        if (data == null && doc == null) return const Text('No clinical progress data.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data?.patientCondition != null)
              Text('Condition: ${data!.patientCondition}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF3B82F6))),
            const SizedBox(height: 4),
            if (doc != null && doc.trim().isNotEmpty)
              ClinicalMarkdownView(source: doc)
            else ...[
              Text('S: ${data?.subjective ?? ""}', style: const TextStyle(fontSize: 13)),
              Text('O: ${data?.objective ?? ""}', style: const TextStyle(fontSize: 13)),
              Text('A: ${data?.assessment ?? ""}', style: const TextStyle(fontSize: 13)),
              Text('P: ${data?.plan ?? ""}', style: const TextStyle(fontSize: 13)),
            ],
          ],
        );

      case ClinicalEntryType.nurseProgress:
        final data = item.nurseProgress;
        final doc = getEffectiveClinicalDocument(item);
        if (data == null && doc == null) return const Text('No nurse progress data.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (data?.shift != null)
                  Text('Shift: ${data!.shift}', style: const TextStyle(fontWeight: FontWeight.bold)),
                if (data?.patientCondition != null) ...[
                  const SizedBox(width: 12),
                  Text('Condition: ${data!.patientCondition}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFEC4899))),
                ],
              ],
            ),
            const SizedBox(height: 4),
            if (doc != null && doc.trim().isNotEmpty)
              ClinicalMarkdownView(source: doc)
            else ...[
              Text('Assessment: ${data?.nursingAssessment ?? ""}', style: TextStyle(fontSize: 13, color: isDark ? Colors.grey[300] : Colors.grey[800])),
              const SizedBox(height: 4),
              Text('Interventions: ${data?.interventions ?? ""}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
              if (data?.vitalSignsSummary != null && data!.vitalSignsSummary!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('Vitals/IO: ${data.vitalSignsSummary}', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[700])),
              ],
              const SizedBox(height: 4),
              Text('Handover: ${data?.nursingPlanHandover ?? ""}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isDark ? Colors.grey[300] : Colors.grey[800])),
            ],
          ],
        );

      case ClinicalEntryType.genericNote:
        final data = item.genericNote;
        final doc = getEffectiveClinicalDocument(item);
        if (data == null && doc == null) return const Text('No generic note data.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(data?.title ?? 'Note', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                if (data?.category != null) ...[
                  const SizedBox(width: 10),
                  Text('(${data!.category})', style: const TextStyle(fontSize: 12, color: Color(0xFFF59E0B), fontWeight: FontWeight.w600)),
                ],
              ],
            ),
            const SizedBox(height: 4),
            if (doc != null && doc.trim().isNotEmpty)
              ClinicalMarkdownView(source: doc)
            else
              Text(data?.content ?? '', style: TextStyle(fontSize: 13, color: isDark ? Colors.grey[300] : Colors.grey[800])),
            if (data != null && data.attachments.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Attachments: ${data.attachments.length} file(s) attached', style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: isDark ? Colors.grey[400] : Colors.grey[600])),
            ],
          ],
        );
    }
  }
}
