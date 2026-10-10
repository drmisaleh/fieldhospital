import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/checkpoint_form.dart';
import '../../../../data/models/clinical_action_models.dart'
    show ActionCategory;
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/surgical_procedure.dart';
import '../../../design_system/design_system.dart';
import '../../patient/controllers/patient_controller.dart';
import 'clinical_module_field.dart';

/// Adds or edits one checkpoint form: its name, its fields (label, type,
/// options, limits), the rules for when it falls due, and whether it holds
/// discharge.
///
/// A field's key and an option's code are made from its label when the
/// form is first saved and never change after. Once the form has answers,
/// a field or option can be renamed or retired but not removed, and a
/// field's type is fixed: the editor offers Retire where it would offer
/// Remove, as checkpoint_forms_guard would refuse the removal anyway.
class CheckpointFormEditorDialog extends StatefulWidget {
  /// The form to edit, or null to add one.
  final CheckpointForm? form;

  /// Codes already in the catalogue, so a new form's code is unique.
  final Set<String> takenCodes;
  final int nextSortOrder;

  const CheckpointFormEditorDialog({
    super.key,
    this.form,
    this.takenCodes = const {},
    this.nextSortOrder = 0,
  });

  @override
  State<CheckpointFormEditorDialog> createState() =>
      _CheckpointFormEditorDialogState();
}

class _OptionDraft {
  /// Null until the form is saved with it.
  final String? code;
  final TextEditingController label;
  bool retired;

  _OptionDraft({this.code, String label = '', this.retired = false})
    : label = TextEditingController(text: label);

  bool get isNew => code == null;
}

class _FieldDraft {
  /// Null until the form is saved with it.
  final String? key;
  final TextEditingController label;
  final TextEditingController help;
  final TextEditingController unit;
  final TextEditingController min;
  final TextEditingController max;
  CheckpointFieldType type;
  bool required;
  bool allowFuture;
  bool retired;
  final List<_OptionDraft> options;

  _FieldDraft({
    this.key,
    String label = '',
    String? help,
    String? unit,
    num? min,
    num? max,
    this.type = CheckpointFieldType.text,
    this.required = false,
    this.allowFuture = false,
    this.retired = false,
    List<_OptionDraft>? options,
  }) : label = TextEditingController(text: label),
       help = TextEditingController(text: help ?? ''),
       unit = TextEditingController(text: unit ?? ''),
       min = TextEditingController(
         text: min == null ? '' : CheckpointFormField.formatNumber(min),
       ),
       max = TextEditingController(
         text: max == null ? '' : CheckpointFormField.formatNumber(max),
       ),
       options = options ?? [];

  factory _FieldDraft.of(CheckpointFormField f) => _FieldDraft(
    key: f.key,
    label: f.label,
    help: f.help,
    unit: f.unit,
    min: f.min,
    max: f.max,
    type: f.type,
    required: f.required,
    allowFuture: f.allowFuture,
    retired: f.retired,
    options: [
      for (final o in f.options)
        _OptionDraft(code: o.code, label: o.label, retired: o.retired),
    ],
  );

  bool get isNew => key == null;

  void dispose() {
    for (final c in [label, help, unit, min, max]) {
      c.dispose();
    }
    for (final o in options) {
      o.label.dispose();
    }
  }
}

class _RuleDraft {
  CheckpointEvent event;
  final Set<String> serviceLineIds;
  final Set<ServiceType> serviceTypes;
  final Set<ActionCategory> actionCategories;
  final Set<AnatomicalRegion> regions;
  final Set<ClinicalPathwayKind> pathwayKinds;

  /// Comma-separated, as typed.
  final TextEditingController specialties;
  final TextEditingController keywords;

  _RuleDraft(CheckpointTrigger t)
    : event = t.event,
      serviceLineIds = {...t.serviceLineIds},
      serviceTypes = {...t.serviceTypes},
      actionCategories = {...t.actionCategories},
      regions = {...t.regions},
      pathwayKinds = {...t.pathwayKinds},
      specialties = TextEditingController(text: t.specialties.join(', ')),
      keywords = TextEditingController(text: t.keywords.join(', '));

  static List<String> _split(String text) => [
    for (final part in text.split(','))
      if (part.trim().isNotEmpty) part.trim(),
  ];

