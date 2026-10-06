import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/immunisation.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../design_system/design_system.dart';
import '../../patient/controllers/patient_controller.dart';

/// A clinic's childhood vaccination schedule: the doses its care gaps check
/// a child against (vaccine_schedule). Starts from the WHO EPI baseline; a
/// programme moves doses and adds its own. Saved as the baseline (null)
/// until it differs from it.
class ClinicVaccineScheduleDialog extends StatefulWidget {
  final OutpatientClinic clinic;

  const ClinicVaccineScheduleDialog({super.key, required this.clinic});

  static Future<void> show(BuildContext context, OutpatientClinic clinic) => showAppDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ClinicVaccineScheduleDialog(clinic: clinic),
      );

  @override
  State<ClinicVaccineScheduleDialog> createState() => _ClinicVaccineScheduleDialogState();
}

class _ClinicVaccineScheduleDialogState extends State<ClinicVaccineScheduleDialog> {
  late List<EpiDose> _doses = List.of(widget.clinic.schedule);
  bool _saving = false;

  /// Whether the list is the WHO EPI baseline as it stands.
  bool get _isBaseline =>
      _doses.length == epiSchedule.length &&
      [for (var i = 0; i < _doses.length; i++) _same(_doses[i], epiSchedule[i])].every((s) => s);

  static bool _same(EpiDose a, EpiDose b) =>
      a.vaccine == b.vaccine &&
      a.dose == b.dose &&
      a.label == b.label &&
      a.dueAtDays == b.dueAtDays &&
      a.dueAtLabel == b.dueAtLabel;

  Future<void> _add() async {
    final dose = await showAppDialog<EpiDose>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DoseEditor(taken: {for (final d in _doses) '${d.vaccine}#${d.dose}'}),
    );
    if (dose == null || !mounted) return;
    setState(() => _doses = [..._doses, dose]..sort((a, b) => a.dueAtDays.compareTo(b.dueAtDays)));
  }

  Future<void> _save() async {
    if (!Get.isRegistered<PatientController>()) return;
    final patients = Get.find<PatientController>();
    setState(() => _saving = true);
    final latest =
        patients.outpatientClinics.firstWhereOrNull((c) => c.id == widget.clinic.id) ?? widget.clinic;
    await patients.updateOutpatientClinic(
      _isBaseline
          ? latest.copyWith(clearVaccineSchedule: true)
          : latest.copyWith(vaccineSchedule: List.of(_doses)),
      reason: 'Vaccine schedule updated',
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppDialog(
      title: 'Vaccine schedule',
      subtitle: '${widget.clinic.name}: the childhood doses its care gaps check, by the age each '
          'is due.',
      icon: LucideIcons.syringe,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('vaccine-schedule-save'),
          onPressed: _saving ? null : _save,
          child: const Text('Save'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            children: [
              AppBadge(
                label: _isBaseline ? 'WHO EPI baseline' : 'This clinic\'s own schedule',
                color: _isBaseline ? colors.info : colors.accent,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (_doses.isEmpty)
            const AppEmptyState(
              icon: LucideIcons.syringe,
              title: 'No doses',
              message: 'Its care gaps will check no vaccinations. Add doses, or use the baseline.',
            )
          else
            for (final (i, d) in _doses.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Row(
                  key: Key('vaccine-dose-${d.vaccine}-${d.dose}'),
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(d.label, style: context.text.cardTitle),
                          Text('at ${d.dueAtLabel}', style: context.text.caption),
                          AppBadge.neutral(context, '${d.vaccine} ${d.dose}'),
                        ],
                      ),
                    ),
                    IconButton(
                      key: Key('vaccine-dose-remove-${d.vaccine}-${d.dose}'),
                      tooltip: 'Remove ${d.label}',
                      icon: const Icon(LucideIcons.trash2, size: AppDimensions.iconSm),
                      onPressed: _saving ? null : () => setState(() => _doses = [..._doses]..removeAt(i)),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                key: const Key('vaccine-schedule-add'),
                onPressed: _saving ? null : _add,
                icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                label: const Text('Add dose'),
              ),
              if (!_isBaseline)
                TextButton.icon(
                  key: const Key('vaccine-schedule-baseline'),
                  onPressed: _saving ? null : () => setState(() => _doses = List.of(epiSchedule)),
                  icon: const Icon(LucideIcons.rotateCcw, size: AppDimensions.iconSm),
                  label: const Text('Use the WHO EPI baseline'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The age a dose is due at, in the unit a schedule names it in.
enum _AgeUnit {
  days('days', 'day', 1),
  weeks('weeks', 'week', 7),
  months('months', 'month', 30.44);

  const _AgeUnit(this.word, this.one, this.inDays);
  final String word;
  final String one;
  final double inDays;
}

/// A new dose: which vaccine and dose, what it is called, when it is due.
class _DoseEditor extends StatefulWidget {
  /// vaccine#dose already in the schedule.
  final Set<String> taken;

  const _DoseEditor({required this.taken});

  @override
  State<_DoseEditor> createState() => _DoseEditorState();
}

class _DoseEditorState extends State<_DoseEditor> {
  final _form = GlobalKey<FormState>();
  final _vaccine = TextEditingController();
  final _dose = TextEditingController(text: '1');
  final _label = TextEditingController();
  final _age = TextEditingController();
  _AgeUnit _unit = _AgeUnit.months;

  @override
  void dispose() {
    for (final c in [_vaccine, _dose, _label, _age]) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final vaccine = _vaccine.text.trim();
    final dose = int.parse(_dose.text.trim());
    final age = int.parse(_age.text.trim());
    final label = _label.text.trim().isEmpty ? '$vaccine $dose' : _label.text.trim();
    Navigator.of(context).pop(EpiDose(
      vaccine,
      dose,
      label,
      (age * _unit.inDays).round(),
      age == 0 ? 'birth' : '$age ${age == 1 ? _unit.one : _unit.word}',
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Add dose',
      icon: LucideIcons.syringe,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('vaccine-dose-done'), onPressed: _done, child: const Text('Add')),
      ],
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const Key('vaccine-dose-vaccine'),
              controller: _vaccine,
              decoration: const InputDecoration(labelText: 'Vaccine', hintText: 'e.g. YF, MenA, IPV'),
              validator: (v) => (v?.trim().isEmpty ?? true) ? 'Name the vaccine' : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              key: const Key('vaccine-dose-number'),
              controller: _dose,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Dose number (0 for a birth dose)'),
              validator: (v) {
                final n = int.tryParse(v?.trim() ?? '');
                if (n == null || n < 0) return 'A whole number, 0 or more';
                if (widget.taken.contains('${_vaccine.text.trim()}#$n')) return 'Already in the schedule';
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              key: const Key('vaccine-dose-label'),
              controller: _label,
              decoration: const InputDecoration(
                labelText: 'Name on the list (optional)',
                hintText: 'e.g. Yellow fever',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              key: const Key('vaccine-dose-age'),
              controller: _age,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Due at age'),
              validator: (v) {
                final n = int.tryParse(v?.trim() ?? '');
                return n == null || n < 0 ? 'A whole number, 0 for birth' : null;
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xsPlus,
              runSpacing: AppSpacing.xsPlus,
              children: [
                for (final u in _AgeUnit.values)
                  ChoiceChip(
                    key: Key('vaccine-dose-unit-${u.word}'),
                    label: Text(u.word),
                    selected: _unit == u,
                    onSelected: (_) => setState(() => _unit = u),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
