import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/fluid_record.dart';

extension PrescribingModeIcon on PrescribingMode {
  IconData get icon {
    switch (this) {
      case PrescribingMode.medication:
        return LucideIcons.pill;
      case PrescribingMode.ivFluid:
        return LucideIcons.droplets;
      case PrescribingMode.bloodAndColloids:
        return LucideIcons.droplet;
    }
  }
}

/// The purpose-first fluid and blood prescription (docs/fluid-therapy-design.md
/// §4): purpose, fluid, the purpose's own fields and calculators, and the
/// safety checks. Every change reports the draft and its warnings through
/// [onChanged]; the prescribing form turns the draft into the order.
class FluidOrderPanel extends StatefulWidget {
  final PrescribingMode mode;
  final FluidOrderDraft? initial;
  final List<FluidProduct> products; // the formulary's active fluids
  final double? recordedWeightKg;
  final DateTime? weightRecordedAt;
  final bool? isPaediatric;

  /// %TBSA carried over from the detailed injury map, when a burn has been
  /// shaded there. Seeds the burn field; the prescriber can still override
  /// it, because the map only knows what somebody drew.
  final double? initialTbsaPercent;

  final List<FluidRecord> recentRecords;
  final List<MedicationOrder> activeOrders;
  final String? editingOrderId;
  final DateTime? now;
  // A new blood order may be a massive transfusion pack, which the form
  // releases as one order per component.
  final bool allowMassiveTransfusion;
  final void Function(FluidOrderDraft draft, List<FluidWarning> warnings) onChanged;

  const FluidOrderPanel({
    super.key,
    required this.mode,
    required this.onChanged,
    this.initial,
    this.products = FluidFormulary.builtIn,
    this.recordedWeightKg,
    this.weightRecordedAt,
    this.isPaediatric,
    this.initialTbsaPercent,
    this.recentRecords = const [],
    this.activeOrders = const [],
    this.editingOrderId,
    this.now,
    this.allowMassiveTransfusion = false,
  });

  @override
  State<FluidOrderPanel> createState() => _FluidOrderPanelState();
}

class _FluidOrderPanelState extends State<FluidOrderPanel> {
  late FluidPurpose _purpose;
  FluidProduct? _product;
  List<FluidWarning> _warnings = const [];

  final _volume = TextEditingController();
  final _rate = TextEditingController();
  final _duration = TextEditingController();
  final _mlPerKg = TextEditingController();
  final _weight = TextEditingController();
  final _potassium = TextEditingController();
  final _ratio = TextEditingController();
  final _window = TextEditingController();
  final _deficitPercent = TextEditingController();
  final _deficitHours = TextEditingController();
  final _repeats = TextEditingController();
  final _reassess = TextEditingController();
  final _justification = TextEditingController();
  final _units = TextEditingController();
  final _unitVolume = TextEditingController();
  final _crossmatchId = TextEditingController();
  final _aboRh = TextEditingController();
  final _indication = TextEditingController();
  final _emergencyReason = TextEditingController();
  final _litresDrained = TextEditingController();

  bool _byWeight = false;
  bool _weightEstimated = false;

  final _tbsa = TextEditingController();
  final _burnGiven = TextEditingController();

  /// When the burn happened. The first 8 hours of Parkland run from here,
  /// not from now, so this is the field that decides the rate.
  DateTime? _burnTime;
  bool _filter = true;
  bool _consent = false;
  FluidCategory _replaceOutput = FluidCategory.nasogastric;
  CrossmatchStatus _crossmatch = CrossmatchStatus.crossmatched;
  bool _mtp = false; // this order is a massive transfusion pack
  int? _mtpPack; // the pack an existing order belongs to

