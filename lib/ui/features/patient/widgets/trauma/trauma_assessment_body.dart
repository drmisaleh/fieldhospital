import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/mci_intake.dart';
import '../../../../../data/models/primary_survey.dart';
import '../../../../../data/models/smart_tools/note_snapshot.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../mci/widgets/anatomical_injury_selector.dart';
import '../../controllers/clinical_note_composer_controller.dart';
import 'injury_save.dart';
import 'primary_survey_dialog.dart';

/// The structured body of a trauma assessment (20261231700000), beneath its
/// sections: the visit's primary survey and its injuries, each recorded
/// where it lives (primary_surveys, injuries) and inserted into the note as
/// a snapshot when the clinician chooses.
///
/// Recording is not documenting: a survey recorded here is on the chart at
/// once for the whole team, signed or not. "Insert into note" puts what it
/// says now under the section's heading (Primary survey, Secondary survey)
/// as a block the reader draws as a table, and keeps the record's id in the
/// note (primarySurveyIds, injuryIds), so the note says which record it
/// showed.
class TraumaAssessmentBody extends StatefulWidget {
  final ClinicalNoteComposerController controller;

  const TraumaAssessmentBody({super.key, required this.controller});

  /// The sections the snapshots go under, and the payload keys for the ids.
  static const String surveySection = 'primarySurvey';
  static const String injurySection = 'secondarySurvey';
  static const String surveyIdsKey = 'primarySurveyIds';
  static const String injuryIdsKey = 'injuryIds';

  @override
  State<TraumaAssessmentBody> createState() => _TraumaAssessmentBodyState();
}

class _TraumaAssessmentBodyState extends State<TraumaAssessmentBody> {
  Stream<List<PrimarySurvey>>? _surveys;
  ClinicalService? _encounter;

  ClinicalNoteComposerController get _c => widget.controller;

  DatabaseService? get _db =>
      Get.isRegistered<DatabaseService>() ? Get.find<DatabaseService>() : null;

  String? get _me => Get.isRegistered<AuthController>()
      ? Get.find<AuthController>().user.value?.name
      : null;

  @override
  void initState() {
    super.initState();
    _surveys = _db?.getPrimarySurveysStream(_c.note.encounterId);
    _loadEncounter();
  }

  Future<void> _loadEncounter() async {
    final encounter = await _db?.getEncounterById(_c.note.encounterId);
    if (mounted) setState(() => _encounter = encounter);
  }

  List<AnatomicalInjury> get _injuries =>
      _encounter?.anatomicalInjuries ?? const [];

  bool get _canWrite => _c.isEditable && !(_encounter?.isClosed ?? false);

  /// Appends [fence] under [section]'s heading, as the clinician's own text,
  /// and remembers the ids it shows.
  void _insert(String section, String fence, String idsKey, List<String> ids) {
    final current = (_c.sections[section]?.narrative ?? '').trimRight();
    _c.onNarrativeTyped(
      section,
      current.isEmpty ? fence : '$current\n\n$fence',
    );
    final held = _c.structuredValue(idsKey);
    _c.setStructured(
      idsKey,
      <String>{
        if (held is List) ...held.map((e) => e.toString()),
        ...ids,
      }.toList(),
    );
  }

  Future<void> _recordSurvey(PrimarySurvey? previous) async {
    final db = _db;
    if (db == null) return;
    final saved = await PrimarySurveyDialog.show(
      context,
      patientId: _c.note.patientId,
      encounterId: _c.note.encounterId,
      surveyedByName: _me,
      previous: previous,
      onSave: (survey) => db.recordPrimarySurvey(survey),
    );
    if (saved == true) {
      AppToast.success(
        'Survey recorded',
        'Insert it into the note when ready.',
      );
    }
  }

