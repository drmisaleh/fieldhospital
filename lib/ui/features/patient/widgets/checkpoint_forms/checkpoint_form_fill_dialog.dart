import 'dart:convert';

import 'package:board_datetime_picker/board_datetime_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/checkpoint_form.dart';
import '../../../../design_system/design_system.dart';
import '../../controllers/patient_controller.dart';

/// Fills in one checkpoint form for one encounter: every field drawn from
/// its type, checked as the server will check it, saved as a draft or
/// signed (save_checkpoint_form_response).
///
/// A signed form, or one marked not applicable, opens for amendment:
/// saving signs it again with a reason, and the server keeps the earlier
/// version in its history. One marked entered in error starts again from
/// nothing. A retired field that already holds an answer keeps it, and
/// asks nothing new. Every save names the version it was opened on, so one
/// saved by someone else in the meantime is not overwritten.
class CheckpointFormFillDialog extends StatefulWidget {
  final CheckpointForm form;
  final String encounterId;

  /// The response being continued or amended, or null for a new one.
  final CheckpointFormResponse? response;
  final CheckpointSourceType sourceType;
  final String? sourceId;

  /// What the form is filled in for, e.g. the operation's name.
  final String? sourceLabel;

  /// When "now" is, for the future checks. The clock, unless a test fixes it.
  final DateTime? now;

  const CheckpointFormFillDialog({
    super.key,
    required this.form,
    required this.encounterId,
    this.response,
    this.sourceType = CheckpointSourceType.encounter,
    this.sourceId,
    this.sourceLabel,
    this.now,
  });

  /// Opens the dialog; true when the form was saved.
  static Future<bool> show(
    BuildContext context, {
    required CheckpointForm form,
    required String encounterId,
    CheckpointFormResponse? response,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    String? sourceLabel,
  }) async =>
      await showAppDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CheckpointFormFillDialog(
          form: form,
          encounterId: encounterId,
          response: response,
          sourceType: response?.sourceType ?? sourceType,
          sourceId: response?.sourceId ?? sourceId,
          sourceLabel: sourceLabel,
        ),
      ) ??
      false;

  @override
  State<CheckpointFormFillDialog> createState() =>
      _CheckpointFormFillDialogState();
}

class _CheckpointFormFillDialogState extends State<CheckpointFormFillDialog> {
  late final Map<String, dynamic> _values;
  final Map<String, TextEditingController> _text = {};
  final Map<String, String> _errors = {};
  final _reason = TextEditingController();
  String? _reasonError;
  String? _error;
  bool _saving = false;

  /// The answers as the dialog opened, to tell whether Cancel loses any.
  late final String _opened;

  /// Signed or not applicable: saving is an amendment, with a reason.
  bool get _amending => widget.response?.isDone ?? false;

  /// What this response holds that a new answer is checked against; nothing
  /// once it was entered in error.
  Map<String, dynamic> get _prior {
    final r = widget.response;
    return r == null || r.isEnteredInError ? const {} : r.values;
  }

  /// The fields shown: every live one, and a retired one only where this
  /// response already holds its answer.
  List<CheckpointFormField> get _shown => [
    for (final f in widget.form.fields)
      if (!f.retired || !CheckpointFormField.isBlank(_prior[f.key])) f,
  ];

