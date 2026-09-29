import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart'
    show noteTitleOf;
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer_sheet.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/clinical_entry.dart';
import '../../clinical_entry_history_dialog.dart';
import '../../../../../widgets/attachment_section.dart';
import '../../smart_tools/clinical_markdown_view.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../encounter_detail_shared.dart';
import '../../../../../../app/theme/app_theme.dart';

/// One clinical note on the timeline - an initial assessment, a consultation,
/// a ward round - as a card that opens.
///
/// Collapsed it shows the line a clinician scans for; expanded it shows the
/// note as it was written. The full record moves to a bottom sheet rather
/// than growing the card, because a long note buries the entries under it.

/// A word for a note that is not simply signed.
///
/// Text, not a colour alone (§50): "Draft" has to be readable in a sunlit
/// tent and to somebody who cannot distinguish the palette.
Widget _clinicalEntryStatusChip(ClinicalEntry entry, bool isDark) {
  final retracted = entry.status.isRetracted;
  final colour = retracted
      ? const Color(0xFFDC2626)
      : (isDark ? Colors.grey[400]! : const Color(0xFF64748B));
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: colour.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: colour.withValues(alpha: 0.4)),
    ),
    child: Text(
      retracted ? 'ENTERED IN ERROR' : entry.status.displayName.toUpperCase(),
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: colour,
      ),
    ),
  );
}

