import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/utils/uuid_v4.dart';
import '../../../../../data/models/primary_survey.dart';
import '../../../../design_system/design_system.dart';

/// Records one `<C>ABCDE` primary survey.
///
/// Every finding is a chip, so the whole survey is in view and nothing
/// needs typing in the resuscitation bay. The survey's id is made when the
/// dialog opens and the dialog saves it itself ([onSave]): a save that fails
/// over a poor connection keeps everything filled in, and the retry is the
/// same survey, never a second one. Pops true once saved.
class PrimarySurveyDialog extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final String? surveyedByName;

  /// The latest survey, offered as a starting point for the next.
  final PrimarySurvey? previous;
  final Future<void> Function(PrimarySurvey survey) onSave;

  const PrimarySurveyDialog({
    super.key,
    required this.patientId,
    required this.encounterId,
    required this.onSave,
    this.surveyedByName,
    this.previous,
  });

  static Future<bool?> show(
    BuildContext context, {
    required String patientId,
    required String encounterId,
    required Future<void> Function(PrimarySurvey survey) onSave,
    String? surveyedByName,
    PrimarySurvey? previous,
  }) => showAppDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PrimarySurveyDialog(
      patientId: patientId,
      encounterId: encounterId,
      onSave: onSave,
      surveyedByName: surveyedByName,
      previous: previous,
    ),
  );

  @override
  State<PrimarySurveyDialog> createState() => _PrimarySurveyDialogState();
}

/// The verbal score's chip for an intubated patient.
const _verbalUntestable = 0;

const _gcsEyeLabels = {
  4: 'Spontaneous',
  3: 'To voice',
  2: 'To pain',
  1: 'None',
};
const _gcsVerbalLabels = {
  5: 'Oriented',
  4: 'Confused',
  3: 'Words',
  2: 'Sounds',
  1: 'None',
  _verbalUntestable: 'Intubated (T)',
};
const _gcsMotorLabels = {
  6: 'Obeys',
  5: 'Localises',
  4: 'Withdraws',
  3: 'Flexion',
  2: 'Extension',
  1: 'None',
};
const _pupilSizes = <double>[2, 3, 4, 5, 6, 7, 8];

class _PrimarySurveyDialogState extends State<PrimarySurveyDialog> {
  final String _id = newUuidV4();
  DateTime? _surveyedAt;

  CatastrophicHaemorrhage? _haemorrhage;
  DateTime? _tourniquetAt;
  SurveyAirway? _airway;
  CSpine? _cSpine;
  List<BreathingFinding> _breathing = const [];
  List<BreathingIntervention> _breathingInterventions = const [];
  SurveyCirculation? _circulation;
  List<VascularAccess> _access = const [];
  bool? _pelvicBinder;
  int? _gcsEye;
  int? _gcsVerbal;
  int? _gcsMotor;
  Avpu? _avpu;
  double? _leftMm;
  bool? _leftReactive;
  double? _rightMm;
  bool? _rightReactive;
  List<ExposureFinding> _exposure = const [];
  EfastResult? _efast;
  List<EfastSite> _efastSites = const [];
  final _notes = TextEditingController();

  bool _saving = false;
  String? _saveError;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  PrimarySurvey _build() {
    final notes = _notes.text.trim();
    PupilReading? pupil(double? mm, bool? reactive) =>
        mm == null && reactive == null
        ? null
        : PupilReading(mm: mm, reactive: reactive);
    return PrimarySurvey(
      id: _id,
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      surveyedAt: _surveyedAt ?? DateTime.now(),
      surveyedByName: widget.surveyedByName,
      haemorrhage: _haemorrhage,
      tourniquetAt: _haemorrhage == CatastrophicHaemorrhage.tourniquet
          ? _tourniquetAt
          : null,
      airway: _airway,
      cSpine: _cSpine,
      breathing: _breathing,
      breathingInterventions: _breathingInterventions,
      circulation: _circulation,
      access: _access,
      pelvicBinder: _pelvicBinder,
      gcsEye: _gcsEye,
      gcsVerbal: _gcsVerbal == _verbalUntestable ? null : _gcsVerbal,
      gcsVerbalUntestable: _gcsVerbal == _verbalUntestable,
      gcsMotor: _gcsMotor,
      avpu: _avpu,
      leftPupil: pupil(_leftMm, _leftReactive),
      rightPupil: pupil(_rightMm, _rightReactive),
      exposure: _exposure,
      efast: _efast,
      efastSites: (_efast?.hasSites ?? false) ? _efastSites : const [],
      notes: notes.isEmpty ? null : notes,
    );
  }

