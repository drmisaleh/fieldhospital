import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/fluid_mar.dart';
import '../../../../data/models/fluid_record.dart';
import '../../../../data/models/medication_models.dart';

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// A fluid order's purpose, as a pill on the MAR.
class FluidPurposeBadge extends StatelessWidget {
  final MedicationOrder order;

  const FluidPurposeBadge({super.key, required this.order});

  static (String, IconData, Color)? describe(MedicationOrder order) {
    final profile = order.fluidProfile;
    if (order.therapyCategory == TherapyCategory.medication || profile == null) return null;
    if (order.therapyCategory == TherapyCategory.bloodProduct) {
      return ('Transfusion', LucideIcons.droplet, const Color(0xFFDC2626));
    }
    if (profile.fluidClass == FluidClass.albumin) {
      return ('Albumin', LucideIcons.flaskConical, const Color(0xFFD97706));
    }
    return switch (profile.purpose) {
      FluidPurpose.bolus => ('Fluid Bolus', LucideIcons.zap, const Color(0xFFEA580C)),
      FluidPurpose.replacement => ('Replacement', LucideIcons.repeat, const Color(0xFF7C3AED)),
      FluidPurpose.deficit => ('Deficit Correction', LucideIcons.droplets, const Color(0xFF0891B2)),
      FluidPurpose.linePatency => ('Line Patency', LucideIcons.droplets, const Color(0xFF64748B)),
      FluidPurpose.volumeExpansion => ('Colloid', LucideIcons.flaskConical, const Color(0xFFD97706)),
      FluidPurpose.nutrition => ('Parenteral Nutrition', LucideIcons.droplets, const Color(0xFF16A34A)),
      FluidPurpose.transfusion => ('Transfusion', LucideIcons.droplet, const Color(0xFFDC2626)),
      FluidPurpose.maintenance => ('Maintenance Fluid', LucideIcons.droplets, const Color(0xFF0891B2)),
    };
  }

  @override
  Widget build(BuildContext context) {
    final d = describe(order);
    if (d == null) return const SizedBox.shrink();
    final (label, icon, colour) = d;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colour.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: colour),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colour)),
        ],
      ),
    );
  }
}

/// The MAR's fluids at a glance (docs/fluid-therapy-design.md §6.1): each
/// running or paused fluid's bag - how much has run in, when it will run out,
/// a prompt before it does, and a pump reading to check it against - each
/// bolus to start, running or to complete, and each replacement dose with
/// the losses it replaces. Drug infusions and a fluid's own
/// start/titrate/pause/stop controls stay in the Continuous Infusions
/// section.
class FluidMarSection extends StatelessWidget {
  final List<MedicationOrder> orders;
  final List<MedicationAdministrationRecord> administrations;
  final List<DoseOccurrence> occurrences;
  final List<FluidRecord> fluidRecords;
  final DateTime? now;
  final void Function(MedicationOrder order) onChangeBag;
  final void Function(MedicationOrder order) onStartBolus;
  final void Function(MedicationOrder order) onCompleteBolus;
  final void Function(MedicationOrder order)? onPumpReading;
  final void Function(MedicationOrder order, ReplacementDose dose)? onGiveReplacement;

