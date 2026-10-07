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
import '../../../../../design_system/design_system.dart';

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
Widget _clinicalEntryStatusChip(BuildContext context, ClinicalEntry entry) {
  final colors = context.colors;
  final retracted = entry.status.isRetracted;
  return AppBadge(
    label: retracted
        ? 'ENTERED IN ERROR'
        : entry.status.displayName.toUpperCase(),
    color: retracted ? colors.dangerStrong : colors.textMuted,
    outlined: true,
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
  final colors = context.colors;

  return buildEncounterTimelineWrapperNode(
    context: context,
    icon: entry.type.icon,
    color: entry.type.color,
    isLast: isLast,
    child: EncounterTimelineCard(
      icon: entry.type.icon,
      color: entry.type.color,
      onTap: () => showEncounterClinicalEntryDetailSheet(
        context,
        patient,
        encounter,
        entry,
        canEdit,
      ),
      // One line, because the status chip beside it is short and fixed
      // while a note title is neither: an entry called "Test note -
      // composer wiring check" plus an ENTERED IN ERROR chip overflowed
      // this row. The title is the element that can afford to give way,
      // and the whole note is a tap away.
      title: noteTitleOf(entry).toUpperCase(),
      titleMaxLines: 1,
      date: entry.createdAt,
      badges: [
        // Whether a note has been signed is the first thing worth knowing
        // about it on a chart: an unsigned note is somebody's unfinished
        // work, not a record. Drafts are the common case, so only the
        // states that change how a note should be read are called out.
        if (entry.status != ClinicalNoteStatus.signed)
          _clinicalEntryStatusChip(context, entry),
        if (entry.isAddendum)
          Icon(
            LucideIcons.cornerDownRight,
            size: AppDimensions.iconXs,
            color: colors.textMuted,
          ),
        if (entry.version > 1)
          AppBadge(
            label: 'v${entry.version}',
            color: colors.warning,
            outlined: true,
          ),
      ],
      actions: [
        if (entry.version > 1)
          IconButton(
            icon: const Icon(LucideIcons.history, size: AppDimensions.iconSm),
            tooltip: 'View Audit History (v${entry.version})',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              ClinicalEntryHistoryDialog.show(context: context, entry: entry);
            },
          ),
        // Signing, appending and withdrawing all live in the composer, for
        // every note type. Offered whatever the note's status: a signed note
        // is where an addendum starts, and a retracted one still wants
        // reading.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.tint(
                colors.accent,
                alpha: AppOpacity.tintStrong,
              ),
              borderRadius: AppRadius.badgeAll,
            ),
            child: IconButton(
              key: const Key('entry-open-composer'),
              icon: Icon(
                LucideIcons.penLine,
                size: AppDimensions.iconSm,
                color: colors.accent,
              ),
              tooltip: entry.status.isEditable
                  ? 'Review & sign (SmartTools)'
                  : 'Review, add an addendum (SmartTools)',
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  ClinicalNoteComposerSheet.show(context: context, note: entry),
            ),
          ),
        ),
      ],
      bodyPadding: const EdgeInsets.all(AppSpacing.mdPlus),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // AUTHOR & ROLE DETAILS
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                LucideIcons.userCheck,
                size: AppDimensions.iconXs,
                color: colors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xsPlus),
              Expanded(
                child: Text(
                  '${entry.authorName} (${entry.authorRole})'
                  '${entry.authorDepartment != null ? " • ${entry.authorDepartment}" : ""}',
                  style: context.text.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: AppSpacing.sm),

          // MINIMAL SUMMARY PREVIEW
          _buildEntryCardMinimalSummary(context, entry),

          const SizedBox(height: AppSpacing.smPlus),

          // TAP FOR DETAILS INDICATOR
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  'Tap for full details',
                  style: context.text.caption.copyWith(
                    fontWeight: FontWeight.w600,
                    color: entry.type.color,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                LucideIcons.chevronRight,
                size: AppDimensions.iconXs,
                color: entry.type.color,
              ),
            ],
          ),
        ],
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
          buf.writeln(
            '## ${ClinicalEntry.titleFromKey(e.key)}\n${(e.value as String).trim()}\n',
          );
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
      if (np.vitalSignsSummary != null &&
          np.vitalSignsSummary!.trim().isNotEmpty) {
        buf.writeln(
          '## Vitals & I/O Summary\n${np.vitalSignsSummary!.trim()}\n',
        );
      }
      if (np.nursingPlanHandover.trim().isNotEmpty) {
        buf.writeln(
          '## Shift Handover & Plan\n${np.nursingPlanHandover.trim()}\n',
        );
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
          buf.writeln(
            '## ${ClinicalEntry.titleFromKey(e.key)}\n${(e.value as String).trim()}\n',
          );
        }
      }
      final res = buf.toString().trim();
      return res.isEmpty ? null : res;

    case ClinicalEntryType.consultation:
      final c = entry.consultation;
      if (c == null) return null;
      final buf = StringBuffer();
      if (c.reasonForConsultation.trim().isNotEmpty) {
        buf.writeln(
          '## Reason for Consultation\n${c.reasonForConsultation.trim()}\n',
        );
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
          buf.writeln(
            '## ${ClinicalEntry.titleFromKey(e.key)}\n${(e.value as String).trim()}\n',
          );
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
        buf.writeln(
          '## Past Medical/Surgical History\n${ia.pastMedicalHistory.trim()}\n',
        );
      }
      if (ia.initialImpression != null &&
          ia.initialImpression!.trim().isNotEmpty) {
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
        buf.writeln(
          '## Past Medical/Surgical History\n${hx.pastMedicalHistory.trim()}\n',
        );
      }
      if (hx.familySocialHistory != null &&
          hx.familySocialHistory!.trim().isNotEmpty) {
        buf.writeln(
          '## Family & Social History\n${hx.familySocialHistory!.trim()}\n',
        );
      }
      if (hx.rosNarrative != null && hx.rosNarrative!.trim().isNotEmpty) {
        buf.writeln('## Review of Systems (ROS)\n${hx.rosNarrative!.trim()}\n');
      }
      if (hx.assessmentAndPlan != null &&
          hx.assessmentAndPlan!.trim().isNotEmpty) {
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
) {
  final colors = context.colors;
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
          extraBadge = AppBadge(
            label: 'Impression: ${data.initialImpression}',
            color: AppPalette.indigo500,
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
          extraBadge = AppBadge(
            label: '${data.physicalExam.systemExam.length} Systems Examined',
            color: colors.accent,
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
        extraBadge = AppBadge(
          label: '${data.priority.displayName} • ${data.status.displayName}',
          color: data.status.color,
        );
      }
      break;

    case ClinicalEntryType.consultation:
      final data = entry.consultation;
      if (data != null) {
        summaryText =
            'Specialty: ${data.specialty} — ${data.reasonForConsultation}';
        extraBadge = AppBadge(
          label: data.status.displayName,
          color: data.status.color,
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
          extraBadge = AppBadge(
            label: 'Condition: ${data.patientCondition}',
            color: const Color(0xFF3B82F6),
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
          extraBadge = AppBadge(
            label: 'Shift: ${data.shift}',
            color: AppPalette.pink500,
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

  return SizedBox(
    width: double.infinity,
    child: AppInset(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.smPlus,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (extraBadge != null) ...[
            extraBadge,
            const SizedBox(height: AppSpacing.xsPlus),
          ],
          // A preview: two lines, with the whole note a tap away.
          if (summaryText.isNotEmpty)
            Text(
              summaryText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.body.copyWith(height: 1.35),
            ),
        ],
      ),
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
      final colors = ctx.colors;
      return Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.dialog),
          ),
          boxShadow: AppShadows.card(colors),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle pill
            Center(
              child: Container(
                margin: const EdgeInsets.only(
                  top: AppSpacing.md,
                  bottom: AppSpacing.sm,
                ),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.borderStrong,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppRadius.pill),
                  ),
                ),
              ),
            ),

            // Header Section
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lgPlus,
                vertical: AppSpacing.md,
              ),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: colors.border)),
              ),
              child: Row(
                children: [
                  AppIconTile(
                    icon: entry.type.icon,
                    color: entry.type.color,
                    size: AppIconTileSize.large,
                    circle: true,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                noteTitleOf(entry),
                                style: ctx.text.dialogTitle,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (entry.version > 1) ...[
                              const SizedBox(width: AppSpacing.sm),
                              AppBadge(
                                label: 'v${entry.version}',
                                color: colors.warning,
                                outlined: true,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          '${entry.authorName} (${entry.authorRole}) • ${DateFormat("MMM dd, yyyy • HH:mm").format(entry.createdAt)}',
                          style: ctx.text.bodySmall.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (entry.version > 1)
                    IconButton(
                      icon: const Icon(
                        LucideIcons.history,
                        size: AppDimensions.iconLg,
                      ),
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
                    icon: const Icon(
                      LucideIcons.penLine,
                      size: AppDimensions.iconLg,
                    ),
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
                    icon: const Icon(LucideIcons.x, size: AppDimensions.iconLg),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),

            // Body Content (Scrollable full details)
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lgPlus),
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
Widget _narrative(String text, {double? height}) {
  if (text.trim().isEmpty) return const SizedBox.shrink();
  return ClinicalMarkdownView(
    source: text,
    baseStyle: AppTypography.tableCell.copyWith(height: height),
  );
}

/// The patient's allergies, at the top of a note that examined them.
Widget _allergyBanner(BuildContext context, Patient patient) {
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: AppBadge(
      label: 'Allergies: ${patient.allergiesDisplay}',
      color: context.colors.danger,
      icon: LucideIcons.shieldAlert,
      outlined: true,
    ),
  );
}

/// A pill in a note's body: its status, its shift, its category.
Widget _bodyPill(String label, Color hue) =>
    AppBadge(label: label, color: hue, outlined: true);

Widget buildClinicalEntryCardBodyContent(
  BuildContext context,
  Patient patient,
  ClinicalEntry entry,
  // Kept for the callers; the body reads its colours from the theme.
  bool isDark,
) {
  final colors = context.colors;
  final doc = getEffectiveClinicalDocument(entry);
  // A group's name inside a note: "Medication Orders:", "Procedures:".
  final groupLabel = context.text.label.copyWith(
    fontWeight: FontWeight.bold,
    color: colors.textSecondary,
  );
  final line = context.text.body;

  switch (entry.type) {
    case ClinicalEntryType.initialAssessment:
      final data = entry.initialAssessment;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (patient.hasKnownAllergies) _allergyBanner(context, patient),
          if (doc != null && doc.trim().isNotEmpty) _narrative(doc),
          if (data != null &&
              (data.physicalExam.generalAppearance.isNotEmpty ||
                  data.physicalExam.systemExam.isNotEmpty ||
                  data.physicalExam.vitalsReference != null)) ...[
            const SizedBox(height: AppSpacing.md),
            _buildPhysicalExamSection(context, data.physicalExam),
          ],
        ],
      );

    case ClinicalEntryType.fullHxEx:
      final data = entry.fullHxEx;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (patient.hasKnownAllergies) _allergyBanner(context, patient),
          if (doc != null && doc.trim().isNotEmpty) _narrative(doc),
          if (data != null &&
              (data.physicalExam.generalAppearance.isNotEmpty ||
                  data.physicalExam.systemExam.isNotEmpty ||
                  data.physicalExam.vitalsReference != null)) ...[
            const SizedBox(height: AppSpacing.md),
            _buildPhysicalExamSection(context, data.physicalExam),
          ],
          if (data != null && data.linkedDiagnosisIds.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _buildLinkedDiagnosesSection(context, data.linkedDiagnosisIds),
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
                  style: context.text.sectionTitle,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _bodyPill(data.status.displayName, data.status.color),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Priority: ${data.priority.displayName}',
            style: context.text.bodySmall.copyWith(color: colors.textMuted),
          ),
          if (data.notes != null && data.notes!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xsPlus),
            Text('Notes: ${data.notes}', style: line),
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
              Expanded(
                child: Text(
                  '${data?.specialty ?? "Clinical"} Consultation',
                  style: context.text.sectionTitle,
                ),
              ),
              if (data != null) ...[
                const SizedBox(width: AppSpacing.sm),
                _bodyPill(data.status.displayName, data.status.color),
              ],
            ],
          ),
          if (data?.consultantName != null &&
              data!.consultantName.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Consultant: ${data.consultantName}',
              style: line.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (doc != null && doc.trim().isNotEmpty) _narrative(doc),
        ],
      );

    case ClinicalEntryType.planOrders:
      final data = entry.planOrders;
      if (data == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data.medications.isNotEmpty) ...[
            Text('Medication Orders:', style: groupLabel),
            const SizedBox(height: AppSpacing.xs),
            ...data.medications.map(
              (m) => Text(
                '• ${m.drug} ${m.dose} ${m.route} ${m.frequency} x ${m.duration}',
                style: line,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (data.investigations.labOrders.isNotEmpty ||
              data.investigations.imagingOrders.isNotEmpty) ...[
            Text('Investigations:', style: groupLabel),
            if (data.investigations.labOrders.isNotEmpty)
              Text(
                '• Labs: ${data.investigations.labOrders.join(", ")}',
                style: line,
              ),
            if (data.investigations.imagingOrders.isNotEmpty)
              Text(
                '• Imaging: ${data.investigations.imagingOrders.join(", ")}',
                style: line,
              ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (data.procedures.surgicalProcedures.isNotEmpty ||
              data.procedures.bedsideProcedures.isNotEmpty) ...[
            Text('Procedures:', style: groupLabel),
            if (data.procedures.surgicalProcedures.isNotEmpty)
              Text(
                '• Surgical: ${data.procedures.surgicalProcedures.join(", ")}',
                style: line.copyWith(fontWeight: FontWeight.bold),
              ),
            if (data.procedures.bedsideProcedures.isNotEmpty)
              Text(
                '• Bedside: ${data.procedures.bedsideProcedures.join(", ")}',
                style: line,
              ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (data.nursingInstructions != null &&
              data.nursingInstructions!.isNotEmpty) ...[
            Text(
              'Nursing Instructions: ${data.nursingInstructions}',
              style: line,
            ),
          ],
          if (data.admissionDispositionPlan != null &&
              data.admissionDispositionPlan!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Disposition Plan: ${data.admissionDispositionPlan}',
              style: line.copyWith(
                fontWeight: FontWeight.bold,
                color: colors.accent,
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
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Overall Status: ', style: groupLabel),
                _bodyPill(data.patientCondition!, const Color(0xFF3B82F6)),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (doc != null && doc.trim().isNotEmpty) _narrative(doc),
        ],
      );

    case ClinicalEntryType.nurseProgress:
      final data = entry.nurseProgress;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (data?.shift != null && data!.shift.isNotEmpty)
                _bodyPill(data.shift, AppPalette.pink500),
              if (data?.patientCondition != null &&
                  data!.patientCondition!.isNotEmpty)
                Text(
                  'Condition: ${data.patientCondition}',
                  style: groupLabel.copyWith(color: colors.textBody),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (doc != null && doc.trim().isNotEmpty) _narrative(doc),
        ],
      );

    case ClinicalEntryType.genericNote:
      final data = entry.genericNote;
      if (data == null && doc == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data?.category != null && data!.category!.isNotEmpty) ...[
            _bodyPill(data.category!, colors.warning),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (doc != null && doc.trim().isNotEmpty)
            _narrative(doc, height: 1.4),
          if (data != null && data.attachments.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _buildAttachmentsSection(context, data.attachments),
          ],
        ],
      );
  }
}

Widget _buildPhysicalExamSection(BuildContext context, PhysicalExamData exam) {
  final colors = context.colors;
  final line = context.text.body;
  return AppInset(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              LucideIcons.stethoscope,
              size: AppDimensions.iconXs,
              color: AppPalette.amber600,
            ),
            const SizedBox(width: AppSpacing.xsPlus),
            Flexible(
              child: Text(
                'Physical Examination Findings',
                style: context.text.label.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colors.textBody,
                ),
              ),
            ),
          ],
        ),
        if (exam.generalAppearance.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xsPlus),
          Text('• General: ${exam.generalAppearance}', style: line),
        ],
        if (exam.vitalsReference != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            '• Vitals Ref: ${exam.vitalsReference}',
            style: context.text.bodySmall.copyWith(color: colors.textMuted),
          ),
        ],
        if (exam.systemExam.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xsPlus),
          ...exam.systemExam.entries.map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: Text('• ${e.key}: ${e.value}', style: line),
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
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Linked Diagnoses:',
        style: context.text.label.copyWith(
          fontWeight: FontWeight.bold,
          color: context.colors.textSecondary,
        ),
      ),
      const SizedBox(height: AppSpacing.xsPlus),
      ...linkedDiagnosisIds.map((diagId) {
        final dxEntry = PatientScope.sessionOrFocused(context)
            .selectedEncounterClinicalEntries
            .firstWhereOrNull((e) => e.id == diagId);
        final dx = dxEntry?.diagnosis;
        if (dx == null) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.xsPlus),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.smPlus,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: AppColors.tint(dx.status.color),
            borderRadius: AppRadius.buttonAll,
            border: Border.all(color: AppColors.tintBorder(dx.status.color)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${dx.diagnosisName}${dx.icd10Code != null ? " (${dx.icd10Code})" : ""}',
                  style: context.text.cardTitle,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppBadge(label: dx.status.displayName, color: dx.status.color),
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
) {
  final colors = context.colors;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(height: 1),
      const SizedBox(height: AppSpacing.smPlus),
      Row(
        children: [
          Icon(
            LucideIcons.paperclip,
            size: AppDimensions.iconXs,
            color: colors.textMuted,
          ),
          const SizedBox(width: AppSpacing.xsPlus),
          Flexible(
            child: Text(
              'Attachments (${attachments.length}):',
              style: context.text.label.copyWith(
                fontWeight: FontWeight.bold,
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: attachments.map((attUrl) {
          final fileName = AttachmentSection.getFileNameFromUrl(attUrl);
          final isPdf = AttachmentSection.isPdfUrl(attUrl);
          return InkWell(
            onTap: () => AttachmentSection.showPreview(context, attUrl),
            borderRadius: AppRadius.buttonAll,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smPlus,
                vertical: AppSpacing.xsPlus,
              ),
              decoration: BoxDecoration(
                color: colors.fill,
                borderRadius: AppRadius.buttonAll,
                border: Border.all(color: colors.borderStrong),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isPdf ? LucideIcons.fileText : LucideIcons.image,
                    size: AppDimensions.iconXs,
                    color: isPdf ? colors.danger : colors.info,
                  ),
                  const SizedBox(width: AppSpacing.xsPlus),
                  // A file name may give way: the file opens on a tap.
                  Flexible(
                    child: Text(
                      fileName,
                      style: context.text.bodySmall.copyWith(
                        color: colors.textBody,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    LucideIcons.eye,
                    size: AppDimensions.iconXs,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    ],
  );
}
