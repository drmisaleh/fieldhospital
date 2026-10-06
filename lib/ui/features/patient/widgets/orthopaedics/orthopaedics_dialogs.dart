import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/fracture.dart';
import '../../../../design_system/design_system.dart';

/// One pick from a few options, as wrapping chips: every option visible at
/// once, which a dropdown is not, and nothing to scroll at large text.
class OrthoChoiceGroup<T> extends StatelessWidget {
  final String label;
  final List<T> options;
  final T? value;
  final String Function(T) labelOf;
  final ValueChanged<T?> onChanged;

  /// Whether tapping the picked option clears it.
  final bool clearable;
  final String? keyPrefix;

  const OrthoChoiceGroup({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.labelOf,
    required this.onChanged,
    this.clearable = false,
    this.keyPrefix,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final o in options)
              ChoiceChip(
                key: keyPrefix == null
                    ? null
                    : ValueKey('$keyPrefix-${o is Enum ? o.name : o}'),
                label: Text(labelOf(o)),
                selected: o == value,
                onSelected: (on) =>
                    onChanged(on ? o : (clearable ? null : value)),
              ),
          ],
        ),
      ],
    );
  }
}

const _everyHours = <int>[1, 2, 4, 6, 12, 24, 48];

String _hours(int h) => h == 1 ? 'Hourly' : 'Every $h h';

/// Records a fracture, or edits one.
class FractureDialog extends StatefulWidget {
  final Fracture? existing;
  final String patientId;
  final String encounterId;

  const FractureDialog({
    super.key,
    this.existing,
    required this.patientId,
    required this.encounterId,
  });

  static Future<Fracture?> show(
    BuildContext context, {
    Fracture? existing,
    required String patientId,
    required String encounterId,
  }) =>
      showAppDialog<Fracture>(
        context: context,
        barrierDismissible: false,
        builder: (_) => FractureDialog(
          existing: existing,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );

  @override
  State<FractureDialog> createState() => _FractureDialogState();
}

class _FractureDialogState extends State<FractureDialog> {
  late FractureBone? _bone = widget.existing?.bone;
  late FractureSegment? _segment = widget.existing?.segment;
  late FractureSide _side = widget.existing?.side ?? FractureSide.na;
  late bool _isOpen = widget.existing?.isOpen ?? false;
  late GustiloGrade? _gustilo = widget.existing?.gustiloGrade;
  late FractureMechanism? _mechanism = widget.existing?.mechanism;
  late DateTime? _injuredOn = widget.existing?.injuredOn;
  late FractureStatus _status = widget.existing?.status ?? FractureStatus.acute;
  late WeightBearing _weightBearing =
      widget.existing?.weightBearing ?? WeightBearing.nonWeightBearing;
  late int? _nvEvery = widget.existing?.neurovascularEveryHours;
  late final _notes = TextEditingController(text: widget.existing?.notes);

  bool get _editing => widget.existing != null;