  /// Starts from the last survey's findings; the time is now's.
  void _copyPrevious(PrimarySurvey p) {
    setState(() {
      _haemorrhage = p.haemorrhage;
      _tourniquetAt = p.tourniquetAt;
      _airway = p.airway;
      _cSpine = p.cSpine;
      _breathing = p.breathing;
      _breathingInterventions = p.breathingInterventions;
      _circulation = p.circulation;
      _access = p.access;
      _pelvicBinder = p.pelvicBinder;
      _gcsEye = p.gcsEye;
      _gcsVerbal = p.gcsVerbalUntestable ? _verbalUntestable : p.gcsVerbal;
      _gcsMotor = p.gcsMotor;
      _avpu = p.avpu;
      _leftMm = p.leftPupil?.mm;
      _leftReactive = p.leftPupil?.reactive;
      _rightMm = p.rightPupil?.mm;
      _rightReactive = p.rightPupil?.reactive;
      _exposure = p.exposure;
      _efast = p.efast;
      _efastSites = p.efastSites;
    });
  }

  bool _isEmpty(PrimarySurvey s) =>
      s.letterSummaries.isEmpty && (s.notes ?? '').isEmpty;

  /// A clock time today, or yesterday when that time has not come yet.
  static DateTime _atLatest(TimeOfDay t, DateTime now) {
    final at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    return at.isAfter(now) ? at.subtract(const Duration(days: 1)) : at;
  }