Widget buildEncounterClinicalEntryNode(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  ClinicalEntry entry,
  bool isLast,
  bool canEdit,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return buildEncounterTimelineWrapperNode(
    context: context,
    icon: entry.type.icon,
    color: entry.type.color,
    isLast: isLast,
    child: Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => showEncounterClinicalEntryDetailSheet(
              context,
              patient,
              encounter,
              entry,
              canEdit,
            ),
            borderRadius: BorderRadius.circular(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // HEADER STRIP: EVENT TYPE HEADER & TIMESTAMP
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: entry.type.color.withValues(
                      alpha: isDark ? 0.12 : 0.06,
                    ),
                    border: Border(
                      bottom: BorderSide(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFF1F5F9),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: entry.type.color.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          entry.type.icon,
                          size: 14,
                          color: entry.type.color,
                        ),
                      ),
                      const SizedBox(width: 10),
                      // Flexible, because the status chip beside it is short
                      // and fixed while a note title is neither: an entry
                      // called "Test note - composer wiring check" plus an
                      // ENTERED IN ERROR chip overflowed this row. The title
                      // is the element that can afford to give way.
                      Flexible(
                        child: Text(
                          noteTitleOf(entry).toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: entry.type.color,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      // Whether a note has been signed is the first thing
                      // worth knowing about it on a chart: an unsigned note
                      // is somebody's unfinished work, not a record. Drafts
                      // are the common case, so only the states that change
                      // how a note should be read are called out.
                      if (entry.status != ClinicalNoteStatus.signed) ...[
                        const SizedBox(width: 8),
                        _clinicalEntryStatusChip(entry, isDark),
                      ],
                      if (entry.isAddendum) ...[
                        const SizedBox(width: 6),
                        Icon(
                          LucideIcons.cornerDownRight,
                          size: 12,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ],
                      if (entry.version > 1) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.amber, width: 1),
                          ),
                          child: Text(
                            'v${entry.version}',
                            style: const TextStyle(
                              color: Colors.amber,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      Row(
                        children: [
                          Icon(
                            LucideIcons.clock,
                            size: 13,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                          const SizedBox(width: 4),
                          Text(
                            DateFormat(
                              'MMM dd, yyyy • HH:mm',
                            ).format(entry.createdAt),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                      if (entry.version > 1)
                        IconButton(
                          icon: const Icon(LucideIcons.history, size: 16),
                          tooltip: 'View Audit History (v${entry.version})',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            ClinicalEntryHistoryDialog.show(
                              context: context,
                              entry: entry,
                            );
                          },
                        ),
                      // Signing, appending and withdrawing all live in the
                      // composer, for every note type. Offered whatever the
                      // note's status: a signed note is where an addendum
                      // starts, and a retracted one still wants reading.
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0D9488,
                          ).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: IconButton(
                          key: const Key('entry-open-composer'),
                          icon: const Icon(
                            LucideIcons.penLine,
                            size: 16,
                            color: Color(0xFF0D9488),
                          ),
                          tooltip: entry.status.isEditable
                              ? 'Review & sign (SmartTools)'
                              : 'Review, add an addendum (SmartTools)',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => ClinicalNoteComposerSheet.show(
                            context: context,
                            note: entry,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // MINIMAL CARD BODY
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // AUTHOR & ROLE DETAILS
                      Row(
                        children: [
                          Icon(
                            LucideIcons.userCheck,
                            size: 14,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${entry.authorName} (${entry.authorRole})'
                              '${entry.authorDepartment != null ? " • ${entry.authorDepartment}" : ""}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),

                      // MINIMAL SUMMARY PREVIEW
                      _buildEntryCardMinimalSummary(context, entry, isDark),

                      const SizedBox(height: 10),

                      // TAP FOR DETAILS INDICATOR
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            'Tap for full details',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: entry.type.color,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 14,
                            color: entry.type.color,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Extracts or reconstructs the effective document markdown for any note entry.
///
/// For notes with an explicit [entry.document], that document is returned verbatim
/// with all custom, renamed, or added headings. For legacy notes or notes stored only
/// as fields, an effective headed document is synthesized so they render with the same
/// unified clinical section headers.
String? getEffectiveClinicalDocument(ClinicalEntry entry) {
  if (entry.document != null && entry.document!.trim().isNotEmpty) {
    return entry.document!;
  }
  if (entry.hasCatalogueOnlyType && entry.freeText.trim().isNotEmpty) {
    return entry.freeText;
  }

  switch (entry.type) {
    case ClinicalEntryType.clinicalProgress:
      final cp = entry.clinicalProgress;
      if (cp == null) return null;
      final buf = StringBuffer();
      if (cp.subjective.trim().isNotEmpty) {
        buf.writeln('## Subjective\n${cp.subjective.trim()}\n');
      }
      if (cp.objective.trim().isNotEmpty) {
        buf.writeln('## Objective\n${cp.objective.trim()}\n');
      }
      if (cp.assessment.trim().isNotEmpty) {
        buf.writeln('## Assessment\n${cp.assessment.trim()}\n');
      }
      if (cp.plan.trim().isNotEmpty) {
        buf.writeln('## Plan\n${cp.plan.trim()}\n');
      }
      for (final e in entry.payload.entries) {
        if (e.key != 'subjective' &&
            e.key != 'objective' &&
            e.key != 'assessment' &&
            e.key != 'plan' &&
            e.key != 'patientCondition' &&
            e.key != 'document' &&
            e.value is String &&
            (e.value as String).trim().isNotEmpty) {
          buf.writeln('## ${ClinicalEntry.titleFromKey(e.key)}\n${(e.value as String).trim()}\n');
        }
      }
      final res = buf.toString().trim();
      return res.isEmpty ? null : res;

    case ClinicalEntryType.nurseProgress:
      final np = entry.nurseProgress;
      if (np == null) return null;
      final buf = StringBuffer();
      if (np.nursingAssessment.trim().isNotEmpty) {
        buf.writeln('## Nursing Assessment\n${np.nursingAssessment.trim()}\n');
      }
      if (np.interventions.trim().isNotEmpty) {
        buf.writeln('## Care & Interventions\n${np.interventions.trim()}\n');
      }
      if (np.vitalSignsSummary != null && np.vitalSignsSummary!.trim().isNotEmpty) {
        buf.writeln('## Vitals & I/O Summary\n${np.vitalSignsSummary!.trim()}\n');
      }
      if (np.nursingPlanHandover.trim().isNotEmpty) {
        buf.writeln('## Shift Handover & Plan\n${np.nursingPlanHandover.trim()}\n');
      }
      for (final e in entry.payload.entries) {
        if (e.key != 'nursingAssessment' &&
            e.key != 'interventions' &&
            e.key != 'vitalSignsSummary' &&
            e.key != 'nursingPlanHandover' &&
            e.key != 'shift' &&
            e.key != 'patientCondition' &&
            e.key != 'document' &&
            e.value is String &&
            (e.value as String).trim().isNotEmpty) {
          buf.writeln('## ${ClinicalEntry.titleFromKey(e.key)}\n${(e.value as String).trim()}\n');
        }
      }
      final res = buf.toString().trim();
      return res.isEmpty ? null : res;

    case ClinicalEntryType.consultation:
      final c = entry.consultation;
      if (c == null) return null;
      final buf = StringBuffer();
      if (c.reasonForConsultation.trim().isNotEmpty) {
        buf.writeln('## Reason for Consultation\n${c.reasonForConsultation.trim()}\n');
      }
      if (c.assessment != null && c.assessment!.trim().isNotEmpty) {
        buf.writeln('## Specialist Assessment\n${c.assessment!.trim()}\n');
      }
      if (c.recommendations != null && c.recommendations!.trim().isNotEmpty) {
        buf.writeln('## Recommendations\n${c.recommendations!.trim()}\n');
      }
      for (final e in entry.payload.entries) {
        if (e.key != 'reasonForConsultation' &&
            e.key != 'assessment' &&
            e.key != 'recommendations' &&
            e.key != 'specialty' &&
            e.key != 'consultantName' &&
            e.key != 'status' &&
            e.key != 'document' &&
            e.value is String &&
            (e.value as String).trim().isNotEmpty) {
          buf.writeln('## ${ClinicalEntry.titleFromKey(e.key)}\n${(e.value as String).trim()}\n');
        }
      }
      final res = buf.toString().trim();
      return res.isEmpty ? null : res;

    case ClinicalEntryType.genericNote:
      return entry.genericNote?.content.trim();

    case ClinicalEntryType.initialAssessment:
      final ia = entry.initialAssessment;
      if (ia == null) return null;
      final buf = StringBuffer();
      if (ia.chiefComplaint.trim().isNotEmpty) {
        buf.writeln('## Chief Complaint\n${ia.chiefComplaint.trim()}\n');
      }
      if (ia.hpi.trim().isNotEmpty) {
        buf.writeln('## History of Present Illness (HPI)\n${ia.hpi.trim()}\n');
      }
      if (ia.pastMedicalHistory.trim().isNotEmpty) {
        buf.writeln('## Past Medical/Surgical History\n${ia.pastMedicalHistory.trim()}\n');
      }
      if (ia.initialImpression != null && ia.initialImpression!.trim().isNotEmpty) {
        buf.writeln('## Initial Impression\n${ia.initialImpression!.trim()}\n');
      }
      final res = buf.toString().trim();
      return res.isEmpty ? null : res;

    case ClinicalEntryType.fullHxEx:
      final hx = entry.fullHxEx;
      if (hx == null) return null;
      final buf = StringBuffer();
      if (hx.chiefComplaint.trim().isNotEmpty) {
        buf.writeln('## Chief Complaint\n${hx.chiefComplaint.trim()}\n');
      }
      if (hx.hpi.trim().isNotEmpty) {
        buf.writeln('## History of Present Illness (HPI)\n${hx.hpi.trim()}\n');
      }
      if (hx.pastMedicalHistory.trim().isNotEmpty) {
        buf.writeln('## Past Medical/Surgical History\n${hx.pastMedicalHistory.trim()}\n');
      }
      if (hx.familySocialHistory != null && hx.familySocialHistory!.trim().isNotEmpty) {
        buf.writeln('## Family & Social History\n${hx.familySocialHistory!.trim()}\n');
      }
      if (hx.rosNarrative != null && hx.rosNarrative!.trim().isNotEmpty) {
        buf.writeln('## Review of Systems (ROS)\n${hx.rosNarrative!.trim()}\n');
      }
      if (hx.assessmentAndPlan != null && hx.assessmentAndPlan!.trim().isNotEmpty) {
        buf.writeln('## Assessment & Plan\n${hx.assessmentAndPlan!.trim()}\n');
      }
      final res = buf.toString().trim();
      return res.isEmpty ? null : res;

    case ClinicalEntryType.diagnosis:
    case ClinicalEntryType.planOrders:
      return null;
  }
}

/// Extracts a clean single-line snippet from a markdown note document.
String extractSnippetFromDocument(String doc) {
  final lines = doc.split('\n');
  String? firstHeading;
  for (final rawLine in lines) {
    var line = rawLine.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      final cleanHeading = line.replaceAll(RegExp(r'^#+\s*'), '').trim();
      if (firstHeading == null && cleanHeading.isNotEmpty) {
        firstHeading = cleanHeading;
      }
      continue;
    }
    line = line.replaceAll(RegExp(r'^\*+|\*+$'), '').trim();
    if (line.isNotEmpty) {
      final prefix = firstHeading != null ? '$firstHeading: ' : '';
      final combined = '$prefix$line';
      if (combined.length > 140) {
        return '${combined.substring(0, 137)}...';
      }
      return combined;
    }
  }
  if (firstHeading != null) return firstHeading;
  return '';
}

Widget _buildEntryCardMinimalSummary(
  BuildContext context,
  ClinicalEntry entry,
  bool isDark,
) {
  String summaryText = '';
  Widget? extraBadge;

  switch (entry.type) {
    case ClinicalEntryType.initialAssessment:
      final data = entry.initialAssessment;
      if (data != null) {
        summaryText = data.chiefComplaint.isNotEmpty
            ? data.chiefComplaint
            : data.hpi;
        if (data.initialImpression != null &&
            data.initialImpression!.isNotEmpty) {
          extraBadge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF6366F1).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'Impression: ${data.initialImpression}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFF6366F1),
              ),
            ),
          );
        }
      }
      break;

    case ClinicalEntryType.fullHxEx:
      final data = entry.fullHxEx;
      if (data != null) {
        summaryText = data.chiefComplaint.isNotEmpty
            ? data.chiefComplaint
            : data.hpi;
        if (data.physicalExam.systemExam.isNotEmpty) {
          extraBadge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: AppTheme.action.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '${data.physicalExam.systemExam.length} Systems Examined',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppTheme.action,
              ),
            ),
          );
        }
      }
      break;

    case ClinicalEntryType.diagnosis:
      final data = entry.diagnosis;
      if (data != null) {
        final icd = data.icd10Code;
        summaryText =
            '${data.diagnosisName}${(icd != null && icd.isNotEmpty) ? ' ($icd)' : ''}';
        extraBadge = Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: data.status.color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '${data.priority.displayName} • ${data.status.displayName}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: data.status.color,
            ),
          ),
        );
      }
      break;

    case ClinicalEntryType.consultation:
      final data = entry.consultation;
      if (data != null) {
        summaryText =
            'Specialty: ${data.specialty} — ${data.reasonForConsultation}';
        extraBadge = Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: data.status.color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            data.status.displayName,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: data.status.color,
            ),
          ),
        );
      }
      break;

    case ClinicalEntryType.planOrders:
      final data = entry.planOrders;
      if (data != null) {
        final parts = <String>[];
        if (data.medications.isNotEmpty) {
          parts.add('${data.medications.length} Medication(s)');
        }
        final invCount =
            data.investigations.labOrders.length +
            data.investigations.imagingOrders.length +
            data.investigations.otherInvestigations.length;
        if (invCount > 0) {
          parts.add('$invCount Investigation(s)');
        }
        final procCount =
            data.procedures.surgicalProcedures.length +
            data.procedures.bedsideProcedures.length;
        if (procCount > 0) {
          parts.add('$procCount Procedure(s)');
        }
        summaryText = parts.isNotEmpty
            ? parts.join(' • ')
            : (data.admissionDispositionPlan ?? 'Plan / Orders logged');
      }
      break;

    case ClinicalEntryType.clinicalProgress:
      final data = entry.clinicalProgress;
      if (data != null) {
        summaryText = data.assessment.isNotEmpty
            ? data.assessment
            : (data.subjective.isNotEmpty ? data.subjective : data.plan);
        if (data.patientCondition != null &&
            data.patientCondition!.isNotEmpty) {
          extraBadge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'Condition: ${data.patientCondition}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFF3B82F6),
              ),
            ),
          );
        }
      }
      break;

    case ClinicalEntryType.nurseProgress:
      final data = entry.nurseProgress;
      if (data != null) {
        summaryText = data.nursingAssessment.isNotEmpty
            ? data.nursingAssessment
            : data.interventions;
        if (data.shift.isNotEmpty) {
          extraBadge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFEC4899).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'Shift: ${data.shift}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFFEC4899),
              ),
            ),
          );
        }
      }
      break;

    case ClinicalEntryType.genericNote:
      final data = entry.genericNote;
      if (data != null) {
        summaryText = data.content;
      }
      break;
  }

  if (summaryText.trim().isEmpty) {
    final doc = getEffectiveClinicalDocument(entry);
    if (doc != null && doc.trim().isNotEmpty) {
      summaryText = extractSnippetFromDocument(doc);
    }
  }

  if (summaryText.isEmpty && extraBadge == null) {
    summaryText = 'Clinical entry logged';
  }

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: isDark
          ? const Color(0xFF0F172A).withValues(alpha: 0.6)
          : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: isDark
            ? const Color(0xFF334155).withValues(alpha: 0.5)
            : const Color(0xFFE2E8F0),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (extraBadge != null) ...[extraBadge, const SizedBox(height: 6)],
        if (summaryText.isNotEmpty)
          Text(
            summaryText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: isDark ? Colors.grey[300] : const Color(0xFF334155),
            ),
          ),
      ],
    ),
  );
}