  const FluidMarSection({
    super.key,
    required this.orders,
    required this.administrations,
    required this.onChangeBag,
    required this.onStartBolus,
    required this.onCompleteBolus,
    this.occurrences = const [],
    this.fluidRecords = const [],
    this.onPumpReading,
    this.onGiveReplacement,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final at = now ?? DateTime.now();
    final bags = <(MedicationOrder, BagProgress)>[
      for (final o in orders)
        if (o.therapyCategory != TherapyCategory.medication && o.status != MedicationOrderStatus.completed)
          if (BagProgress.of(o, at) case final bag?) (o, bag),
    ];
    final boluses = <(MedicationOrder, BolusProgress)>[
      for (final o in orders)
        if (o.status == MedicationOrderStatus.active && BolusProgress.isBolusOrder(o))
          (o, BolusProgress.of(o, administrations)),
    ].where((b) => !b.$2.isFinished).toList();
    final replacements = <(MedicationOrder, ReplacementDose)>[
      for (final o in orders)
        if (o.status == MedicationOrderStatus.active && ReplacementDose.isReplacementOrder(o))
          if (ReplacementDose.next(o, occurrences, fluidRecords) case final dose?) (o, dose),
    ];
    if (bags.isEmpty && boluses.isEmpty && replacements.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFBAE6FD)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Icon(LucideIcons.droplets, size: 18, color: Color(0xFF0891B2)),
                SizedBox(width: 8),
                Text('Fluids', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final (order, bag) in bags) _bagRow(order, bag, at),
          for (final (order, bolus) in boluses) _bolusRow(order, bolus, at),
          for (final (order, dose) in replacements) _replacementRow(order, dose, at),
        ],
      ),
    );
  }

  Widget _title(MedicationOrder order, String detail) {
    return Row(
      children: [
        Flexible(
          child: Text(order.medicationName,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        ),
        const SizedBox(width: 8),
        FluidPurposeBadge(order: order),
        const SizedBox(width: 8),
        Flexible(
          child: Text(detail, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        ),
      ],
    );
  }

  Widget _bagRow(MedicationOrder order, BagProgress bag, DateTime at) {
    final running = order.infusionState?.status == 'running';
    final dueSoon = running && bag.isDueSoon(at);
    final colour = bag.isEmpty
        ? const Color(0xFFDC2626)
        : dueSoon
            ? const Color(0xFFD97706)
            : const Color(0xFF0891B2);
    final status = !running
        ? 'Paused'
        : bag.isEmpty
            ? 'Bag should be empty - change or stop it'
            : bag.emptyAt != null
                ? '${dueSoon ? 'Bag due' : 'Empty'} about ${DateFormat('HH:mm').format(bag.emptyAt!)}'
                : 'Running';
    return Padding(
      key: ValueKey('fluid-bag-${order.id}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(order, bag.rateMlPerHr != null ? '${_fmt(bag.rateMlPerHr!)} mL/hr' : ''),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: bag.fraction,
              minHeight: 8,
              color: colour,
              backgroundColor: colour.withValues(alpha: 0.12),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_fmt(bag.infusedMl.clamp(0, bag.bagVolumeMl).roundToDouble())} of '
                  '${_fmt(bag.bagVolumeMl)} mL · $status',
                  style: TextStyle(fontSize: 12, color: colour, fontWeight: FontWeight.w600),
                ),
              ),
              if (onPumpReading != null)
                TextButton.icon(
                  icon: const Icon(LucideIcons.gauge, size: 14),
                  label: const Text('Pump reading'),
                  onPressed: () => onPumpReading!(order),
                ),
              if (running && (dueSoon || bag.isEmpty))
                TextButton.icon(
                  icon: const Icon(LucideIcons.refreshCw, size: 14),
                  label: const Text('Change bag'),
                  onPressed: () => onChangeBag(order),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bolusRow(MedicationOrder order, BolusProgress bolus, DateTime at) {
    final minutes = order.fluidProfile?.bolusDurationMinutes;
    final planned = '${order.dose} ${order.unit}${minutes != null ? ' over $minutes min' : ''}';
    final start = bolus.runningStart?.administeredTime;
    final String status;
    if (start != null) {
      final elapsed = at.difference(start).inMinutes;
      final due = minutes != null ? start.add(Duration(minutes: minutes)) : null;
      status = 'Running ${elapsed}min'
          '${due != null ? ' · due ${DateFormat('HH:mm').format(due)}${at.isAfter(due) ? ' (overdue)' : ''}' : ''}';
    } else if (bolus.completed > 0) {
      status = 'Given ${bolus.completed}; ${bolus.repeatsLeft} repeat${bolus.repeatsLeft == 1 ? '' : 's'} left';
    } else {
      status = 'Not started';
    }
    return Padding(
      key: ValueKey('fluid-bolus-${order.id}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title(order, planned),
                const SizedBox(height: 4),
                Text(status,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: start != null ? const Color(0xFFEA580C) : Colors.grey.shade700,
                    )),
              ],
            ),
          ),
          if (bolus.isRunning)
            FilledButton.icon(
              icon: const Icon(LucideIcons.check, size: 14),
              label: const Text('Record completed'),
              onPressed: () => onCompleteBolus(order),
            )
          else if (bolus.canStart)
            OutlinedButton.icon(
              icon: const Icon(LucideIcons.play, size: 14),
              label: Text(bolus.completed > 0 ? 'Start repeat' : 'Start bolus'),
              onPressed: () => onStartBolus(order),
            ),
        ],
      ),
    );
  }

  Widget _replacementRow(MedicationOrder order, ReplacementDose dose, DateTime at) {
    final due = dose.isDue(at);
    final time = DateFormat('HH:mm').format(dose.windowTo);
    final window = '${DateFormat('HH:mm').format(dose.windowFrom)}-$time';
    final losses = '${dose.output.displayName} ${_fmt(dose.lostMl)} mL ($window)';
    final status = due
        ? 'Due $time: $losses → give ${_fmt(dose.volumeMl)} mL'
        : 'Next $time: $losses so far';
    return Padding(
      key: ValueKey('fluid-replacement-${order.id}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title(order, 'every ${ReplacementDose.windowHoursOf(order)} h, ${_fmt(dose.ratio)}:1'),
                const SizedBox(height: 4),
                Text(status,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: due ? const Color(0xFF7C3AED) : Colors.grey.shade700,
                    )),
              ],
            ),
          ),
          if (due && onGiveReplacement != null)
            FilledButton.icon(
              icon: const Icon(LucideIcons.repeat, size: 14),
              label: const Text('Give replacement'),
              onPressed: () => onGiveReplacement!(order, dose),
            ),
        ],
      ),
    );
  }
}