  /// A paired bone needs its side; the rest have none.
  bool get _sideMissing =>
      _bone != null && _bone!.isPaired && _side == FractureSide.na;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickInjuredOn() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _injuredOn ?? now,
      firstDate: DateTime(now.year - 30),
      lastDate: now,
    );
    if (picked != null) setState(() => _injuredOn = picked);
  }

  void _save() {
    final bone = _bone;
    if (bone == null || _sideMissing) return;
    final notes = _notes.text.trim();
    final base = widget.existing ??
        Fracture(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          bone: bone,
          createdAt: DateTime.now(),
        );
    Navigator.of(context).pop(base.copyWith(
      bone: bone,
      segment: _segment,
      clearSegment: _segment == null,
      side: bone.isPaired ? _side : FractureSide.na,
      isOpen: _isOpen,
      gustiloGrade: _gustilo,
      clearGustiloGrade: !_isOpen || _gustilo == null,
      mechanism: _mechanism,
      clearMechanism: _mechanism == null,
      injuredOn: _injuredOn,
      status: _status,
      weightBearing: _weightBearing,
      neurovascularEveryHours: _nvEvery,
      clearNeurovascularEveryHours: _nvEvery == null,
      notes: notes.isEmpty ? null : notes,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppDialog(
      title: _editing ? 'Edit ${widget.existing!.label}' : 'Record a fracture',
      icon: LucideIcons.bone,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('fracture-save'),
          onPressed: _bone == null || _sideMissing ? null : _save,
          child: const Text('Save'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OrthoChoiceGroup<FractureBone>(
            label: 'Bone',
            keyPrefix: 'fracture-bone',
            options: FractureBone.values,
            value: _bone,
            labelOf: (b) => b.label,
            onChanged: (b) => setState(() => _bone = b),
          ),
          if (_bone?.isPaired ?? false) ...[
            const SizedBox(height: AppSpacing.md),
            OrthoChoiceGroup<FractureSide>(
              label: 'Side',
              keyPrefix: 'fracture-side',
              options: const [FractureSide.left, FractureSide.right],
              value: _side == FractureSide.na ? null : _side,
              labelOf: (s) => s.label,
              onChanged: (s) => setState(() => _side = s ?? FractureSide.na),
            ),
            if (_sideMissing)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Text('Which side?', style: context.text.helper),
              ),
          ],
          const SizedBox(height: AppSpacing.md),
          OrthoChoiceGroup<FractureSegment>(
            label: 'Segment',
            options: FractureSegment.values,
            value: _segment,
            clearable: true,
            labelOf: (s) => s.label,
            onChanged: (s) => setState(() => _segment = s),
          ),
          const SizedBox(height: AppSpacing.md),
          SwitchListTile(
            key: const Key('fracture-open'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Open fracture'),
            subtitle: const Text('The skin over it is broken'),
            value: _isOpen,
            onChanged: (v) => setState(() => _isOpen = v),
          ),
          if (_isOpen) ...[
            OrthoChoiceGroup<GustiloGrade>(
              label: 'Gustilo grade',
              keyPrefix: 'fracture-gustilo',
              options: GustiloGrade.values,
              value: _gustilo,
              clearable: true,
              labelOf: (g) => g.wire,
              onChanged: (g) => setState(() => _gustilo = g),
            ),
            if (_gustilo != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Text(_gustilo!.description, style: context.text.helper),
              ),
          ],
          const SizedBox(height: AppSpacing.md),
          OrthoChoiceGroup<FractureMechanism>(
            label: 'Mechanism',
            options: FractureMechanism.values,
            value: _mechanism,
            clearable: true,
            labelOf: (m) => m.label,
            onChanged: (m) => setState(() => _mechanism = m),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Injured on', style: context.text.label),
              OutlinedButton.icon(
                icon:
                    const Icon(LucideIcons.calendar, size: AppDimensions.iconSm),
                label: Text(_injuredOn == null
                    ? 'Not known'
                    : DateFormat('d MMM yyyy').format(_injuredOn!)),
                onPressed: _pickInjuredOn,
              ),
            ],
          ),
          if (_editing) ...[
            const SizedBox(height: AppSpacing.md),
            OrthoChoiceGroup<FractureStatus>(
              label: 'Status',
              keyPrefix: 'fracture-status',
              options: FractureStatus.values,
              value: _status,
              labelOf: (s) => s.label,
              onChanged: (s) => setState(() => _status = s ?? _status),
            ),
            if (_status.isEnd)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Text(
                  'This closes the fracture: its checks stop falling due.',
                  style:
                      context.text.helper.copyWith(color: colors.warningStrong),
                ),
              ),
          ],
          const SizedBox(height: AppSpacing.md),
          OrthoChoiceGroup<WeightBearing>(
            label: 'Weight bearing',
            keyPrefix: 'fracture-wb',
            options: WeightBearing.values,
            value: _weightBearing,
            labelOf: (w) => w.label,
            onChanged: (w) =>
                setState(() => _weightBearing = w ?? _weightBearing),
          ),
          const SizedBox(height: AppSpacing.md),
          OrthoChoiceGroup<int>(
            label: 'Neurovascular checks',
            keyPrefix: 'fracture-nv',
            options: _everyHours,
            value: _nvEvery,
            clearable: true,
            labelOf: _hours,
            onChanged: (h) => setState(() => _nvEvery = h),
          ),
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              _nvEvery == null
                  ? 'None asked for. Pick a frequency to have them fall due.'
                  : 'Due ${_hours(_nvEvery!).toLowerCase()} from the last check.',
              style: context.text.helper,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _notes,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Notes'),
          ),
        ],
      ),
    );
  }
}