  List<TextEditingController> get _controllers => [
        _volume, _rate, _duration, _mlPerKg, _weight, _potassium, _ratio, _window,
        _tbsa, _burnGiven,
        _deficitPercent, _deficitHours, _repeats, _reassess, _justification, _units,
        _unitVolume, _crossmatchId, _aboRh, _indication, _emergencyReason, _litresDrained,
      ];

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null && widget.mode.purposes.contains(initial.purpose)) {
      _load(initial);
    } else {
      _selectPurpose(widget.mode.purposes.first, notify: false);
    }
    if (widget.recordedWeightKg != null && _weight.text.isEmpty) {
      _weight.text = _fmt(widget.recordedWeightKg!);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _emit();
    });
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  static String _text(double? v) => v == null ? '' : _fmt(v);

  double? _num(TextEditingController c) => double.tryParse(c.text.trim());
  int? _int(TextEditingController c) => int.tryParse(c.text.trim());
  String? _str(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  void _load(FluidOrderDraft d) {
    _purpose = d.purpose;
    _product = d.product;
    _volume.text = _text(d.volumeMl);
    _rate.text = _text(d.rateMlPerHr);
    _duration.text = d.durationMinutes?.toString() ?? '';
    _byWeight = d.doseMlPerKg != null;
    _mlPerKg.text = _text(d.doseMlPerKg);
    _weight.text = _text(d.weightKg);
    _weightEstimated = d.weightEstimated;
    _potassium.text = _text(d.potassiumMmolPerL);
    _replaceOutput = d.replaceOutput ?? FluidCategory.nasogastric;
    _ratio.text = _text(d.replacementRatio ?? 1);
    _window.text = (d.replacementWindowHours ?? 4).toString();
    _deficitPercent.text = _text(d.deficitPercent);
    _deficitHours.text = (d.deficitHours ?? 24).toString();
    _repeats.text = d.maxRepeats?.toString() ?? '';
    _reassess.text = d.reassessCriteria ?? '';
    _justification.text = d.justification ?? '';
    // A burn order's extent and time. Without them a reopened Parkland
    // order came back blank and refused to save until they were retyped.
    _tbsa.text = _text(d.tbsaPercent ?? widget.initialTbsaPercent);
    _burnTime = d.burnTime;
    _burnGiven.text = _text(d.burnFluidGivenMl);
    final b = d.blood;
    if (b != null) {
      _product = FluidFormulary.forComponent(b.component, widget.products);
      _units.text = b.units.toString();
      _unitVolume.text = _text(b.volumeMlPerUnit);
      _duration.text = b.maxDurationMinutes.toString();
      _crossmatch = b.crossmatchStatus;
      _crossmatchId.text = b.crossmatchId ?? '';
      _aboRh.text = b.aboRhRequirement ?? '';
      _filter = b.filterRequired;
      _indication.text = b.indication ?? '';
      _consent = b.consentRecorded;
      _emergencyReason.text = b.emergencyReason ?? '';
      // A new order drafted as a pack opens with the pack switched on; an
      // existing order just says which pack it belongs to.
      if (b.mtpPack != null && widget.allowMassiveTransfusion) {
        _mtp = true;
      } else {
        _mtpPack = b.mtpPack;
      }
    }
  }

  /// Switches purpose and fills in that purpose's usual starting values.
  void _selectPurpose(FluidPurpose purpose, {bool notify = true}) {
    final products = FluidFormulary.forPurpose(purpose, widget.products);
    _purpose = purpose;
    _product = products.isNotEmpty ? products.first : null;
    _byWeight = false;
    _mlPerKg.clear();
    _volume.clear();
    _rate.clear();
    _duration.clear();
    switch (purpose) {
      case FluidPurpose.maintenance:
        _volume.text = '1000';
      case FluidPurpose.bolus:
        _volume.text = '500';
        _duration.text = '30';
        _reassess.text = 'MAP, heart rate, capillary refill, lung crackles';
      case FluidPurpose.replacement:
        _ratio.text = '1';
        _window.text = '4';
      case FluidPurpose.deficit:
        _deficitPercent.text = '5';
        _deficitHours.text = '24';
      case FluidPurpose.linePatency:
        _volume.text = '500';
        _rate.text = '10';
      case FluidPurpose.volumeExpansion:
        _product = FluidFormulary.byName('Albumin 20%', widget.products) ?? _product;
        _volume.text = '100';
        _duration.text = '30';
      case FluidPurpose.transfusion:
        _product = FluidFormulary.forComponent(BloodComponent.prbc, widget.products);
        _units.text = '1';
        _unitVolume.text = _fmt(_product!.volumesMl.first);
        _duration.text = '120';
      case FluidPurpose.burnResuscitation:
        _product = FluidFormulary.byName("Ringer's Lactate", widget.products) ??
            FluidFormulary.forPurpose(
                    FluidPurpose.burnResuscitation, widget.products)
                .firstOrNull ??
            _product;
        // Seeded from the injury map when it knows, and from now otherwise —
        // a wrong burn time is worse than an obviously unset one, so it is
        // left for the prescriber to confirm.
        _tbsa.text = widget.initialTbsaPercent == null
            ? ''
            : _fmt(widget.initialTbsaPercent!);
        _burnTime = null;
        _reassess.text = 'Urine output, peripheral perfusion, lactate';
      case FluidPurpose.nutrition:
        break;
    }
    if (notify) _emit();
  }

  FluidOrderDraft _draft() {
    final typedWeight = _num(_weight);
    final recorded = widget.recordedWeightKg;
    // The field shows the recorded weight to one decimal, so compare the
    // text, not the number: 62.35 kg displayed as "62.4" is still the
    // measured weight, not an estimate that silences the reweigh warning.
    final isRecordedWeight = recorded != null &&
        (typedWeight == recorded || _weight.text.trim() == _fmt(recorded));
    final component = _product?.component;
    return FluidOrderDraft(
      purpose: _purpose,
      product: _product,
      volumeMl: _num(_volume),
      rateMlPerHr: _num(_rate),
      durationMinutes: _int(_duration),
      doseMlPerKg: _byWeight ? _num(_mlPerKg) : null,
      weightKg: isRecordedWeight ? recorded : typedWeight,
      weightRecordedAt: isRecordedWeight ? widget.weightRecordedAt : null,
      weightEstimated: _weightEstimated || (typedWeight != null && !isRecordedWeight),
      potassiumMmolPerL: _num(_potassium),
      replaceOutput: _purpose == FluidPurpose.replacement ? _replaceOutput : null,
      replacementRatio: _purpose == FluidPurpose.replacement ? _num(_ratio) : null,
      replacementWindowHours: _purpose == FluidPurpose.replacement ? _int(_window) : null,
      deficitPercent: _purpose == FluidPurpose.deficit ? _num(_deficitPercent) : null,
      deficitHours: _purpose == FluidPurpose.deficit ? _int(_deficitHours) : null,
      tbsaPercent:
          _purpose == FluidPurpose.burnResuscitation ? _num(_tbsa) : null,
      burnTime:
          _purpose == FluidPurpose.burnResuscitation ? _burnTime : null,
      burnFluidGivenMl:
          _purpose == FluidPurpose.burnResuscitation ? _num(_burnGiven) : null,
      burnPaediatric: _purpose == FluidPurpose.burnResuscitation &&
          (widget.isPaediatric ?? false),
      justification: _str(_justification),
      reassessCriteria: _purpose == FluidPurpose.bolus ? _str(_reassess) : null,
      maxRepeats: _purpose == FluidPurpose.bolus ? _int(_repeats) : null,
      blood: _purpose == FluidPurpose.transfusion && component != null
          ? BloodProductDetails(
              component: component,
              units: _int(_units) ?? 0,
              volumeMlPerUnit: _num(_unitVolume),
              crossmatchStatus: _crossmatch,
              crossmatchId: _str(_crossmatchId),
              aboRhRequirement: _str(_aboRh),
              filterRequired: _filter,
              maxDurationMinutes: _int(_duration) ?? 0,
              indication: _str(_indication),
              consentRecorded: _consent,
              emergencyReason: _str(_emergencyReason),
              mtpPack: _mtp ? 1 : _mtpPack, // the form numbers a new pack
            )
          : null,
    );
  }

  void _emit() {
    final draft = _draft();
    final warnings = FluidSafety.check(
      draft,
      now: _now,
      isPaediatric: widget.isPaediatric,
      recentRecords: widget.recentRecords,
      activeOrders: widget.activeOrders,
      editingOrderId: widget.editingOrderId,
    );
    setState(() => _warnings = warnings);
    widget.onChanged(draft, warnings);
  }

  void _set(TextEditingController c, double value) {
    c.text = _fmt(value);
    _emit();
  }

  // ---------------------------------------------------------------------------
  // Building blocks
  // ---------------------------------------------------------------------------

  Widget _numberField(
    TextEditingController c,
    String label, {
    String? suffix,
    String? helper,
    Key? key,
    bool decimal = true,
  }) {
    return TextField(
      key: key,
      controller: c,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(decimal ? r'[0-9.]' : r'[0-9]')),
      ],
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        helperText: helper,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (_) => _emit(),
    );
  }

  Widget _textField(TextEditingController c, String label, {Key? key, int maxLines = 1}) {
    return TextField(
      key: key,
      controller: c,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (_) => _emit(),
    );
  }

  Widget _row(List<Widget> children) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: children[i]),
        ],
      ],
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T? value,
    required List<T> items,
    required String Function(T) itemLabel,
    required ValueChanged<T> onChanged,
    Key? key,
  }) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: key,
          isExpanded: true,
          value: items.contains(value) ? value : null,
          items: [
            for (final item in items)
              DropdownMenuItem<T>(value: item, child: Text(itemLabel(item))),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }

  Widget _suggestion(String label, VoidCallback onTap) {
    return ActionChip(
      avatar: const Icon(LucideIcons.calculator, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      onPressed: onTap,
    );
  }

  Widget _computed(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0891B2).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Color(0xFF0E7490),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Sections
  // ---------------------------------------------------------------------------

  Widget _weightSection() {
    final recordedAt = widget.weightRecordedAt;
    final helper = widget.recordedWeightKg == null
        ? 'No weight recorded - enter an estimate'
        : recordedAt != null
            ? 'Recorded ${DateFormat('d MMM, HH:mm').format(recordedAt)}'
            : 'Recorded weight';
    return _row([
      _numberField(_weight, 'Weight', suffix: 'kg', helper: helper, key: const Key('fluid-weight')),
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Estimated weight', style: TextStyle(fontSize: 13)),
        value: _weightEstimated,
        onChanged: (v) {
          _weightEstimated = v ?? false;
          _emit();
        },
      ),
    ]);
  }

  List<Widget> _maintenanceFields(FluidOrderDraft d) {
    final kg = d.weightKg;
    return [
      _weightSection(),
      const SizedBox(height: 12),
      _row([
        _numberField(_rate, 'Rate', suffix: 'mL/hr', key: const Key('fluid-rate')),
        _numberField(_volume, 'Bag volume', suffix: 'mL', key: const Key('fluid-volume')),
      ]),
      if (kg != null) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            _suggestion(
              'Holliday–Segar: ${_fmt(FluidCalc.hollidaySegarMlPerHr(kg).roundToDouble())} mL/hr',
              () => _set(_rate, FluidCalc.hollidaySegarMlPerHr(kg).roundToDouble()),
            ),
            _suggestion(
              'Adult 25 mL/kg/day: ${_fmt(FluidCalc.adultMaintenanceMlPerHr(kg).roundToDouble())} mL/hr',
              () => _set(_rate, FluidCalc.adultMaintenanceMlPerHr(kg).roundToDouble()),
            ),
          ],
        ),
      ],
      if (d.rateMlPerHr != null) ...[
        const SizedBox(height: 8),
        _computed('${_fmt(d.rateMlPerHr! * 24)} mL over 24 h'),
      ],
      const SizedBox(height: 12),
      _numberField(_potassium, 'Potassium chloride added', suffix: 'mmol/L'),
    ];
  }

  List<Widget> _bolusFields(FluidOrderDraft d) {
    return [
      _weightSection(),
      const SizedBox(height: 8),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: const Text('Dose by weight (mL/kg)', style: TextStyle(fontSize: 13)),
        value: _byWeight,
        onChanged: (v) {
          _byWeight = v;
          if (v && _mlPerKg.text.isEmpty) _mlPerKg.text = '20';
          _emit();
        },
      ),
      _row([
        _byWeight
            ? _numberField(_mlPerKg, 'Dose', suffix: 'mL/kg', key: const Key('fluid-ml-per-kg'))
            : _numberField(_volume, 'Volume', suffix: 'mL', key: const Key('fluid-volume')),
        _numberField(_duration, 'Over', suffix: 'min', decimal: false, key: const Key('fluid-duration')),
      ]),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final m in const [15, 30, 60])
            ChoiceChip(
              label: Text('$m min'),
              selected: _duration.text == '$m',
              onSelected: (_) {
                _duration.text = '$m';
                _emit();
              },
            ),
        ],
      ),
      if (d.effectiveVolumeMl != null && d.effectiveRateMlPerHr != null) ...[
        const SizedBox(height: 8),
        _computed('${_fmt(d.effectiveVolumeMl!)} mL over ${d.durationMinutes} min = '
            'pump rate ${_fmt(d.effectiveRateMlPerHr!.roundToDouble())} mL/hr'),
      ],
      const SizedBox(height: 12),
      _row([
        _numberField(_repeats, 'May repeat', suffix: 'times', decimal: false),
        _textField(_reassess, 'Reassess'),
      ]),
    ];
  }

  List<Widget> _replacementFields(FluidOrderDraft d) {
    final window = d.replacementWindowHours;
    final preview = window != null && window > 0
        ? FluidCalc.replacementVolumeMl(
            widget.recentRecords,
            output: _replaceOutput,
            hours: window,
            until: _now,
            ratio: d.replacementRatio ?? 1,
          )
        : null;
    return [
      _row([
        _dropdown<FluidCategory>(
          label: 'Replace',
          value: _replaceOutput,
          items: FluidCategory.values.where((c) => c.isOutputCategory && c != FluidCategory.other).toList(),
          itemLabel: (c) => c.displayName,
          onChanged: (c) {
            _replaceOutput = c;
            _emit();
          },
        ),
        _numberField(_ratio, 'Ratio', suffix: ': 1'),
        _numberField(_window, 'Every', suffix: 'h', decimal: false),
      ]),
      if (preview != null) ...[
        const SizedBox(height: 8),
        _computed('Last $window h: ${_fmt(preview)} mL to replace'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _set(_volume, preview),
            child: const Text('Use as the first dose'),
          ),
        ),
      ],
      _numberField(_volume, 'First dose', suffix: 'mL', key: const Key('fluid-volume'),
          helper: 'Each later dose is the volume charted in the window before it'),
    ];
  }

  List<Widget> _deficitFields(FluidOrderDraft d) {
    return [
      _weightSection(),
      const SizedBox(height: 12),
      _row([
        _numberField(_deficitPercent, 'Dehydration', suffix: '%'),
        _numberField(_deficitHours, 'Correct over', suffix: 'h', decimal: false),
      ]),
      if (d.effectiveVolumeMl != null && d.effectiveRateMlPerHr != null) ...[
        const SizedBox(height: 8),
        _computed('Deficit ${_fmt(d.effectiveVolumeMl!.roundToDouble())} mL = '
            '${_fmt(d.effectiveRateMlPerHr!.roundToDouble())} mL/hr, on top of maintenance'),
      ],
    ];
  }

  List<Widget> _burnFields(FluidOrderDraft d) {
    final burn = d.burnResuscitationAt(_now);
    return [
      _weightSection(),
      const SizedBox(height: 12),
      _row([
        _numberField(_tbsa, 'Burn extent', suffix: '% TBSA',
            key: const Key('fluid-tbsa'),
            helper: widget.initialTbsaPercent == null
                ? 'Rule of Nines'
                : 'From the injury map'),
        _burnTimeField(),
      ]),
      const SizedBox(height: 12),
      _numberField(_burnGiven, 'Given since the burn', suffix: 'mL',
          key: const Key('fluid-burn-given'),
          helper: 'Pre-hospital and resus fluid, deducted from the first 8 h'),
      if (burn != null && burn.currentRateMlPerHr != null) ...[
        const SizedBox(height: 8),
        _computed(
          'Parkland ${_fmt(burn.totalFirst24hMl.roundToDouble())} mL over 24 h '
          'from the burn — ${_fmt(burn.firstHalfMl.roundToDouble())} mL in the '
          'first 8 h. ${burn.phase}: '
          '${_fmt(burn.currentRateMlPerHr!.roundToDouble())} mL/hr now.',
        ),
      ],
    ];
  }

  Widget _burnTimeField() {
    final value = _burnTime;
    return OutlinedButton.icon(
      key: const Key('fluid-burn-time'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 56),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      icon: const Icon(LucideIcons.clock, size: 16),
      label: Text(
        value == null
            ? 'Time of burn'
            : DateFormat('d MMM, HH:mm').format(value),
        overflow: TextOverflow.ellipsis,
      ),
      onPressed: () async {
        final now = _now;
        final date = await showDatePicker(
          context: context,
          initialDate: value ?? now,
          firstDate: now.subtract(const Duration(days: 3)),
          lastDate: now,
        );
        if (date == null || !mounted) return;
        final time = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(value ?? now),
        );
        if (time == null || !mounted) return;
        setState(() => _burnTime = DateTime(
            date.year, date.month, date.day, time.hour, time.minute));
        _emit();
      },
    );
  }

  List<Widget> _linePatencyFields() {
    return [
      _row([
        _numberField(_rate, 'Rate', suffix: 'mL/hr', key: const Key('fluid-rate')),
        _numberField(_volume, 'Bag volume', suffix: 'mL', key: const Key('fluid-volume')),
      ]),
    ];
  }

  List<Widget> _volumeExpansionFields(FluidOrderDraft d) {
    final product = _product;
    final concentration = product?.concentrationPercent;
    return [
      _row([
        _numberField(_volume, 'Volume', suffix: 'mL', key: const Key('fluid-volume')),
        _numberField(_duration, 'Over', suffix: 'min', decimal: false, key: const Key('fluid-duration')),
      ]),
      if (concentration != null) ...[
        const SizedBox(height: 12),
        _numberField(_litresDrained, 'After paracentesis: litres drained', suffix: 'L',
            helper: '8 g albumin per litre drained'),
        if (_num(_litresDrained) != null && _num(_litresDrained)! > 0) ...[
          const SizedBox(height: 8),
          Builder(builder: (context) {
            final grams = FluidCalc.albuminGramsForParacentesis(_num(_litresDrained)!);
            final volume = FluidCalc.albuminVolumeMl(grams, concentration);
            return Row(
              children: [
                Expanded(child: _computed('${_fmt(grams)} g = ${_fmt(volume)} mL of ${product!.name}')),
                TextButton(onPressed: () => _set(_volume, volume), child: const Text('Use')),
              ],
            );
          }),
        ],
      ],
      if (product != null && product.isHes) ...[
        const SizedBox(height: 12),
        _textField(_justification, 'Justification for HES *', maxLines: 2),
      ],
      if (d.effectiveRateMlPerHr != null) ...[
        const SizedBox(height: 8),
        _computed('Pump rate ${_fmt(d.effectiveRateMlPerHr!.roundToDouble())} mL/hr'),
      ],
    ];
  }

  List<Widget> _transfusionFields(FluidOrderDraft d) {
    final component = _product?.component ?? BloodComponent.prbc;
    return [
      if (widget.allowMassiveTransfusion)
        SwitchListTile(
          key: const Key('fluid-mtp'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Massive transfusion pack (1:1:1)', style: TextStyle(fontSize: 13)),
          subtitle: const Text('Releases packed red cells, FFP and platelets together',
              style: TextStyle(fontSize: 12)),
          value: _mtp,
          onChanged: (v) {
            _mtp = v;
            if (v) {
              _product = FluidFormulary.forComponent(BloodComponent.prbc, widget.products);
              _unitVolume.text = _fmt(_product!.volumesMl.first);
              if ((_int(_units) ?? 0) < 2) _units.text = '4';
            }
            _emit();
          },
        ),
      if (_mtp)
        _computed('Pack of ${_int(_units) ?? 0} units each of packed red cells, FFP and platelets')
      else ...[
        if (_mtpPack != null) _computed('Massive transfusion pack $_mtpPack'),
        _dropdown<BloodComponent>(
          label: 'Component',
          value: component,
          items: BloodComponent.values,
          itemLabel: (c) => c.displayName,
          onChanged: (c) {
            _product = FluidFormulary.forComponent(c, widget.products);
            _unitVolume.text = _fmt(_product!.volumesMl.first);
            _emit();
          },
        ),
      ],
      const SizedBox(height: 12),
      _row([
        _numberField(_units, _mtp ? 'Units of each' : 'Units', decimal: false, key: const Key('fluid-units')),
        if (!_mtp) _numberField(_unitVolume, 'Volume per unit', suffix: 'mL'),
        _numberField(_duration, 'Each unit over', suffix: 'min', decimal: false,
            helper: 'No more than 240 min', key: const Key('fluid-duration')),
      ]),
      if (!_mtp && d.effectiveVolumeMl != null && d.effectiveRateMlPerHr != null) ...[
        const SizedBox(height: 8),
        _computed('${_fmt(d.effectiveVolumeMl!)} mL in all; each unit at '
            '${_fmt(d.effectiveRateMlPerHr!.roundToDouble())} mL/hr'),
      ],
      const SizedBox(height: 12),
      _row([
        _dropdown<CrossmatchStatus>(
          label: 'Crossmatch',
          value: _crossmatch,
          items: CrossmatchStatus.values,
          itemLabel: (c) => c.displayName,
          onChanged: (c) {
            _crossmatch = c;
            _emit();
          },
        ),
        _textField(_crossmatchId, 'Crossmatch / sample ID'),
        _textField(_aboRh, 'ABO / Rh requirement'),
      ]),
      if (_crossmatch == CrossmatchStatus.emergencyUncrossmatchedONeg) ...[
        const SizedBox(height: 12),
        _textField(_emergencyReason, 'Reason for emergency release *'),
      ],
      const SizedBox(height: 12),
      _textField(_indication, 'Indication * (e.g. Hb 6.2 g/dL, active bleeding)',
          key: const Key('fluid-indication')),
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Blood-giving set with filter', style: TextStyle(fontSize: 13)),
        value: _filter,
        onChanged: (v) {
          _filter = v ?? true;
          _emit();
        },
      ),
      CheckboxListTile(
        key: const Key('fluid-consent'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Consent for transfusion obtained *', style: TextStyle(fontSize: 13)),
        value: _consent,
        onChanged: (v) {
          _consent = v ?? false;
          _emit();
        },
      ),
    ];
  }

  Widget _warningList() {
    if (_warnings.isEmpty) return const SizedBox.shrink();
    Color colour(FluidWarningLevel l) => switch (l) {
          FluidWarningLevel.block => const Color(0xFFDC2626),
          FluidWarningLevel.warn => const Color(0xFFD97706),
          FluidWarningLevel.info => const Color(0xFF2563EB),
        };
    IconData icon(FluidWarningLevel l) => switch (l) {
          FluidWarningLevel.block => Icons.block,
          FluidWarningLevel.warn => Icons.warning_amber_rounded,
          FluidWarningLevel.info => Icons.info_outline,
        };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final w in _warnings)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon(w.level), size: 16, color: colour(w.level)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(w.message, style: TextStyle(fontSize: 12, color: colour(w.level))),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _draft();
    final products = FluidFormulary.forPurpose(_purpose, widget.products);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Purpose', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final p in widget.mode.purposes)
              ChoiceChip(
                label: Text(p.displayName),
                selected: _purpose == p,
                onSelected: (_) => _selectPurpose(p),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (_purpose != FluidPurpose.transfusion) ...[
          _dropdown<FluidProduct>(
            key: const Key('fluid-product'),
            label: 'Fluid',
            value: _product,
            items: products,
            itemLabel: (p) => p.name,
            onChanged: (p) {
              _product = p;
              if (_purpose == FluidPurpose.maintenance && p.volumesMl.isNotEmpty) {
                _volume.text = _fmt(p.volumesMl.last);
              }
              _emit();
            },
          ),
          const SizedBox(height: 12),
        ],
        ...switch (_purpose) {
          FluidPurpose.maintenance => _maintenanceFields(d),
          FluidPurpose.bolus => _bolusFields(d),
          FluidPurpose.replacement => _replacementFields(d),
          FluidPurpose.deficit => _deficitFields(d),
          FluidPurpose.linePatency => _linePatencyFields(),
          FluidPurpose.volumeExpansion => _volumeExpansionFields(d),
          FluidPurpose.transfusion => _transfusionFields(d),
          FluidPurpose.nutrition => const <Widget>[],
          FluidPurpose.burnResuscitation => _burnFields(d),
        },
        const SizedBox(height: 16),
        _warningList(),
      ],
    );
  }
}