/// What [PumpReadingDialog] records: the volume the pump says has run in
/// from the current bag.
class PumpReading {
  final double bagInfusedMl;
  final String? notes;

  const PumpReading(this.bagInfusedMl, this.notes);
}

/// A pump volume check: the nurse reads the pump's volume infused for the
/// current bag, which replaces the estimate.
class PumpReadingDialog extends StatefulWidget {
  final MedicationOrder order;
  final BagProgress? bag;

  const PumpReadingDialog({super.key, required this.order, this.bag});

  @override
  State<PumpReadingDialog> createState() => _PumpReadingDialogState();
}

class _PumpReadingDialogState extends State<PumpReadingDialog> {
  final _reading = TextEditingController();
  final _notes = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reading.dispose();
    _notes.dispose();
    super.dispose();
  }

  double? get _value => double.tryParse(_reading.text.trim());

  void _save() {
    final value = _value;
    if (value == null || value < 0) {
      setState(() => _error = 'Enter the volume the pump shows for this bag, in mL.');
      return;
    }
    final notes = _notes.text.trim();
    Navigator.of(context).pop(PumpReading(value, notes.isEmpty ? null : notes));
  }

  @override
  Widget build(BuildContext context) {
    final bag = widget.bag;
    final value = _value;
    final difference = bag != null && value != null ? value - bag.infusedMl : null;
    final overBag = bag != null && value != null && value > bag.bagVolumeMl;
    return AlertDialog(
      title: Text('Pump reading - ${widget.order.medicationName}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (bag != null)
              Text(
                'Estimated from the rate: ${_fmt(bag.infusedMl.roundToDouble())} of '
                '${_fmt(bag.bagVolumeMl)} mL from this bag.',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
              ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('pump-reading'),
              controller: _reading,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              onChanged: (_) => setState(() => _error = null),
              decoration: const InputDecoration(
                labelText: 'Volume infused from this bag (pump) *',
                suffixText: 'mL',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (difference != null) ...[
              const SizedBox(height: 8),
              Text(
                'The balance will be corrected by ${difference >= 0 ? '+' : ''}${_fmt(difference.roundToDouble())} mL.',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
            if (overBag) ...[
              const SizedBox(height: 4),
              const Text(
                'That is more than the bag holds - check the reading.',
                style: TextStyle(fontSize: 12, color: Color(0xFFD97706)),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Notes',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Record')),
      ],
    );
  }
}

/// What [ReplacementDoseDialog] records: the volume given (0 when there was
/// nothing to replace).
class ReplacementGiven {
  final double volumeMl;
  final String? notes;

  const ReplacementGiven(this.volumeMl, this.notes);
}

/// Gives a replacement dose, prefilled with the losses charted in its window
/// times the ratio.
class ReplacementDoseDialog extends StatefulWidget {
  final MedicationOrder order;
  final ReplacementDose dose;

  const ReplacementDoseDialog({super.key, required this.order, required this.dose});

  @override
  State<ReplacementDoseDialog> createState() => _ReplacementDoseDialogState();
}

class _ReplacementDoseDialogState extends State<ReplacementDoseDialog> {
  late final TextEditingController _volume;
  final _notes = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _volume = TextEditingController(text: _fmt(widget.dose.volumeMl.roundToDouble()));
  }

  @override
  void dispose() {
    _volume.dispose();
    _notes.dispose();
    super.dispose();
  }

  double? get _value => double.tryParse(_volume.text.trim());

  void _save() {
    final value = _value;
    if (value == null || value < 0) {
      setState(() => _error = 'Enter the volume given, in mL - 0 if there was nothing to replace.');
      return;
    }
    final notes = _notes.text.trim();
    Navigator.of(context).pop(ReplacementGiven(value, notes.isEmpty ? null : notes));
  }

  @override
  Widget build(BuildContext context) {
    final dose = widget.dose;
    final window = '${DateFormat('HH:mm').format(dose.windowFrom)}-${DateFormat('HH:mm').format(dose.windowTo)}';
    final nothing = _value == 0;
    return AlertDialog(
      title: Text('Replacement - ${widget.order.medicationName}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${dose.output.displayName} losses charted $window: ${_fmt(dose.lostMl)} mL.\n'
              'Replace ${_fmt(dose.ratio)}:1 → ${_fmt(dose.volumeMl)} mL.',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('replacement-volume'),
              controller: _volume,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              onChanged: (_) => setState(() => _error = null),
              decoration: const InputDecoration(
                labelText: 'Volume to give *',
                suffixText: 'mL',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Notes',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: _save,
          child: Text(nothing ? 'Record nothing to replace' : 'Record given'),
        ),
      ],
    );
  }
}

/// Asks before starting a bolus, showing what it is.
Future<bool?> showBolusStartDialog(BuildContext context, MedicationOrder order) {
  final minutes = order.fluidProfile?.bolusDurationMinutes;
  final volume = double.tryParse(order.dose);
  final rate = volume != null && minutes != null && minutes > 0 ? volume * 60 / minutes : null;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Start ${order.medicationName}?'),
      content: Text(
        'Give ${order.dose} ${order.unit}${minutes != null ? ' over $minutes min' : ''}'
        '${rate != null ? ' - pump rate ${_fmt(rate.roundToDouble())} mL/hr' : ''}.'
        '${order.fluidProfile?.reassessCriteria != null ? '\n\nReassess: ${order.fluidProfile!.reassessCriteria}.' : ''}',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Start bolus')),
      ],
    ),
  );
}