  CheckpointTrigger toTrigger() => CheckpointTrigger(
    event: event,
    serviceLineIds: serviceLineIds.toList()..sort(),
    serviceTypes: [
      for (final t in ServiceType.values)
        if (serviceTypes.contains(t)) t,
    ],
    actionCategories: [
      for (final c in ActionCategory.values)
        if (actionCategories.contains(c)) c,
    ],
    specialties: _split(specialties.text),
    regions: [
      for (final r in AnatomicalRegion.values)
        if (regions.contains(r)) r,
    ],
    keywords: _split(keywords.text),
    pathwayKinds: [
      for (final k in ClinicalPathwayKind.values)
        if (pathwayKinds.contains(k)) k,
    ],
  );

  void dispose() {
    specialties.dispose();
    keywords.dispose();
  }
}

String _pathwayLabel(ClinicalPathwayKind k) => switch (k) {
  ClinicalPathwayKind.pregnancy => 'Pregnancy',
  ClinicalPathwayKind.stoma => 'Stoma',
  ClinicalPathwayKind.stump => 'Stump',
  ClinicalPathwayKind.physiotherapy => 'Physiotherapy',
  ClinicalPathwayKind.mhpss => 'MHPSS',
  ClinicalPathwayKind.fracture => 'Fracture',
};

