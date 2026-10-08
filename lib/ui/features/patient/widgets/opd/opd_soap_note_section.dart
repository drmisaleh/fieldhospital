import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/diagnosis_form_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../embedded_clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// OPD SOAP note: the visit's progress note, written in the composer with
/// Subjective, Objective, Assessment and Plan as its sections.
class OpdSoapNoteSection extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<DiagnosisModel> diagnoses;
  final bool canEdit;

  /// Puts a visit diagnosis on the patient's problem list, where it
  /// outlives the visit; null hides the action.
  final void Function(DiagnosisModel diagnosis)? onAddToProblemList;

  const OpdSoapNoteSection({
    super.key,
    required this.encounter,
    required this.patient,
    this.diagnoses = const [],
    this.canEdit = true,
    this.onAddToProblemList,
  });

  @override
  State<OpdSoapNoteSection> createState() => _OpdSoapNoteSectionState();
}

class _OpdSoapNoteSectionState extends State<OpdSoapNoteSection> {
  /// A visit diagnosis; one on the problem list says so, and one that is
  /// not offers to go on it.
  Widget _diagnosis(BuildContext context, DiagnosisModel d) {
    final colors = context.colors;
    final label = d.icd10Code == null ? d.diagnosisName : '${d.diagnosisName} (${d.icd10Code})';
    final onList = d.scope == DiagnosisScope.chronicProblem;
    final badge = AppBadge(
      label: onList ? '$label · on problem list' : label,
      color: onList ? colors.info : colors.warningStrong,
      icon: onList ? LucideIcons.listChecks : LucideIcons.activity,
    );
    final add = widget.onAddToProblemList;
    if (onList || add == null || !widget.canEdit) return badge;
    return PopupMenuButton<String>(
      key: Key('opd-diagnosis-menu-${d.id}'),
      tooltip: 'Diagnosis options',
      onSelected: (_) => add(d),
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'problem-list',
          child: Text('Add to Problem List'),
        ),
      ],
      child: badge,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppSectionHeader(
            title: 'SOAP Consultation Note',
            icon: LucideIcons.fileSpreadsheet,
            tintTitle: false,
          ),
          const SizedBox(height: AppSpacing.smPlus),

          // Diagnoses stay beside the note: the assessment section is
          // where they are reasoned about, the diagnosis record is where
          // they are coded.
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Diagnoses: ', style: context.text.label),
              if (widget.diagnoses.isEmpty)
                Text(
                  'No diagnosis logged yet',
                  style: context.text.bodySmall.copyWith(
                    color: colors.textFaint,
                  ),
                )
              else
                for (final d in widget.diagnoses) _diagnosis(context, d),
              if (widget.canEdit)
                TextButton.icon(
                  onPressed: () {
                    DiagnosisFormDialog.show(
                      context,
                      patientId: widget.patient.id,
                      encounterId: widget.encounter.id,
                    );
                  },
                  style: AppButtonStyles.dense(),
                  icon: const Icon(
                    LucideIcons.plus,
                    size: AppDimensions.iconXs,
                  ),
                  label: const Text('Add ICD Diagnosis'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.smPlus),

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
            visitClosed: widget.encounter.isClosed,
          ),
        ],
      ),
    );
  }
}