/// What [BolusCompleteDialog] records: the volume actually given and the
/// reassessment, in words.
class BolusCompletion {
  final double volumeMl;
  final String reassessment;

  const BolusCompletion(this.volumeMl, this.reassessment);
}

/// Records a bolus as completed: the volume actually given, and the
/// reassessment the order asks for.
class BolusCompleteDialog extends StatefulWidget {
  final MedicationOrder order;

  const BolusCompleteDialog({super.key, required this.order});

  @override
  State<BolusCompleteDialog> createState() => _BolusCompleteDialogState();
}

class _BolusCompleteDialogState extends State<BolusCompleteDialog> {
  late final TextEditingController _volume;
  final _map = TextEditingController();
  final _hr = TextEditingController();
  final _crt = TextEditingController();
  final _notes = TextEditingController();
  String? _response;
  bool _crackles = false;
  String? _error;

  static const _responses = ['Improved', 'No change', 'Worse'];

  @override
  void initState() {
    super.initState();
    _volume = TextEditingController(text: widget.order.dose);
  }

  @override
  void dispose() {
    for (final c in [_volume, _map, _hr, _crt, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final volume = double.tryParse(_volume.text.trim());
    if (volume == null || volume <= 0) {
      setState(() => _error = 'Enter the volume actually given, in mL.');
      return;
    }
    if (_response == null) {
      setState(() => _error = 'Record the response to the bolus.');
      return;
    }
    final parts = [
      'Response: ${_response!.toLowerCase()}',
      if (_map.text.trim().isNotEmpty) 'MAP ${_map.text.trim()} mmHg',
      if (_hr.text.trim().isNotEmpty) 'HR ${_hr.text.trim()}/min',
      if (_crt.text.trim().isNotEmpty) 'CRT ${_crt.text.trim()} s',
      _crackles ? 'new lung crackles' : 'no new lung crackles',
      if (_notes.text.trim().isNotEmpty) _notes.text.trim(),
    ];
    Navigator.of(context).pop(BolusCompletion(volume, parts.join('; ')));
  }

  Widget _number(TextEditingController c, String label, String suffix, {Key? key}) => TextField(
        key: key,
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(
          labelText: label,
          suffixText: suffix,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final criteria = widget.order.fluidProfile?.reassessCriteria;
    return AlertDialog(
      title: Text('${widget.order.medicationName} completed'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _number(_volume, 'Volume actually given *', 'mL', key: const Key('bolus-volume')),
              const SizedBox(height: 16),
              Text('Reassessment${criteria != null ? ' ($criteria)' : ''}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final r in _responses)
                    ChoiceChip(
                      label: Text(r),
                      selected: _response == r,
                      onSelected: (_) => setState(() => _response = r),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _number(_map, 'MAP', 'mmHg')),
                  const SizedBox(width: 8),
                  Expanded(child: _number(_hr, 'Heart rate', '/min')),
                  const SizedBox(width: 8),
                  Expanded(child: _number(_crt, 'CRT', 's')),
                ],
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('New lung crackles', style: TextStyle(fontSize: 13)),
                value: _crackles,
                onChanged: (v) => setState(() => _crackles = v ?? false),
              ),
              TextField(
                controller: _notes,
                decoration: const InputDecoration(
                  labelText: 'Notes',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Record')),
      ],
    );
  }
}