  @override
  void initState() {
    super.initState();
    _values = {..._prior};
    for (final f in widget.form.fields) {
      if (f.type == CheckpointFieldType.text ||
          f.type == CheckpointFieldType.longText) {
        _text[f.key] = TextEditingController(
          text: _values[f.key]?.toString() ?? '',
        );
      } else if (f.type.isNumeric) {
        final v = _values[f.key];
        _text[f.key] = TextEditingController(
          text: v is num ? CheckpointFormField.formatNumber(v) : '',
        );
      }
    }
    _opened = jsonEncode(_collect());
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  /// The value a text box holds, as the field's type: a finite number where
  /// it parses as one, the text as typed where it does not, so the check
  /// says why.
  Object? _fromText(CheckpointFormField f) {
    final text = _text[f.key]!.text.trim();
    if (text.isEmpty) return null;
    if (!f.type.isNumeric) return text;
    final n = num.tryParse(text);
    return n != null && n.isFinite ? n : text;
  }

  /// Closes without saving, after asking when answers would be lost.
  Future<void> _cancel() async {
    final typed =
        jsonEncode(_collect()) != _opened || _reason.text.trim().isNotEmpty;
    if (typed) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard your answers?'),
          content: const Text(
            'What you typed in this care prompt is thrown away; nothing has '
            'been saved.',
          ),
          actions: [
            TextButton(
              key: const Key('checkpoint-fill-keep'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep'),
            ),
            FilledButton(
              key: const Key('checkpoint-fill-discard'),
              style: FilledButton.styleFrom(
                backgroundColor: ctx.colors.danger,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  Map<String, dynamic> _collect() => {
    for (final f in _shown)
      f.key: _text.containsKey(f.key) ? _fromText(f) : _values[f.key],
  }..removeWhere((_, v) => CheckpointFormField.isBlank(v));

  Future<void> _save({required bool sign}) async {
    final values = _collect();
    final errors = <String, String>{};
    for (final f in _shown) {
      final error = f.validate(
        values[f.key],
        signing: sign,
        prior: _prior[f.key],
        now: widget.now,
      );
      if (error != null) errors[f.key] = error;
    }
    final reason = _reason.text.trim();
    final reasonError = _amending && reason.isEmpty
        ? 'Say why the care prompt is amended.'
        : null;
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
      _reasonError = reasonError;
      _error = errors.isEmpty
          ? reasonError
          : errors.length == 1
          ? errors.values.single
          : '${errors.length} answers need attention.';
    });
    if (errors.isNotEmpty || reasonError != null) return;

    setState(() => _saving = true);
    try {
      await Get.find<PatientController>().patientRepo
          .saveCheckpointFormResponse(
            formId: widget.form.id,
            encounterId: widget.encounterId,
            values: values,
            sign: sign,
            sourceType: widget.sourceType,
            sourceId: widget.sourceId,
            basedOn: widget.response?.updatedAt,
            reason: _amending ? reason : null,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      AppToast.success(
        sign
            ? (_amending ? 'Amendment signed' : 'Care prompt signed')
            : 'Draft saved',
        widget.form.name,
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final subtitle = [
      ?widget.sourceLabel,
      ?widget.form.description,
    ].join(' · ');
    return AppDialog(
      key: const Key('checkpoint-fill-dialog'),
      title: widget.form.name,
      subtitle: subtitle.isEmpty ? null : subtitle,
      icon: LucideIcons.clipboardList,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          key: const Key('checkpoint-fill-cancel'),
          onPressed: _saving ? null : _cancel,
          child: const Text('Cancel'),
        ),
        if (!_amending)
          OutlinedButton(
            key: const Key('checkpoint-fill-draft'),
            onPressed: _saving ? null : () => _save(sign: false),
            child: const Text('Save draft'),
          ),
        FilledButton(
          key: const Key('checkpoint-fill-sign'),
          onPressed: _saving ? null : () => _save(sign: true),
          child: Text(_amending ? 'Sign amendment' : 'Sign'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_amending) ...[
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
                      widget.response!.isWaived
                          ? 'Marked not applicable by '
                                '${widget.response!.signedByName ?? 'a clinician'}. '
                                'Signing it records an amendment; the earlier '
                                'version is kept.'
                          : 'Signed by '
                                '${widget.response!.signedByName ?? 'a clinician'}. '
                                'Signing again records an amendment; the '
                                'earlier answers are kept.',
                      style: context.text.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          for (final f in _shown) ...[
            _field(context, f),
            const SizedBox(height: AppSpacing.field),
          ],
          if (_amending) ...[
            TextField(
              key: const Key('checkpoint-fill-reason'),
              controller: _reason,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: 'Why is it amended? *',
                helperText: 'Kept with the earlier version.',
                errorText: _reasonError,
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: AppSpacing.field),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _error!,
              key: const Key('checkpoint-fill-error'),
              style: context.text.error,
            ),
          ],
        ],
      ),
    );
  }

  String _label(CheckpointFormField f) =>
      f.required && !f.retired ? '${f.label} *' : f.label;

  Widget _field(BuildContext context, CheckpointFormField f) {
    final error = _errors[f.key];
    final helper = f.retired ? 'No longer asked; kept as answered.' : f.help;
    switch (f.type) {
      case CheckpointFieldType.text:
      case CheckpointFieldType.longText:
      case CheckpointFieldType.number:
      case CheckpointFieldType.integer:
        final long = f.type == CheckpointFieldType.longText;
        return TextField(
          key: Key('checkpoint-fill-${f.key}'),
          controller: _text[f.key],
          enabled: !f.retired,
          minLines: long ? 3 : 1,
          maxLines: long ? 8 : 1,
          keyboardType: f.type.isNumeric
              ? TextInputType.numberWithOptions(
                  decimal: f.type == CheckpointFieldType.number,
                  signed: f.min == null || f.min! < 0,
                )
              : (long ? TextInputType.multiline : TextInputType.text),
          decoration: InputDecoration(
            labelText: _label(f),
            helperText: helper,
            helperMaxLines: 3,
            suffixText: f.unit,
            errorText: error,
            errorMaxLines: 3,
          ),
        );
      case CheckpointFieldType.date:
      case CheckpointFieldType.datetime:
        return _whenField(context, f, helper, error);
      case CheckpointFieldType.yesNo:
      case CheckpointFieldType.singleChoice:
      case CheckpointFieldType.multiChoice:
        return _choiceField(context, f, helper, error);
    }
  }

  Widget _whenField(
    BuildContext context,
    CheckpointFormField f,
    String? helper,
    String? error,
  ) {
    final value = _values[f.key];
    final shown = f.display(value);
    final withTime = f.type == CheckpointFieldType.datetime;

    Future<void> pick() async {
      final now = DateTime.now();
      // The answer already held may lie past the latest day allowed now (a
      // day of grace, or "may be in the future" since turned off); the
      // picker opens within its range.
      DateTime within(DateTime d, DateTime first, DateTime last) =>
          d.isBefore(first) ? first : (d.isAfter(last) ? last : d);
      DateTime? picked;
      if (withTime) {
        final current = value is String
            ? DateTime.tryParse(value)?.toLocal()
            : null;
        picked = await showBoardDateTimePicker(
          context: context,
          pickerType: DateTimePickerType.datetime,
          initialDate: f.allowFuture
              ? (current ?? now)
              : within(current ?? now, DateTime(1900), now),
          maximumDate: f.allowFuture ? null : now,
        );
      } else {
        final current = value is String
            ? CheckpointFormField.parseDate(value)
            : null;
        final first = DateTime(1900);
        final last = f.allowFuture ? DateTime(now.year + 20) : now;
        picked = await showDatePicker(
          context: context,
          initialDate: within(current ?? now, first, last),
          firstDate: first,
          lastDate: last,
        );
      }
      final when = picked;
      if (when == null || !mounted) return;
      setState(() {
        _values[f.key] = withTime
            ? CheckpointFormField.dateTimeToWire(when)
            : CheckpointFormField.dateToWire(when);
        _errors.remove(f.key);
      });
    }

    return InputDecorator(
      key: Key('checkpoint-fill-${f.key}'),
      decoration: InputDecoration(
        labelText: _label(f),
        enabled: !f.retired,
        errorText: error,
        errorMaxLines: 3,
        helperText: helper,
        helperMaxLines: 3,
      ),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            shown ?? 'Not set',
            style: shown == null
                ? context.text.body.copyWith(color: context.colors.textFaint)
                : context.text.clinicalValue,
          ),
          if (!f.retired) ...[
            TextButton.icon(
              key: Key('checkpoint-fill-pick-${f.key}'),
              style: AppButtonStyles.dense(),
              icon: Icon(
                withTime ? LucideIcons.clock : LucideIcons.calendar,
                size: AppDimensions.iconSm,
              ),
              label: Text(shown == null ? 'Set' : 'Change'),
              onPressed: _saving ? null : pick,
            ),
            if (shown != null)
              TextButton(
                key: Key('checkpoint-fill-clear-${f.key}'),
                style: AppButtonStyles.dense(),
                onPressed: _saving
                    ? null
                    : () => setState(() => _values.remove(f.key)),
                child: const Text('Clear'),
              ),
          ],
        ],
      ),
    );
  }

  Widget _choiceField(
    BuildContext context,
    CheckpointFormField f,
    String? helper,
    String? error,
  ) {
    final value = _values[f.key];
    final prior = _prior[f.key];
    final multi = f.type == CheckpointFieldType.multiChoice;
    final yesNo = f.type == CheckpointFieldType.yesNo;
    // Yes / No is a choice of two; a retired option shows only where this
    // response already holds it.
    final options = yesNo
        ? const [
            CheckpointFormOption(code: 'yes', label: 'Yes'),
            CheckpointFormOption(code: 'no', label: 'No'),
          ]
        : [
            for (final o in f.options)
              if (!o.retired ||
                  prior == o.code ||
                  (prior is List && prior.contains(o.code)))
                o,
          ];

    bool picked(CheckpointFormOption o) {
      if (yesNo) return value == (o.code == 'yes');
      return multi
          ? (value is List && value.contains(o.code))
          : value == o.code;
    }

    void toggle(CheckpointFormOption o, bool on) {
      setState(() {
        _errors.remove(f.key);
        if (yesNo) {
          on ? _values[f.key] = o.code == 'yes' : _values.remove(f.key);
        } else if (multi) {
          final list = [...(value is List ? value : const [])];
          on ? list.add(o.code) : list.remove(o.code);
          // Kept in the form's order, so the answer reads the same way.
          _values[f.key] = [
            for (final opt in f.options)
              if (list.contains(opt.code)) opt.code,
          ];
        } else {
          on ? _values[f.key] = o.code : _values.remove(f.key);
        }
      });
    }

    final enabled = !f.retired && !_saving;
    return Column(
      key: Key('checkpoint-fill-${f.key}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_label(f), style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final o in options)
              multi
                  ? FilterChip(
                      key: Key('checkpoint-fill-${f.key}-${o.code}'),
                      label: Text(o.retired ? '${o.label} (retired)' : o.label),
                      selected: picked(o),
                      onSelected: enabled ? (on) => toggle(o, on) : null,
                    )
                  : ChoiceChip(
                      key: Key('checkpoint-fill-${f.key}-${o.code}'),
                      label: Text(o.retired ? '${o.label} (retired)' : o.label),
                      selected: picked(o),
                      onSelected: enabled ? (on) => toggle(o, on) : null,
                    ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(error, style: context.text.error),
        ] else if (helper != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(helper, style: context.text.helper),
        ],
      ],
    );
  }
}