void showEncounterClinicalEntryDetailSheet(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  ClinicalEntry entry,
  bool canEdit,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (ctx) {
      return Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle pill
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF475569)
                      : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header Section
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: entry.type.color.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      entry.type.icon,
                      size: 22,
                      color: entry.type.color,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                noteTitleOf(entry),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (entry.version > 1) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.amber),
                                ),
                                child: Text(
                                  'v${entry.version}',
                                  style: const TextStyle(
                                    color: Colors.amber,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${entry.authorName} (${entry.authorRole}) • ${DateFormat("MMM dd, yyyy • HH:mm").format(entry.createdAt)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (entry.version > 1)
                    IconButton(
                      icon: const Icon(LucideIcons.history, size: 20),
                      tooltip: 'View Audit History (v${entry.version})',
                      onPressed: () {
                        ClinicalEntryHistoryDialog.show(
                          context: ctx,
                          entry: entry,
                        );
                      },
                    ),
                  IconButton(
                    key: const Key('entry-detail-open-composer'),
                    icon: const Icon(LucideIcons.penLine, size: 20),
                    tooltip: entry.status.isEditable
                        ? 'Review & sign'
                        : 'Review, add an addendum',
                    onPressed: () {
                      Navigator.pop(ctx);
                      ClinicalNoteComposerSheet.show(
                        context: context,
                        note: entry,
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 20),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),

            // Body Content (Scrollable full details)
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: buildClinicalEntryCardBodyContent(
                  context,
                  patient,
                  entry,
                  isDark,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// A narrative the clinician wrote, drawn the way they wrote it.
///
/// This is the pane notes are actually read in, so it has to agree with the
/// editor and with print: a table typed as pipes must read as a grid here too,
/// or the note means one thing while it is being written and another when
/// somebody acts on it.
Widget _narrative(
  String text, {
  double fontSize = 13,
  FontWeight? fontWeight,
  double? height,
  Color? color,
}) {
  if (text.trim().isEmpty) return const SizedBox.shrink();
  return ClinicalMarkdownView(
    source: text,
    baseStyle: TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      color: color,
    ),
  );
}

Widget buildClinicalEntryCardBodyContent(
  BuildContext context,
  Patient patient,
  ClinicalEntry entry,
  bool isDark,
) {
  final doc = getEffectiveClinicalDocument(entry);

  switch (entry.type) {
    case ClinicalEntryType.initialAssessment:
      final data = entry.initialAssessment;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (patient.hasKnownAllergies) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.shieldAlert, size: 14, color: Colors.redAccent),
                  const SizedBox(width: 6),
                  Text(
                    'Allergies: ${patient.allergiesDisplay}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.redAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (doc != null && doc.trim().isNotEmpty)
            _narrative(doc, fontSize: 13),
          if (data != null &&
              (data.physicalExam.generalAppearance.isNotEmpty ||
                  data.physicalExam.systemExam.isNotEmpty ||
                  data.physicalExam.vitalsReference != null)) ...[
            const SizedBox(height: 12),
            _buildPhysicalExamSection(data.physicalExam, isDark),
          ],
        ],
      );

    case ClinicalEntryType.fullHxEx:
      final data = entry.fullHxEx;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (patient.hasKnownAllergies) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.shieldAlert, size: 14, color: Colors.redAccent),
                  const SizedBox(width: 6),
                  Text(
                    'Allergies: ${patient.allergiesDisplay}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.redAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (doc != null && doc.trim().isNotEmpty)
            _narrative(doc, fontSize: 13),
          if (data != null &&
              (data.physicalExam.generalAppearance.isNotEmpty ||
                  data.physicalExam.systemExam.isNotEmpty ||
                  data.physicalExam.vitalsReference != null)) ...[
            const SizedBox(height: 12),
            _buildPhysicalExamSection(data.physicalExam, isDark),
          ],
          if (data != null && data.linkedDiagnosisIds.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildLinkedDiagnosesSection(context, data.linkedDiagnosisIds, isDark),
          ],
        ],
      );

    case ClinicalEntryType.diagnosis:
      final data = entry.diagnosis;
      if (data == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${data.diagnosisName} ${data.icd10Code != null ? "(${data.icd10Code})" : ""}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: data.status.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: data.status.color),
                ),
                child: Text(
                  data.status.displayName,
                  style: TextStyle(
                    color: data.status.color,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Priority: ${data.priority.displayName}',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
          if (data.notes != null && data.notes!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Notes: ${data.notes}', style: const TextStyle(fontSize: 13)),
          ],
        ],
      );

    case ClinicalEntryType.consultation:
      final data = entry.consultation;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${data?.specialty ?? "Clinical"} Consultation',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              if (data != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: data.status.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: data.status.color),
                  ),
                  child: Text(
                    data.status.displayName,
                    style: TextStyle(
                      color: data.status.color,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
          if (data?.consultantName != null && data!.consultantName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Consultant: ${data.consultantName}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 8),
          if (doc != null && doc.trim().isNotEmpty)
            _narrative(doc, fontSize: 13),
        ],
      );

    case ClinicalEntryType.planOrders:
      final data = entry.planOrders;
      if (data == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data.medications.isNotEmpty) ...[
            Text(
              'Medication Orders:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            const SizedBox(height: 4),
            ...data.medications.map(
              (m) => Text(
                '• ${m.drug} ${m.dose} ${m.route} ${m.frequency} x ${m.duration}',
                style: const TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (data.investigations.labOrders.isNotEmpty ||
              data.investigations.imagingOrders.isNotEmpty) ...[
            Text(
              'Investigations:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            if (data.investigations.labOrders.isNotEmpty)
              Text(
                '• Labs: ${data.investigations.labOrders.join(", ")}',
                style: const TextStyle(fontSize: 13),
              ),
            if (data.investigations.imagingOrders.isNotEmpty)
              Text(
                '• Imaging: ${data.investigations.imagingOrders.join(", ")}',
                style: const TextStyle(fontSize: 13),
              ),
            const SizedBox(height: 8),
          ],
          if (data.procedures.surgicalProcedures.isNotEmpty ||
              data.procedures.bedsideProcedures.isNotEmpty) ...[
            Text(
              'Procedures:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            if (data.procedures.surgicalProcedures.isNotEmpty)
              Text(
                '• Surgical: ${data.procedures.surgicalProcedures.join(", ")}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            if (data.procedures.bedsideProcedures.isNotEmpty)
              Text(
                '• Bedside: ${data.procedures.bedsideProcedures.join(", ")}',
                style: const TextStyle(fontSize: 13),
              ),
            const SizedBox(height: 8),
          ],
          if (data.nursingInstructions != null &&
              data.nursingInstructions!.isNotEmpty) ...[
            Text(
              'Nursing Instructions: ${data.nursingInstructions}',
              style: const TextStyle(fontSize: 13),
            ),
          ],
          if (data.admissionDispositionPlan != null &&
              data.admissionDispositionPlan!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Disposition Plan: ${data.admissionDispositionPlan}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0D9488),
              ),
            ),
          ],
        ],
      );

    case ClinicalEntryType.clinicalProgress:
      final data = entry.clinicalProgress;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data?.patientCondition != null &&
              data!.patientCondition!.isNotEmpty) ...[
            Row(
              children: [
                Text(
                  'Overall Status: ',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.grey[400] : Colors.grey[700],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF3B82F6)),
                  ),
                  child: Text(
                    data.patientCondition!,
                    style: const TextStyle(
                      color: Color(0xFF3B82F6),
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (doc != null && doc.trim().isNotEmpty)
            _narrative(doc, fontSize: 13),
        ],
      );

    case ClinicalEntryType.nurseProgress:
      final data = entry.nurseProgress;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (data?.shift != null && data!.shift.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEC4899).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFEC4899)),
                  ),
                  child: Text(
                    data.shift,
                    style: const TextStyle(
                      color: Color(0xFFEC4899),
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
              if (data?.patientCondition != null &&
                  data!.patientCondition!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  'Condition: ${data.patientCondition}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.grey[300] : Colors.grey[800],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (doc != null && doc.trim().isNotEmpty)
            _narrative(doc, fontSize: 13),
        ],
      );

    case ClinicalEntryType.genericNote:
      final data = entry.genericNote;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data?.category != null && data!.category!.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Text(
                data.category!,
                style: const TextStyle(
                  color: Color(0xFFF59E0B),
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (doc != null && doc.trim().isNotEmpty)
            _narrative(doc, height: 1.4),
          if (data != null && data.attachments.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildAttachmentsSection(context, data.attachments, isDark),
          ],
        ],
      );
  }
}