class _CheckpointFormEditorDialogState
    extends State<CheckpointFormEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late bool _holdsDischarge;
  late final Set<EncounterDisposition> _holdsDispositions;
  late bool _active;
  late final List<_FieldDraft> _fields;
  late final List<_RuleDraft> _rules;

  /// Whether the form has answers. Null while it is being checked, and
  /// treated as yes until then: the safe way to be wrong.
  bool? _answered;
  String? _error;
  bool _saving = false;

  /// The module whose page lists this form.
  ClinicalModule? _module;

  bool get _editing => widget.form != null;
  bool get _mayBeAnswered => _editing && _answered != false;

  @override
  void initState() {
    super.initState();
    final form = widget.form;
    _name = TextEditingController(text: form?.name ?? '');
    _description = TextEditingController(text: form?.description ?? '');
    _holdsDischarge = form?.requiredForDischarge ?? false;
    _holdsDispositions = {
      ...(form?.holdsDispositions ?? CheckpointForm.defaultHoldsDispositions),
    };
    _active = form?.active ?? true;
    _module = form?.clinicalModule;
    _fields = form == null
        ? [_FieldDraft()]
        : [for (final f in form.fields) _FieldDraft.of(f)];
    _rules = [
      for (final t in form?.triggers ?? const <CheckpointTrigger>[])
        _RuleDraft(t),
    ];
    if (form == null) {
      _answered = false;
    } else {
      _checkAnswered(form.id);
    }
  }

  Future<void> _checkAnswered(String formId) async {
    try {
      final answered = await Get.find<PatientController>().patientRepo
          .checkpointFormHasResponses(formId);
      if (mounted) setState(() => _answered = answered);
    } catch (_) {
      // Leave it unknown: the editor keeps offering Retire, which is always
      // allowed.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    for (final f in _fields) {
      f.dispose();
    }
    for (final r in _rules) {
      r.dispose();
    }
    super.dispose();
  }

  /// A field that existed before this edit and may hold answers: it is
  /// retired, not removed, and keeps its type.
  bool _locked(_FieldDraft f) => !f.isNew && _mayBeAnswered;
  bool _optionLocked(_FieldDraft f, _OptionDraft o) =>
      !o.isNew && !f.isNew && _mayBeAnswered;

  /// The form as it would be saved, or a reason it cannot be.
  (CheckpointForm?, String?) _build() {
    final keys = <String>{
      for (final f in _fields)
        if (f.key != null) f.key!,
    };
    final fields = <CheckpointFormField>[];
    for (final d in _fields) {
      final label = d.label.text.trim();
      num? parse(TextEditingController c, String what) {
        final text = c.text.trim();
        if (text.isEmpty) return null;
        final n = num.tryParse(text);
        // "NaN", "Infinity" and "1e400" parse, and no answer can meet them.
        if (n == null || !n.isFinite) {
          throw FormatException('The $what of "$label" is not a number.');
        }
        return n;
      }

      final num? min;
      final num? max;
      try {
        min = d.type.isNumeric ? parse(d.min, 'lowest value') : null;
        max = d.type.isNumeric ? parse(d.max, 'highest value') : null;
      } on FormatException catch (e) {
        return (null, e.message);
      }
      final key = d.key ?? checkpointKeyFromLabel(label, taken: keys);
      keys.add(key);
      final codes = <String>{
        for (final o in d.options)
          if (o.code != null) o.code!,
      };
      final options = <CheckpointFormOption>[];
      for (final o in d.options) {
        final optionLabel = o.label.text.trim();
        // An empty row left at the end of the list is not an option.
        if (o.isNew && optionLabel.isEmpty) continue;
        final code =
            o.code ??
            checkpointKeyFromLabel(
              optionLabel,
              taken: codes,
              fallback: 'option',
              mayStartWithDigit: true,
            );
        codes.add(code);
        options.add(
          CheckpointFormOption(
            code: code,
            label: optionLabel,
            retired: o.retired,
          ),
        );
      }
      fields.add(
        CheckpointFormField(
          key: key,
          label: label,
          type: d.type,
          required: d.required,
          help: d.help.text,
          unit: d.unit.text,
          min: min,
          max: max,
          allowFuture: d.allowFuture,
          options: options,
          retired: d.retired,
        ),
      );
    }

    final previous = widget.form;
    final form = CheckpointForm(
      id: previous?.id ?? '',
      code:
          previous?.code ??
          checkpointKeyFromLabel(
            _name.text,
            taken: widget.takenCodes,
            fallback: 'form',
          ),
      name: _name.text.trim(),
      description: _description.text,
      fields: fields,
      triggers: [for (final r in _rules) r.toTrigger()],
      requiredForDischarge: _holdsDischarge,
      holdsDispositions: {..._holdsDispositions},
      active: _active,
      sortOrder: previous?.sortOrder ?? widget.nextSortOrder,
      version: previous?.version ?? 1,
      clinicalModule: _module,
      createdAt: previous?.createdAt,
      // The version this editor opened: a save over a newer one is refused.
      updatedAt: previous?.updatedAt,
    );
    final error = form.schemaError();
    if (error != null) return (null, error);
    if (previous != null && _mayBeAnswered) {
      final guard = CheckpointForm.answeredChangeError(previous, form);
      if (guard != null) return (null, guard);
    }
    return (form, null);
  }

  Future<void> _save() async {
    final (form, error) = _build();
    if (form == null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final repo = Get.find<PatientController>().patientRepo;
    try {
      if (_editing) {
        await repo.updateCheckpointForm(form);
      } else {
        await repo.addCheckpointForm(form);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      AppToast.success(
        _editing ? 'Care prompt saved' : 'Care prompt added',
        '${form.name} has ${form.liveFields.length} '
        '${form.liveFields.length == 1 ? 'field' : 'fields'}.',
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$e'.replaceFirst('Bad state: ', '');
        });
      }
    }
  }

  void _move(int index, int by) {
    final to = index + by;
    if (to < 0 || to >= _fields.length) return;
    setState(() {
      final f = _fields.removeAt(index);
      _fields.insert(to, f);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final code = widget.form?.code;
    return AppDialog(
      key: const Key('checkpoint-form-editor'),
      title: _editing ? 'Edit Care Prompt' : 'New Care Prompt',
      subtitle: code == null ? null : 'Code $code',
      icon: LucideIcons.clipboardList,
      maxWidth: AppDimensions.dialogXLarge,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('checkpoint-form-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save Care Prompt'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('checkpoint-form-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'Form name'),
          ),
          const SizedBox(height: AppSpacing.field),
          TextField(
            key: const Key('checkpoint-form-description'),
            controller: _description,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          ClinicalModuleField(
            key: const Key('checkpoint-form-clinical-module'),
            value: _module,
            helperText:
                "Listed on that module's page, to fill in at any time. When "
                'it falls due is still the rules below.',
            onChanged: (m) => setState(() => _module = m),
          ),
          const SizedBox(height: AppSpacing.sm),
          SwitchListTile(
            key: const Key('checkpoint-form-holds-discharge'),
            contentPadding: EdgeInsets.zero,
            value: _holdsDischarge,
            onChanged: (v) => setState(() => _holdsDischarge = v),
            title: const Text('Holds discharge'),
            subtitle: const Text(
              'When this form is due, the patient cannot leave the ways '
              'chosen below until it is signed.',
            ),
          ),
          if (_holdsDischarge) _holdsDispositionsPicker(context),
          if (_editing)
            SwitchListTile(
              key: const Key('checkpoint-form-active'),
              contentPadding: EdgeInsets.zero,
              value: _active,
              onChanged: (v) => setState(() => _active = v),
              title: const Text('Active'),
              subtitle: const Text(
                'An inactive form is not asked. Its answers are kept.',
              ),
            ),
          if (_editing && _answered != false) ...[
            const SizedBox(height: AppSpacing.sm),
            AppInset(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.info,
                    size: AppDimensions.iconSm,
                    color: colors.infoStrong,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      _answered == null
                          ? 'Checking whether this form has answers…'
                          : 'This form has answers. Fields and options can '
                                'be renamed or retired, but not removed, and '
                                "a field's type is fixed.",
                      style: context.text.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.section),
          Text('Fields', style: context.text.sectionTitle),
          const SizedBox(height: AppSpacing.sm),
          for (final (i, f) in _fields.indexed) ...[
            _fieldEditor(context, i, f),
            const SizedBox(height: AppSpacing.md),
          ],
          Wrap(
            children: [
              OutlinedButton.icon(
                key: const Key('checkpoint-form-add-field'),
                icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                label: const Text('Add field'),
                onPressed: () => setState(() => _fields.add(_FieldDraft())),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.section),
          Text('When is it due?', style: context.text.sectionTitle),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _rules.isEmpty
                ? 'No rules: the form is only started by hand from the chart.'
                : 'Any one rule makes the form due. Leave a filter empty to '
                      'match everything.',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final (i, r) in _rules.indexed) ...[
            _ruleEditor(context, i, r),
            const SizedBox(height: AppSpacing.md),
          ],
          Wrap(
            children: [
              OutlinedButton.icon(
                key: const Key('checkpoint-form-add-rule'),
                icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                label: const Text('Add rule'),
                onPressed: () => setState(
                  () => _rules.add(
                    _RuleDraft(
                      const CheckpointTrigger(event: CheckpointEvent.admission),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              _error!,
              key: const Key('checkpoint-form-error'),
              style: context.text.error,
            ),
          ],
        ],
      ),
    );
  }

  Widget _fieldEditor(BuildContext context, int index, _FieldDraft f) {
    final colors = context.colors;
    final locked = _locked(f);
    final heading = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('FIELD ${index + 1}', style: context.text.overline),
        if (f.retired) AppBadge.neutral(context, 'Retired'),
        ListenableBuilder(
          listenable: f.label,
          builder: (context, _) {
            final key =
                f.key ??
                checkpointKeyFromLabel(
                  f.label.text,
                  taken: {
                    for (final other in _fields)
                      if (other != f && other.key != null) other.key!,
                  },
                );
            return Text('Stored as $key', style: context.text.caption);
          },
        ),
      ],
    );
    final controls = Wrap(
      spacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          tooltip: 'Move up',
          icon: const Icon(LucideIcons.arrowUp, size: AppDimensions.iconSm),
          onPressed: index == 0 ? null : () => _move(index, -1),
        ),
        IconButton(
          tooltip: 'Move down',
          icon: const Icon(LucideIcons.arrowDown, size: AppDimensions.iconSm),
          onPressed: index == _fields.length - 1 ? null : () => _move(index, 1),
        ),
        if (locked)
          TextButton(
            key: Key('checkpoint-field-retire-$index'),
            style: AppButtonStyles.dense(),
            onPressed: () => setState(() => f.retired = !f.retired),
            child: Text(f.retired ? 'Restore' : 'Retire'),
          )
        else
          IconButton(
            key: Key('checkpoint-field-remove-$index'),
            tooltip: 'Remove field',
            icon: Icon(
              LucideIcons.trash2,
              size: AppDimensions.iconSm,
              color: colors.dangerStrong,
            ),
            onPressed: () => setState(() {
              _fields.removeAt(index).dispose();
            }),
          ),
      ],
    );

    // The check tiles paint their ink on the nearest Material; without one
    // inside the inset, its fill would hide it.
    return AppInset(
      key: ObjectKey(f),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: AppSpacing.xs,
              children: [heading, controls],
            ),
            if (f.retired)
              Text(
                '${f.label.text} is no longer asked. Answers already given '
                'keep it.',
                style: context.text.bodySmall,
              )
            else ...[
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: Key('checkpoint-field-label-$index'),
                controller: f.label,
                decoration: const InputDecoration(labelText: 'Label'),
              ),
              const SizedBox(height: AppSpacing.field),
              DropdownButtonFormField<CheckpointFieldType>(
                key: Key('checkpoint-field-type-$index'),
                initialValue: f.type,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Type',
                  helperText: locked ? 'Fixed: the field has answers.' : null,
                ),
                items: [
                  for (final t in CheckpointFieldType.values)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: locked
                    ? null
                    : (t) => setState(() {
                        if (t == null) return;
                        f.type = t;
                        if (t.hasOptions && f.options.isEmpty) {
                          f.options.add(_OptionDraft());
                        }
                      }),
              ),
              CheckboxListTile(
                key: Key('checkpoint-field-required-$index'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: f.required,
                onChanged: (v) => setState(() => f.required = v ?? false),
                title: const Text('Required to sign'),
              ),
              TextField(
                controller: f.help,
                decoration: const InputDecoration(labelText: 'Hint (optional)'),
              ),
              if (f.type.isNumeric) ...[
                const SizedBox(height: AppSpacing.field),
                TextField(
                  controller: f.unit,
                  decoration: const InputDecoration(
                    labelText: 'Unit (optional)',
                  ),
                ),
                const SizedBox(height: AppSpacing.field),
                TextField(
                  key: Key('checkpoint-field-min-$index'),
                  controller: f.min,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Lowest value (optional)',
                  ),
                ),
                const SizedBox(height: AppSpacing.field),
                TextField(
                  key: Key('checkpoint-field-max-$index'),
                  controller: f.max,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Highest value (optional)',
                  ),
                ),
              ],
              if (f.type.isTemporal)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: f.allowFuture,
                  onChanged: (v) => setState(() => f.allowFuture = v ?? false),
                  title: const Text('May be in the future'),
                ),
              if (f.type.hasOptions) ...[
                const SizedBox(height: AppSpacing.sm),
                Text('Options', style: context.text.label),
                const SizedBox(height: AppSpacing.xs),
                for (final (j, o) in f.options.indexed)
                  _optionRow(context, index, j, f, o),
                Wrap(
                  children: [
                    TextButton.icon(
                      key: Key('checkpoint-field-add-option-$index'),
                      style: AppButtonStyles.dense(),
                      icon: const Icon(
                        LucideIcons.plus,
                        size: AppDimensions.iconSm,
                      ),
                      label: const Text('Add option'),
                      onPressed: () =>
                          setState(() => f.options.add(_OptionDraft())),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _optionRow(
    BuildContext context,
    int fieldIndex,
    int optionIndex,
    _FieldDraft f,
    _OptionDraft o,
  ) {
    final locked = _optionLocked(f, o);
    return Padding(
      key: ObjectKey(o),
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              key: Key('checkpoint-option-$fieldIndex-$optionIndex'),
              controller: o.label,
              enabled: !o.retired,
              decoration: InputDecoration(
                labelText: 'Option ${optionIndex + 1}',
                helperText: o.retired
                    ? 'Retired: kept on answers that hold it'
                    : (o.code == null ? null : 'Stored as ${o.code}'),
                helperMaxLines: 2,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          if (locked)
            TextButton(
              style: AppButtonStyles.dense(),
              onPressed: () => setState(() => o.retired = !o.retired),
              child: Text(o.retired ? 'Restore' : 'Retire'),
            )
          else
            IconButton(
              key: Key('checkpoint-option-remove-$fieldIndex-$optionIndex'),
              tooltip: 'Remove option',
              icon: const Icon(LucideIcons.x, size: AppDimensions.iconSm),
              onPressed: () => setState(() {
                f.options.removeAt(optionIndex).label.dispose();
              }),
            ),
        ],
      ),
    );
  }

  /// Which ways of leaving the form holds. A death or leaving against
  /// advice is never offered: nothing may stop it being recorded.
  Widget _holdsDispositionsPicker(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Holds', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final d in CheckpointForm.holdableDispositions)
              FilterChip(
                key: Key('checkpoint-form-holds-${d.name}'),
                label: Text(switch (d) {
                  EncounterDisposition.dischargeHome => 'Discharge home',
                  EncounterDisposition.scheduleOpd => 'OPD follow-up',
                  EncounterDisposition.referToHospital => 'Referral out',
                  EncounterDisposition.inpatientAdmission => 'Admission',
                  _ => d.displayName,
                }),
                selected: _holdsDispositions.contains(d),
                onSelected: (on) => setState(() {
                  on ? _holdsDispositions.add(d) : _holdsDispositions.remove(d);
                }),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'A death or a patient leaving against advice is never held.',
          style: context.text.caption,
        ),
        // Started by hand, or due only through a keyword (a suggestion),
        // the form is never owed, so it holds nothing.
        if (!_rules.any(
          (r) =>
              r.event != CheckpointEvent.manual &&
              (r.keywords.text.trim().isEmpty ||
                  !r.event.filters.contains(CheckpointFilter.keywords)),
        )) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'No rule below makes this form due without a keyword, so it '
            'will not hold anyone. Add a rule, or keywords only suggest it.',
            key: const Key('checkpoint-form-holds-nothing'),
            style: context.text.caption.copyWith(
              color: context.colors.warningStrong,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _ruleEditor(BuildContext context, int index, _RuleDraft r) {
    final colors = context.colors;
    final patientCtrl = Get.find<PatientController>();
    final applies = r.event.filters.toSet();

    Widget chips<T>(
      String label,
      Iterable<T> values,
      Set<T> picked,
      String Function(T) name,
    ) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final v in values)
                FilterChip(
                  label: Text(name(v)),
                  selected: picked.contains(v),
                  onSelected: (on) => setState(() {
                    on ? picked.add(v) : picked.remove(v);
                  }),
                ),
            ],
          ),
        ],
      ),
    );

    Widget words(String label, String hint, TextEditingController c) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: TextField(
        controller: c,
        decoration: InputDecoration(
          labelText: label,
          helperText: hint,
          helperMaxLines: 3,
        ),
      ),
    );

    final serviceLines = [
      for (final l in patientCtrl.serviceLines)
        if (l.isActive || r.serviceLineIds.contains(l.id)) l,
    ];

    return AppInset(
      key: ObjectKey(r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DropdownButtonFormField<CheckpointEvent>(
                  key: Key('checkpoint-rule-event-$index'),
                  initialValue: r.event,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Rule ${index + 1}',
                    helperText: r.event.hint,
                    helperMaxLines: 3,
                  ),
                  items: [
                    for (final e in CheckpointEvent.values)
                      DropdownMenuItem(value: e, child: Text(e.label)),
                  ],
                  onChanged: (e) => setState(() => r.event = e ?? r.event),
                ),
              ),
              IconButton(
                key: Key('checkpoint-rule-remove-$index'),
                tooltip: 'Remove rule',
                icon: Icon(
                  LucideIcons.trash2,
                  size: AppDimensions.iconSm,
                  color: colors.dangerStrong,
                ),
                onPressed: () => setState(() {
                  _rules.removeAt(index).dispose();
                }),
              ),
            ],
          ),
          if (applies.contains(CheckpointFilter.serviceLines))
            serviceLines.isEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: Text(
                      'No service lines are set up; the rule applies to '
                      'every team.',
                      style: context.text.caption,
                    ),
                  )
                : chips(
                    CheckpointFilter.serviceLines.label,
                    serviceLines.map((l) => l.id),
                    r.serviceLineIds,
                    (id) => serviceLines.firstWhere((l) => l.id == id).name,
                  ),
          if (applies.contains(CheckpointFilter.serviceTypes))
            chips(
              CheckpointFilter.serviceTypes.label,
              ServiceType.values,
              r.serviceTypes,
              (t) => t.displayName,
            ),
          if (applies.contains(CheckpointFilter.actionCategories))
            chips(
              CheckpointFilter.actionCategories.label,
              ActionCategory.values,
              r.actionCategories,
              (c) => c.displayName,
            ),
          if (applies.contains(CheckpointFilter.specialties))
            words(
              CheckpointFilter.specialties.label,
              'Separate with commas, e.g. General Surgery, Orthopedics',
              r.specialties,
            ),
          if (applies.contains(CheckpointFilter.regions))
            chips(
              CheckpointFilter.regions.label,
              AnatomicalRegion.values,
              r.regions,
              (reg) => reg.label,
            ),
          if (applies.contains(CheckpointFilter.keywords))
            words(
              CheckpointFilter.keywords.label,
              'Words in the procedure or order name, separated with commas.',
              r.keywords,
            ),
          if (applies.contains(CheckpointFilter.pathwayKinds))
            chips(
              CheckpointFilter.pathwayKinds.label,
              ClinicalPathwayKind.values,
              r.pathwayKinds,
              _pathwayLabel,
            ),
        ],
      ),
    );
  }
}