/// Puts a fixation on [fracture].
class FixationDialog extends StatefulWidget {
  final Fracture fracture;
  final String encounterId;
  final String? appliedByName;

  const FixationDialog({
    super.key,
    required this.fracture,
    required this.encounterId,
    this.appliedByName,
  });

  static Future<FractureFixation?> show(
    BuildContext context, {
    required Fracture fracture,
    required String encounterId,
    String? appliedByName,
  }) =>
      showAppDialog<FractureFixation>(
        context: context,
        barrierDismissible: false,
        builder: (_) => FixationDialog(
          fracture: fracture,
          encounterId: encounterId,
          appliedByName: appliedByName,
        ),
      );

  @override
  State<FixationDialog> createState() => _FixationDialogState();
}

class _FixationDialogState extends State<FixationDialog> {
  FixationMethod? _method;
  final _traction = TextEditingController();
  final _pins = TextEditingController();
  int? _pinEvery = 24;
  final _notes = TextEditingController();

  @override
  void dispose() {
    _traction.dispose();
    _pins.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    final method = _method;
    if (method == null) return;
    final notes = _notes.text.trim();
    Navigator.of(context).pop(FractureFixation(
      id: '',
      fractureId: widget.fracture.id,
      patientId: widget.fracture.patientId,
      encounterId: widget.encounterId,
      method: method,
      appliedAt: DateTime.now(),
      tractionKg: method.isTraction
          ? double.tryParse(_traction.text.trim().replaceAll(',', '.'))
          : null,
      pinCount: method.hasPins ? int.tryParse(_pins.text.trim()) : null,
      pinCareEveryHours: method.hasPins ? _pinEvery : null,
      notes: notes.isEmpty ? null : notes,
      appliedByName: widget.appliedByName,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final method = _method;
    return AppDialog(
      title: 'Fixation',
      subtitle: widget.fracture.label,
      icon: LucideIcons.wrench,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('fixation-save'),
          onPressed: method == null ? null : _save,
          child: const Text('Save'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OrthoChoiceGroup<FixationMethod>(
            label: 'What holds it',
            keyPrefix: 'fixation-method',
            options: FixationMethod.values,
            value: method,
            labelOf: (m) => m.label,
            onChanged: (m) => setState(() => _method = m),
          ),
          if (method != null && method.isTraction) ...[
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('fixation-traction'),
              controller: _traction,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Traction weight',
                suffixText: 'kg',
              ),
            ),
          ],
          if (method != null && method.hasPins) ...[
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('fixation-pins'),
              controller: _pins,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Number of pins'),
            ),
            const SizedBox(height: AppSpacing.md),
            OrthoChoiceGroup<int>(
              label: 'Pin-site care',
              keyPrefix: 'fixation-pin-every',
              options: _everyHours.where((h) => h >= 12).toList(),
              value: _pinEvery,
              clearable: true,
              labelOf: _hours,
              onChanged: (h) => setState(() => _pinEvery = h),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _notes,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes'),
          ),
        ],
      ),
    );
  }
}

/// Records a neurovascular check, pin-site care or a cast check.
class FractureObservationDialog extends StatefulWidget {
  final FractureObservationKind kind;
  final Fracture fracture;

  /// The devices the check may be for: pinned ones for pin-site care,
  /// casts for a cast check.
  final List<FractureFixation> devices;
  final FractureFixation? device;
  final String encounterId;
  final String? recordedByName;

  const FractureObservationDialog({
    super.key,
    required this.kind,
    required this.fracture,
    this.devices = const [],
    this.device,
    required this.encounterId,
    this.recordedByName,
  });

  static Future<FractureObservation?> show(
    BuildContext context, {
    required FractureObservationKind kind,
    required Fracture fracture,
    List<FractureFixation> devices = const [],
    FractureFixation? device,
    required String encounterId,
    String? recordedByName,
  }) =>
      showAppDialog<FractureObservation>(
        context: context,
        barrierDismissible: false,
        builder: (_) => FractureObservationDialog(
          kind: kind,
          fracture: fracture,
          devices: devices,
          device: device,
          encounterId: encounterId,
          recordedByName: recordedByName,
        ),
      );