  Future<void> _editInjuries() async {
    var working = List<AnatomicalInjury>.of(_injuries);
    final edited = await showAppDialog<List<AnatomicalInjury>>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AppDialog(
        title: 'Injuries',
        subtitle: 'Where the patient is injured, and what was found',
        icon: LucideIcons.crosshair,
        color: context.colors.dangerStrong,
        maxWidth: AppDimensions.dialogLarge,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('trauma-body-injuries-save'),
            onPressed: () => Navigator.of(dialogContext).pop(working),
            child: const Text('Save injuries'),
          ),
        ],
        child: AnatomicalInjurySelector(
          initialInjuries: working,
          onChanged: (list) => working = list,
        ),
      ),
    );
    if (edited == null || !mounted) return;
    try {
      final saved = await saveEncounterInjuries(
        context,
        encounterId: _c.note.encounterId,
        injuries: edited,
      );
      if (saved != null) await _loadEncounter();
    } catch (e) {
      if (mounted) AppToast.error('Could not save the injuries', '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final time = DateFormat('HH:mm');
    return Column(
      key: const Key('trauma-assessment-body'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StreamBuilder<List<PrimarySurvey>>(
          stream: _surveys,
          builder: (context, snap) {
            final current = currentSurveys(snap.data ?? const []);
            final latest = current.isEmpty ? null : current.first;
            return AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSectionHeader(
                    title: 'Primary survey',
                    subtitle: latest == null
                        ? 'No survey recorded on this visit yet.'
                        : 'Latest at ${time.format(latest.surveyedAt)}'
                              '${latest.surveyedByName == null ? '' : ' by ${latest.surveyedByName}'}',
                    icon: LucideIcons.shieldAlert,
                    color: colors.dangerStrong,
                    tintTitle: false,
                  ),
                  if (latest != null) ...[
                    if (latest.criticalFindings.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      SurveyCriticalBanner(findings: latest.criticalFindings),
                    ],
                    const SizedBox(height: AppSpacing.xs),
                    for (final e in latest.letterSummaries.entries)
                      AppDetailRow(
                        label: '${e.key.letter}  ${e.key.label}',
                        value: e.value,
                      ),
                  ],
                  if (_canWrite) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('trauma-body-record-survey'),
                          onPressed: () => _recordSurvey(latest),
                          icon: const Icon(
                            LucideIcons.plus,
                            size: AppDimensions.iconSm,
                          ),
                          label: Text(
                            latest == null ? 'Record survey' : 'Repeat survey',
                          ),
                        ),
                        if (latest != null)
                          FilledButton.icon(
                            key: const Key('trauma-body-insert-survey'),
                            onPressed: () => _insert(
                              TraumaAssessmentBody.surveySection,
                              NoteSnapshot.ofSurvey(latest).toFence(),
                              TraumaAssessmentBody.surveyIdsKey,
                              [latest.id],
                            ),
                            icon: const Icon(
                              LucideIcons.filePlus,
                              size: AppDimensions.iconSm,
                            ),
                            label: const Text('Insert into note'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeader(
                title: 'Injuries (${_injuries.length})',
                subtitle: "The visit's injury list, shared with the chart",
                icon: LucideIcons.crosshair,
                color: colors.dangerStrong,
                tintTitle: false,
              ),
              if (_injuries.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xsPlus,
                  runSpacing: AppSpacing.xsPlus,
                  children: [
                    for (final i in _injuries)
                      AppBadge(label: i.label, color: colors.dangerStrong),
                  ],
                ),
              ],
              if (_canWrite) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('trauma-body-edit-injuries'),
                      onPressed: _encounter == null ? null : _editInjuries,
                      icon: const Icon(
                        LucideIcons.crosshair,
                        size: AppDimensions.iconSm,
                      ),
                      label: const Text('Edit injuries'),
                    ),
                    FilledButton.icon(
                      key: const Key('trauma-body-insert-injuries'),
                      onPressed: _encounter == null
                          ? null
                          : () => _insert(
                              TraumaAssessmentBody.injurySection,
                              NoteSnapshot.ofInjuries(
                                _injuries,
                                at: DateTime.now(),
                                by: _me,
                              ).toFence(),
                              TraumaAssessmentBody.injuryIdsKey,
                              [
                                for (final i in _injuries)
                                  if (i.id != null) i.id!,
                              ],
                            ),
                      icon: const Icon(
                        LucideIcons.filePlus,
                        size: AppDimensions.iconSm,
                      ),
                      label: const Text('Insert into note'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