  Future<DateTime?> _pickTime(DateTime? current) async {
    final now = DateTime.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current ?? now),
    );
    return picked == null ? null : _atLatest(picked, now);
  }

  Future<void> _save() async {
    final survey = _build();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave(survey);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final survey = _build();
    final error = survey.error;
    final critical = survey.criticalFindings;
    final colors = context.colors;
    final time = DateFormat('HH:mm');
    final previous = widget.previous;

    return AppDialog(
      title: 'Primary survey',
      subtitle: '<C>ABCDE',
      icon: LucideIcons.shieldAlert,
      color: colors.dangerStrong,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('primary-survey-save'),
          onPressed: _saving || error != null || _isEmpty(survey)
              ? null
              : _save,
          child: Text(_saving ? 'Saving…' : 'Save survey'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('primary-survey-time'),
                onPressed: () async {
                  final at = await _pickTime(_surveyedAt);
                  if (at != null) setState(() => _surveyedAt = at);
                },
                icon: const Icon(LucideIcons.clock, size: AppDimensions.iconSm),
                label: Text(
                  _surveyedAt == null
                      ? 'Surveyed now'
                      : 'Surveyed at ${time.format(_surveyedAt!)}',
                ),
              ),
              if (previous != null)
                TextButton.icon(
                  key: const Key('primary-survey-copy'),
                  onPressed: () => _copyPrevious(previous),
                  icon: const Icon(
                    LucideIcons.copy,
                    size: AppDimensions.iconSm,
                  ),
                  label: Text(
                    'Start from the survey at ${time.format(previous.surveyedAt)}',
                  ),
                ),
            ],
          ),
          _letter(SurveyLetter.haemorrhage),
          AppChoiceGroup<CatastrophicHaemorrhage>(
            label: 'Bleeding',
            keyPrefix: 'ps-haemorrhage',
            options: CatastrophicHaemorrhage.values,
            value: _haemorrhage,
            clearable: true,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _haemorrhage = v),
          ),
          if (_haemorrhage == CatastrophicHaemorrhage.tourniquet) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('ps-tourniquet-time'),
                onPressed: () async {
                  final at = await _pickTime(_tourniquetAt);
                  if (at != null) setState(() => _tourniquetAt = at);
                },
                icon: const Icon(LucideIcons.timer, size: AppDimensions.iconSm),
                label: Text(
                  _tourniquetAt == null
                      ? 'When did it go on?'
                      : 'On since ${time.format(_tourniquetAt!)}',
                ),
              ),
            ),
          ],
          _letter(SurveyLetter.airway),
          AppChoiceGroup<SurveyAirway>(
            label: 'Airway',
            keyPrefix: 'ps-airway',
            options: SurveyAirway.values,
            value: _airway,
            clearable: true,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _airway = v),
          ),
          const SizedBox(height: AppSpacing.md),
          AppChoiceGroup<CSpine>(
            label: 'Cervical spine',
            keyPrefix: 'ps-cspine',
            options: CSpine.values,
            value: _cSpine,
            clearable: true,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _cSpine = v),
          ),
          _letter(SurveyLetter.breathing),
          AppMultiChoiceGroup<BreathingFinding>(
            label: 'Findings',
            keyPrefix: 'ps-breathing',
            options: BreathingFinding.values,
            values: _breathing,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _breathing = v),
          ),
          const SizedBox(height: AppSpacing.md),
          AppMultiChoiceGroup<BreathingIntervention>(
            label: 'Done',
            keyPrefix: 'ps-breathing-done',
            options: BreathingIntervention.values,
            values: _breathingInterventions,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _breathingInterventions = v),
          ),
          _letter(SurveyLetter.circulation),
          AppChoiceGroup<SurveyCirculation>(
            label: 'Circulation',
            keyPrefix: 'ps-circulation',
            options: SurveyCirculation.values,
            value: _circulation,
            clearable: true,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _circulation = v),
          ),
          const SizedBox(height: AppSpacing.md),
          AppMultiChoiceGroup<VascularAccess>(
            label: 'Access',
            keyPrefix: 'ps-access',
            options: VascularAccess.values,
            values: _access,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _access = v),
          ),
          const SizedBox(height: AppSpacing.md),
          AppChoiceGroup<bool>(
            label: 'Pelvic binder',
            keyPrefix: 'ps-binder',
            options: const [true, false],
            value: _pelvicBinder,
            clearable: true,
            labelOf: (v) => v ? 'On' : 'Not on',
            onChanged: (v) => setState(() => _pelvicBinder = v),
          ),
          _letter(SurveyLetter.disability),
          AppChoiceGroup<int>(
            label: 'GCS eyes',
            keyPrefix: 'ps-gcs-e',
            options: _gcsEyeLabels.keys.toList(),
            value: _gcsEye,
            clearable: true,
            labelOf: (v) => '$v ${_gcsEyeLabels[v]}',
            onChanged: (v) => setState(() => _gcsEye = v),
          ),
          const SizedBox(height: AppSpacing.md),
          AppChoiceGroup<int>(
            label: 'GCS verbal',
            keyPrefix: 'ps-gcs-v',
            options: _gcsVerbalLabels.keys.toList(),
            value: _gcsVerbal,
            clearable: true,
            labelOf: (v) => v == _verbalUntestable
                ? _gcsVerbalLabels[v]!
                : '$v ${_gcsVerbalLabels[v]}',
            onChanged: (v) => setState(() => _gcsVerbal = v),
          ),
          const SizedBox(height: AppSpacing.md),
          AppChoiceGroup<int>(
            label: 'GCS motor',
            keyPrefix: 'ps-gcs-m',
            options: _gcsMotorLabels.keys.toList(),
            value: _gcsMotor,
            clearable: true,
            labelOf: (v) => '$v ${_gcsMotorLabels[v]}',
            onChanged: (v) => setState(() => _gcsMotor = v),
          ),
          if (survey.gcsText != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(survey.gcsText!, style: context.text.clinicalValue),
          ],
          const SizedBox(height: AppSpacing.md),
          AppChoiceGroup<Avpu>(
            label: 'AVPU (when GCS is not scored)',
            keyPrefix: 'ps-avpu',
            options: Avpu.values,
            value: _avpu,
            clearable: true,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _avpu = v),
          ),
          const SizedBox(height: AppSpacing.md),
          _pupil(
            side: 'Left',
            keyPrefix: 'ps-pupil-left',
            mm: _leftMm,
            reactive: _leftReactive,
            onMm: (v) => setState(() => _leftMm = v),
            onReactive: (v) => setState(() => _leftReactive = v),
          ),
          const SizedBox(height: AppSpacing.md),
          _pupil(
            side: 'Right',
            keyPrefix: 'ps-pupil-right',
            mm: _rightMm,
            reactive: _rightReactive,
            onMm: (v) => setState(() => _rightMm = v),
            onReactive: (v) => setState(() => _rightReactive = v),
          ),
          _letter(SurveyLetter.exposure),
          AppMultiChoiceGroup<ExposureFinding>(
            label: 'Exposure',
            keyPrefix: 'ps-exposure',
            options: ExposureFinding.values,
            values: _exposure,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _exposure = v),
          ),
          _letter(SurveyLetter.efast),
          AppChoiceGroup<EfastResult>(
            label: 'Extended FAST',
            keyPrefix: 'ps-efast',
            options: EfastResult.values,
            value: _efast,
            clearable: true,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() => _efast = v),
          ),
          if (_efast?.hasSites ?? false) ...[
            const SizedBox(height: AppSpacing.md),
            AppMultiChoiceGroup<EfastSite>(
              label: 'Where',
              keyPrefix: 'ps-efast-site',
              options: EfastSite.values,
              values: _efastSites,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _efastSites = v),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          TextField(
            key: const Key('ps-notes'),
            controller: _notes,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes'),
            onChanged: (_) => setState(() {}),
          ),
          if (critical.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            SurveyCriticalBanner(findings: critical),
          ],
          if (error != null || _saveError != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(error ?? _saveError!, style: context.text.error),
          ],
        ],
      ),
    );
  }

  Widget _letter(SurveyLetter letter) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
    child: Text(
      '${letter.letter}  ${letter.label}',
      style: context.text.cardTitle,
    ),
  );

  Widget _pupil({
    required String side,
    required String keyPrefix,
    required double? mm,
    required bool? reactive,
    required ValueChanged<double?> onMm,
    required ValueChanged<bool?> onReactive,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppChoiceGroup<double>(
        label: '$side pupil (mm)',
        keyPrefix: '$keyPrefix-mm',
        options: _pupilSizes,
        value: mm,
        clearable: true,
        labelOf: (v) => '${v.toInt()}',
        onChanged: onMm,
      ),
      const SizedBox(height: AppSpacing.xs),
      AppChoiceGroup<bool>(
        label: '$side pupil reacts',
        keyPrefix: '$keyPrefix-reactive',
        options: const [true, false],
        value: reactive,
        clearable: true,
        labelOf: (v) => v ? 'Reactive' : 'Fixed',
        onChanged: onReactive,
      ),
    ],
  );
}

/// What makes a survey critical, in the danger colour.
class SurveyCriticalBanner extends StatelessWidget {
  final List<String> findings;

  const SurveyCriticalBanner({super.key, required this.findings});

  @override
  Widget build(BuildContext context) {
    final hue = context.colors.dangerStrong;
    return Container(
      key: const Key('primary-survey-critical'),
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: AppColors.tint(hue),
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: AppColors.tintBorder(hue)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.triangleAlert,
            size: AppDimensions.iconSm,
            color: hue,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              findings.join(' · '),
              style: context.text.body.copyWith(
                color: hue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