  @override
  State<FractureObservationDialog> createState() =>
      _FractureObservationDialogState();
}

class _FractureObservationDialogState
    extends State<FractureObservationDialog> {
  late FractureFixation? _device = widget.device ??
      (widget.devices.length == 1 ? widget.devices.single : null);

  LimbColour? _colour;
  LimbWarmth? _warmth;
  final _refill = TextEditingController();
  DistalPulse? _pulse;
  NerveFunction? _sensation;
  NerveFunction? _movement;
  int? _pain;
  LimbSwelling? _swelling;
  bool? _passiveStretch;

  int? _grade;
  PinDischarge? _discharge;

  CastCondition? _cast;
  final _notes = TextEditingController();

  @override
  void dispose() {
    _refill.dispose();
    _notes.dispose();
    super.dispose();
  }

  FractureObservation _build() {
    final notes = _notes.text.trim();
    return FractureObservation(
      id: '',
      fractureId: widget.fracture.id,
      fixationId: _device?.id,
      patientId: widget.fracture.patientId,
      encounterId: widget.encounterId,
      kind: widget.kind,
      observedAt: DateTime.now(),
      colour: _colour,
      warmth: _warmth,
      capillaryRefillSeconds:
          double.tryParse(_refill.text.trim().replaceAll(',', '.')),
      pulse: _pulse,
      sensation: _sensation,
      movement: _movement,
      painScore: _pain,
      swelling: _swelling,
      painOnPassiveStretch: _passiveStretch,
      pinSiteGrade: _grade,
      discharge: _discharge,
      castCondition: _cast,
      notes: notes.isEmpty ? null : notes,
      recordedByName: widget.recordedByName,
    );
  }

  bool get _complete => switch (widget.kind) {
        FractureObservationKind.neurovascular => _colour != null &&
            _pulse != null &&
            _sensation != null &&
            _movement != null,
        FractureObservationKind.pinSite => _device != null && _grade != null,
        FractureObservationKind.castCheck => _cast != null,
      };

  @override
  Widget build(BuildContext context) {
    final finding = _build().finding;
    final colors = context.colors;
    return AppDialog(
      title: widget.kind.label,
      subtitle: widget.fracture.label,
      icon: switch (widget.kind) {
        FractureObservationKind.neurovascular => LucideIcons.activity,
        FractureObservationKind.pinSite => LucideIcons.syringe,
        FractureObservationKind.castCheck => LucideIcons.shield,
      },
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('fracture-observation-save'),
          onPressed:
              _complete ? () => Navigator.of(context).pop(_build()) : null,
          child: const Text('Save'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.kind != FractureObservationKind.neurovascular &&
              widget.devices.length > 1) ...[
            OrthoChoiceGroup<FractureFixation>(
              label: 'Device',
              options: widget.devices,
              value: _device,
              labelOf: (x) => x.summary,
              onChanged: (x) => setState(() => _device = x),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          ...switch (widget.kind) {
            FractureObservationKind.neurovascular => _neurovascular(),
            FractureObservationKind.pinSite => _pinSite(),
            FractureObservationKind.castCheck => _castCheck(),
          },
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _notes,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes'),
          ),
          if (finding.level != FindingLevel.normal) ...[
            const SizedBox(height: AppSpacing.md),
            FindingBanner(finding: finding),
          ] else if (_complete) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Nothing of concern recorded.',
              style: context.text.caption.copyWith(color: colors.successStrong),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _neurovascular() => [
        OrthoChoiceGroup<LimbColour>(
          label: 'Colour',
          keyPrefix: 'nv-colour',
          options: LimbColour.values,
          value: _colour,
          labelOf: (v) => v.label,
          onChanged: (v) => setState(() => _colour = v),
        ),
        const SizedBox(height: AppSpacing.md),
        OrthoChoiceGroup<LimbWarmth>(
          label: 'Warmth',
          keyPrefix: 'nv-warmth',
          options: LimbWarmth.values,
          value: _warmth,
          clearable: true,
          labelOf: (v) => v.label,
          onChanged: (v) => setState(() => _warmth = v),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('nv-refill'),
          controller: _refill,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Capillary refill',
            suffixText: 's',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.md),
        OrthoChoiceGroup<DistalPulse>(
          label: 'Distal pulse',
          keyPrefix: 'nv-pulse',
          options: DistalPulse.values,
          value: _pulse,
          labelOf: (v) => v.label,
          onChanged: (v) => setState(() => _pulse = v),
        ),
        const SizedBox(height: AppSpacing.md),
        OrthoChoiceGroup<NerveFunction>(
          label: 'Sensation',
          keyPrefix: 'nv-sensation',
          options: NerveFunction.values,
          value: _sensation,
          labelOf: (v) => v.label,
          onChanged: (v) => setState(() => _sensation = v),
        ),
        const SizedBox(height: AppSpacing.md),
        OrthoChoiceGroup<NerveFunction>(
          label: 'Movement',
          keyPrefix: 'nv-movement',
          options: NerveFunction.values,
          value: _movement,
          labelOf: (v) => v.label,
          onChanged: (v) => setState(() => _movement = v),
        ),
        const SizedBox(height: AppSpacing.md),
        OrthoChoiceGroup<LimbSwelling>(
          label: 'Swelling',
          options: LimbSwelling.values,
          value: _swelling,
          clearable: true,
          labelOf: (v) => v.label,
          onChanged: (v) => setState(() => _swelling = v),
        ),
        const SizedBox(height: AppSpacing.md),
        OrthoChoiceGroup<int>(
          label: 'Pain (0-10)',
          options: List.generate(11, (i) => i),
          value: _pain,
          clearable: true,
          labelOf: (v) => '$v',
          onChanged: (v) => setState(() => _pain = v),
        ),
        const SizedBox(height: AppSpacing.md),
        OrthoChoiceGroup<bool>(
          label: 'Pain on passive stretch',
          keyPrefix: 'nv-stretch',
          options: const [false, true],
          value: _passiveStretch,
          clearable: true,
          labelOf: (v) => v ? 'Yes' : 'No',
          onChanged: (v) => setState(() => _passiveStretch = v),
        ),
      ];

  List<Widget> _pinSite() => [
        OrthoChoiceGroup<int>(
          label: 'Grade (Checketts-Otterburn)',
          keyPrefix: 'pin-grade',
          options: List.generate(7, (i) => i),
          value: _grade,
          labelOf: (v) => '$v',
          onChanged: (v) => setState(() => _grade = v),
        ),
        if (_grade != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child:
                Text(pinSiteGradeLabels[_grade]!, style: context.text.helper),
          ),
        const SizedBox(height: AppSpacing.md),
        OrthoChoiceGroup<PinDischarge>(
          label: 'Discharge',
          options: PinDischarge.values,
          value: _discharge,
          clearable: true,
          labelOf: (v) => v.label,
          onChanged: (v) => setState(() => _discharge = v),
        ),
      ];

  List<Widget> _castCheck() => [
        OrthoChoiceGroup<CastCondition>(
          label: 'Cast',
          keyPrefix: 'cast',
          options: CastCondition.values,
          value: _cast,
          labelOf: (v) => v.label,
          onChanged: (v) => setState(() => _cast = v),
        ),
      ];
}

/// What a check found that needs somebody to look again, with why. Urgent
/// is in the danger colour; a concern in the warning colour.
class FindingBanner extends StatelessWidget {
  final FractureFinding finding;
  final String? title;

  const FindingBanner({super.key, required this.finding, this.title});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final urgent = finding.level == FindingLevel.urgent;
    final hue = urgent ? colors.dangerStrong : colors.warningStrong;
    return Container(
      key: ValueKey('finding-${finding.level.name}'),
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: AppColors.tint(hue),
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: AppColors.tintBorder(hue)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(urgent ? LucideIcons.siren : LucideIcons.triangleAlert,
              size: AppDimensions.iconMd, color: hue),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title ?? (urgent ? 'Review now' : 'Look again'),
                  style: context.text.cardTitle.copyWith(color: hue),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(finding.reasons.join(' · '), style: context.text.body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