Widget _buildPhysicalExamSection(PhysicalExamData exam, bool isDark) {
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.stethoscope, size: 14, color: Color(0xFFD97706)),
            const SizedBox(width: 6),
            Text(
              'Physical Examination Findings',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[300] : Colors.grey[800],
              ),
            ),
          ],
        ),
        if (exam.generalAppearance.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '• General: ${exam.generalAppearance}',
            style: const TextStyle(fontSize: 13),
          ),
        ],
        if (exam.vitalsReference != null) ...[
          const SizedBox(height: 4),
          Text(
            '• Vitals Ref: ${exam.vitalsReference}',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
        ],
        if (exam.systemExam.isNotEmpty) ...[
          const SizedBox(height: 6),
          ...exam.systemExam.entries.map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '• ${e.key}: ${e.value}',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

Widget _buildLinkedDiagnosesSection(
  BuildContext context,
  List<String> linkedDiagnosisIds,
  bool isDark,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Linked Diagnoses:',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: isDark ? Colors.grey[400] : Colors.grey[700],
        ),
      ),
      const SizedBox(height: 6),
      ...linkedDiagnosisIds.map((diagId) {
        final dxEntry = PatientScope.sessionOrFocused(context)
            .selectedEncounterClinicalEntries
            .firstWhereOrNull((e) => e.id == diagId);
        final dx = dxEntry?.diagnosis;
        if (dx == null) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: dx.status.color.withValues(alpha: isDark ? 0.12 : 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: dx.status.color.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${dx.diagnosisName}${dx.icd10Code != null ? " (${dx.icd10Code})" : ""}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: dx.status.color.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  dx.status.displayName,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: dx.status.color,
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    ],
  );
}

Widget _buildAttachmentsSection(
  BuildContext context,
  List<String> attachments,
  bool isDark,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(height: 1),
      const SizedBox(height: 10),
      Row(
        children: [
          Icon(
            LucideIcons.paperclip,
            size: 14,
            color: isDark ? Colors.grey[400] : Colors.grey[600],
          ),
          const SizedBox(width: 6),
          Text(
            'Attachments (${attachments.length}):',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.grey[400] : Colors.grey[700],
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: attachments.map((attUrl) {
          final fileName = AttachmentSection.getFileNameFromUrl(attUrl);
          final isPdf = AttachmentSection.isPdfUrl(attUrl);
          return InkWell(
            onTap: () => AttachmentSection.showPreview(context, attUrl),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isPdf ? LucideIcons.fileText : LucideIcons.image,
                    size: 14,
                    color: isPdf ? Colors.redAccent : Colors.blueAccent,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      fileName,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[300] : const Color(0xFF334155),
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(LucideIcons.eye, size: 12, color: Colors.grey),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    ],
  );
}

// --- DETAILED LAB TIMELINE CARD ---
