import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:get/get.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/models/isbt128.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/models/staff_credentials.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/badge_auth_client.dart';
import '../../../../data/services/device_settings.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/scan_field.dart';
import '../controllers/patient_controller.dart';
import '../../../../data/models/fluid_mar.dart';
import '../../../../data/models/fluid_record.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/transfusion.dart';
import '../../../../data/models/vital_entry.dart';

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// A fluid order's purpose, as a pill on the MAR.
class FluidPurposeBadge extends StatelessWidget {
  final MedicationOrder order;

  const FluidPurposeBadge({super.key, required this.order});

  static (String, IconData, Color)? describe(MedicationOrder order) {
    final profile = order.fluidProfile;
    if (order.therapyCategory == TherapyCategory.medication || profile == null) return null;
    if (order.therapyCategory == TherapyCategory.bloodProduct) {
      final pack = profile.blood?.mtpPack;
      return (pack != null ? 'MTP pack $pack' : 'Transfusion', LucideIcons.droplet, const Color(0xFFDC2626));
    }
    if (profile.fluidClass == FluidClass.albumin) {
      final percent = AlbuminDose.concentrationPercentOf(order);
      return (percent != null ? 'Albumin ${_fmt(percent)}%' : 'Albumin', LucideIcons.flaskConical,
          const Color(0xFFD97706));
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
      FluidPurpose.burnResuscitation =>
        ('Burn Resuscitation', LucideIcons.flame, const Color(0xFFEA580C)),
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
/// the losses it replaces - and each blood order's units, with the bedside
/// check, the 15-minute check, completion and any reaction. Drug infusions
/// and a fluid's own start/titrate/pause/stop controls stay in the
/// Continuous Infusions section.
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
  final List<TransfusionObservation> transfusionObservations;
  final void Function(MedicationOrder order)? onStartUnit;
  final void Function(MedicationOrder order, TransfusionUnit unit)? onUnitCheck;
  final void Function(MedicationOrder order, TransfusionUnit unit)? onCompleteUnit;
  final void Function(MedicationOrder order, TransfusionUnit unit)? onReaction;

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
    this.transfusionObservations = const [],
    this.onStartUnit,
    this.onUnitCheck,
    this.onCompleteUnit,
    this.onReaction,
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
    final transfusions = <(MedicationOrder, TransfusionProgress)>[
      for (final o in orders)
        if (TransfusionProgress.isTransfusionOrder(o))
          if (TransfusionProgress.of(o, administrations, transfusionObservations) case final p
              when (o.status == MedicationOrderStatus.active && !p.isFinished) ||
                  (o.status == MedicationOrderStatus.onHold && p.hadReaction))
            (o, p),
    ];
    if (bags.isEmpty && boluses.isEmpty && replacements.isEmpty && transfusions.isEmpty) {
      return const SizedBox.shrink();
    }
    final pastReaction = transfusions.isEmpty
        ? null
        : transfusionObservations.lastWhereOrNullReaction();
    final given = TransfusionProgress.unitsGiven(orders, administrations);
    final packs = {for (final o in orders) ?o.fluidProfile?.blood?.mtpPack};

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
          if (pastReaction != null) _pastReactionBanner(pastReaction),
          for (final (order, progress) in transfusions) _transfusionRow(order, progress, at),
          if (transfusions.isNotEmpty && packs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Massive transfusion: ${packs.length} pack${packs.length == 1 ? '' : 's'} released',
                style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C), fontWeight: FontWeight.w600),
              ),
            ),
          if (transfusions.isNotEmpty && given.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                'Blood given: ${[for (final e in given.entries) '${_componentShort(e.key)} ${e.value}'].join(' · ')}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontWeight: FontWeight.w600),
              ),
            ),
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

  /// Tells the nurse when a burn order's rate is due to step, and to what.
  ///
  /// It does not change the rate. Parkland is a starting estimate titrated
  /// against urine output, so a rate that moved on its own would both
  /// overwrite a deliberate clinical decision and land on the administration
  /// record with nobody's name against it.
  List<Widget> _burnPhaseBanner(MedicationOrder order, DateTime at) {
    final change = BurnSchedule.forOrder(order, at);
    if (change == null) return const [];
    final colour = change.windowClosed
        ? const Color(0xFFDC2626)
        : const Color(0xFFEA580C);
    final running = change.runningRateMlPerHr;
    final indicated = change.indicatedRateMlPerHr;
    return [
      const SizedBox(height: 8),
      Container(
        key: ValueKey('burn-phase-${order.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: colour.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colour.withValues(alpha: 0.5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(LucideIcons.flame, size: 16, color: colour),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                change.windowClosed
                    ? 'Burn resuscitation: 24 hours since the burn '
                        '(${DateFormat('HH:mm').format(change.at)}). Parkland '
                        'no longer applies — review against urine output and '
                        'clinical state.'
                    : 'Burn resuscitation: first 8 hours ended '
                        '${DateFormat('HH:mm').format(change.at)}. Parkland '
                        'indicates '
                        '${indicated == null ? '-' : '${_fmt(indicated.roundToDouble())} mL/hr'}'
                        '${running == null ? '' : ', pump is at ${_fmt(running.roundToDouble())} mL/hr'}'
                        '. Titrate to urine output.',
                style: TextStyle(
                  fontSize: 12,
                  color: colour,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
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
          ..._burnPhaseBanner(order, at),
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

  static String _componentShort(BloodComponent c) => switch (c) {
        BloodComponent.prbc => 'PRBC',
        BloodComponent.wholeBlood => 'Whole blood',
        BloodComponent.ffp => 'FFP',
        BloodComponent.platelets => 'Platelets',
        BloodComponent.cryoprecipitate => 'Cryo',
      };

  Widget _pastReactionBanner(TransfusionObservation o) {
    return Container(
      key: const ValueKey('fluid-past-reaction'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.triangleAlert, size: 16, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Previous transfusion reaction: ${o.reaction!.type.displayName} '
              '(${DateFormat('d MMM HH:mm').format(o.observedAt)})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFB91C1C)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _transfusionRow(MedicationOrder order, TransfusionProgress p, DateTime at) {
    final running = p.running;
    final held = order.status == MedicationOrderStatus.onHold;
    final detail = '${p.done} of ${p.ordered} unit${p.ordered == 1 ? '' : 's'} given · '
        'max ${p.maxMinutes} min a unit';
    final String status;
    var alert = false;
    if (held) {
      status = 'Stopped after a reaction - on hold for a doctor to review';
      alert = true;
    } else if (running != null) {
      final parts = ['Unit ${running.unitNumber} running ${running.runTime(at).inMinutes}min'];
      if (running.fifteenMinuteCheck == null) {
        final overdue = running.isCheckOverdue(at);
        alert = overdue;
        parts.add(overdue
            ? '15-min check OVERDUE'
            : '15-min check ${running.isCheckDue(at) ? 'due now' : 'at ${DateFormat('HH:mm').format(running.checkDueAt)}'}');
      }
      if (running.isOverTime(at, p.maxMinutes)) {
        alert = true;
        parts.add('over ${p.maxMinutes} min');
      }
      status = parts.join(' · ');
    } else {
      status = p.done == 0 ? 'Not started' : 'Next unit to check and start';
    }
    return Padding(
      key: ValueKey('fluid-transfusion-${order.id}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(order, detail),
          const SizedBox(height: 4),
          Text(status,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: alert
                    ? const Color(0xFFDC2626)
                    : (running != null ? const Color(0xFFB45309) : Colors.grey.shade700),
              )),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (running != null && !held) ...[
                if (running.fifteenMinuteCheck == null && onUnitCheck != null)
                  OutlinedButton.icon(
                    icon: const Icon(LucideIcons.activity, size: 14),
                    label: const Text('15-min check'),
                    onPressed: () => onUnitCheck!(order, running),
                  ),
                if (onCompleteUnit != null)
                  FilledButton.icon(
                    icon: const Icon(LucideIcons.check, size: 14),
                    label: const Text('Complete unit'),
                    onPressed: () => onCompleteUnit!(order, running),
                  ),
                if (onReaction != null)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                    icon: const Icon(LucideIcons.octagonAlert, size: 14),
                    label: const Text('Reaction'),
                    onPressed: () => onReaction!(order, running),
                  ),
              ] else if (p.canStart && !held && onStartUnit != null)
                FilledButton.icon(
                  icon: const Icon(LucideIcons.shieldCheck, size: 14),
                  label: const Text('Check & start unit'),
                  onPressed: () => onStartUnit!(order),
                ),
            ],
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
  // Concentrated albumin: MAP and heart rate are required, and RR and SpO2
  // asked for - it draws fluid into the circulation.
  final bool requireVitals;

  const BolusCompleteDialog({super.key, required this.order, this.requireVitals = false});

  @override
  State<BolusCompleteDialog> createState() => _BolusCompleteDialogState();
}

class _BolusCompleteDialogState extends State<BolusCompleteDialog> {
  late final TextEditingController _volume;
  final _map = TextEditingController();
  final _hr = TextEditingController();
  final _crt = TextEditingController();
  final _rr = TextEditingController();
  final _spo2 = TextEditingController();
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
    for (final c in [_volume, _map, _hr, _crt, _rr, _spo2, _notes]) {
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
    if (widget.requireVitals && (_map.text.trim().isEmpty || _hr.text.trim().isEmpty)) {
      setState(() => _error = 'Concentrated albumin: record MAP and heart rate.');
      return;
    }
    final parts = [
      'Response: ${_response!.toLowerCase()}',
      if (_map.text.trim().isNotEmpty) 'MAP ${_map.text.trim()} mmHg',
      if (_hr.text.trim().isNotEmpty) 'HR ${_hr.text.trim()}/min',
      if (_crt.text.trim().isNotEmpty) 'CRT ${_crt.text.trim()} s',
      if (_rr.text.trim().isNotEmpty) 'RR ${_rr.text.trim()}/min',
      if (_spo2.text.trim().isNotEmpty) 'SpO2 ${_spo2.text.trim()}%',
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
                  Expanded(
                      child: _number(_map, widget.requireVitals ? 'MAP *' : 'MAP', 'mmHg',
                          key: const Key('bolus-map'))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _number(_hr, widget.requireVitals ? 'Heart rate *' : 'Heart rate', '/min',
                          key: const Key('bolus-hr'))),
                  const SizedBox(width: 8),
                  Expanded(child: _number(_crt, 'CRT', 's')),
                ],
              ),
              if (widget.requireVitals) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _number(_rr, 'Resp. rate', '/min')),
                    const SizedBox(width: 8),
                    Expanded(child: _number(_spo2, 'SpO2', '%')),
                    const SizedBox(width: 8),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Concentrated albumin draws fluid into the circulation - watch for overload.',
                  style: TextStyle(fontSize: 12, color: Color(0xFFD97706)),
                ),
              ],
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

extension on List<TransfusionObservation> {
  /// The latest reaction, if the patient has had one.
  TransfusionObservation? lastWhereOrNullReaction() {
    for (var i = length - 1; i >= 0; i--) {
      if (this[i].reaction != null) return this[i];
    }
    return null;
  }
}

/// The vitals taken at a step of a blood unit. Blood pressure, heart rate
/// and temperature are required; respiratory rate and SpO2 are optional.
class _UnitVitals {
  final bp = TextEditingController();
  final hr = TextEditingController();
  final temp = TextEditingController();
  final rr = TextEditingController();
  final spo2 = TextEditingController();

  void dispose() {
    for (final c in [bp, hr, temp, rr, spo2]) {
      c.dispose();
    }
  }

  String? get missing => bp.text.trim().isEmpty || hr.text.trim().isEmpty || temp.text.trim().isEmpty
      ? 'Record blood pressure, heart rate and temperature.'
      : null;

  VitalEntry get entry => VitalEntry(
        id: '',
        patientId: '',
        encounterId: '',
        timestamp: DateTime.now(),
        bloodPressure: bp.text.trim(),
        heartRate: int.tryParse(hr.text.trim()),
        temperature: double.tryParse(temp.text.trim()),
        respiratoryRate: int.tryParse(rr.text.trim()),
        spo2: int.tryParse(spo2.text.trim()),
      );

  Widget _field(TextEditingController c, String label, String suffix, String key, {String pattern = r'[0-9.]'}) =>
      SizedBox(
        width: 120,
        child: TextField(
          key: Key(key),
          controller: c,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(pattern))],
          decoration: InputDecoration(
            labelText: label,
            suffixText: suffix,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      );

  Widget fields(String title) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _field(bp, 'BP *', 'mmHg', 'tx-bp', pattern: r'[0-9/]'),
              _field(hr, 'HR *', '/min', 'tx-hr'),
              _field(temp, 'Temp *', '°C', 'tx-temp'),
              _field(rr, 'RR', '/min', 'tx-rr'),
              _field(spo2, 'SpO2', '%', 'tx-spo2'),
            ],
          ),
        ],
      );
}

Widget _errorText(String? error) => error == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(error, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
      );

/// What [TransfusionStartDialog] records.
class TransfusionStart {
  final String unitNumber;

  /// The bag in the registry. Required: the server refuses a start without
  /// it, because a typed number cannot be checked against anything.
  final String bloodUnitId;
  final String witnessId;
  final VitalEntry baseline;
  final String? notes;

  const TransfusionStart(
      this.unitNumber, this.bloodUnitId, this.witnessId, this.baseline, this.notes);
}

/// The two-nurse bedside check and baseline vitals before a blood unit
/// starts. [witnesses] are the other staff who may co-sign (uid -> name).
class TransfusionStartDialog extends StatefulWidget {
  final MedicationOrder order;
  final Map<String, String> witnesses;

  const TransfusionStartDialog({super.key, required this.order, required this.witnesses});

  @override
  State<TransfusionStartDialog> createState() => _TransfusionStartDialogState();
}

class _TransfusionStartDialogState extends State<TransfusionStartDialog> {
  final _notes = TextEditingController();
  final _vitals = _UnitVitals();
  late final List<String> _checks;
  late final List<bool> _checked;
  String? _witness;
  String? _error;

  /// The units the blood bank has issued for this patient. Nothing else can
  /// be hung, so nothing else is offered.
  List<BloodUnit> _issued = const [];
  BloodUnit? _selected;
  bool _loading = true;

  /// What the server says about the selected unit: null when it may be hung,
  /// otherwise why not. Checked again on the server when Start is pressed;
  /// this is so the nurse finds out at the fridge, not after filling a form.
  String? _refusal;
  bool _checking = false;

  /// Set once a scanned wristband matches this order's patient. The identity
  /// check is ticked by the scan rather than by hand, because a tick a nurse
  /// makes is a claim and a scan is a fact.
  String? _wristbandConfirmed;

  /// The second nurse, established by their badge rather than chosen from a
  /// list. Takes precedence over the dropdown, and may be someone the staff
  /// cache has never loaded - which is the realistic case at 03:00.
  BadgeIdentity? _scannedWitness;

  @override
  void initState() {
    super.initState();
    _loadIssuedUnits();
    final abo = widget.order.fluidProfile?.blood?.aboRhRequirement;
    _checks = [
      'Patient identity (name, date of birth, ID band) matches the unit and the request',
      'ABO/Rh compatible with the patient${abo != null && abo.isNotEmpty ? ' ($abo)' : ''}',
      'Unit number matches the compatibility label',
      'Unit in date, bag intact, no clots or discolouration',
    ];
    _checked = List.filled(_checks.length, false);
  }

  Future<void> _loadIssuedUnits() async {
    try {
      final units = await Get.find<DatabaseService>().getBloodUnitsStream().first;
      if (!mounted) return;
      setState(() {
        _issued = [
          for (final u in units)
            if (u.status == BloodUnitStatus.issued &&
                u.reservedForPatientId == widget.order.patientId)
              u,
        ];
        _loading = false;
        // One unit out for this patient is the usual case; select it so the
        // nurse confirms rather than chooses.
        if (_issued.length == 1) _select(_issued.single);
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Accepts a wristband that identifies this order's patient. Matched on the
  /// patient's own id or national id: a field hospital's wristband carries
  /// whichever the printer had.
  Future<String?> _scanWristband(String value) async {
    final needle = value.trim().toLowerCase();
    final patient = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
            .patients
            .firstWhereOrNull((p) => p.id == widget.order.patientId)
        : null;
    final accepted = needle == widget.order.patientId.toLowerCase() ||
        (patient != null && needle == patient.nationalId.trim().toLowerCase());
    if (!accepted) {
      return 'That wristband is not this patient. Check the band against the '
          'chart before going any further.';
    }
    setState(() {
      _wristbandConfirmed = patient?.name ?? 'this patient';
      _checked[0] = true;
    });
    return null;
  }

  /// Accepts a code that names one of the units issued for this patient.
  /// Anything else is refused by name rather than silently ignored.
  Future<String?> _scanUnit(String value) async {
    // A label carries several barcodes and the nearest one is not always the
    // donation number. Say which one was scanned rather than "no match".
    final wrongBarcode = Isbt128.refusal(value);
    if (wrongBarcode != null) return wrongBarcode;

    final needle = Isbt128.canonical(value);
    if (needle == null) return 'Scan or type the donation number.';

    // Both sides are canonicalised, so a bag booked in by scanning still
    // matches a number typed off the label, and the other way round.
    final match = _issued.firstWhereOrNull(
        (u) => Isbt128.canonical(u.donationNumber) == needle);
    if (match == null) {
      return _issued.isEmpty
          ? 'No unit has been issued for this patient.'
          : 'That is not a unit issued for this patient. Issued: '
              '${_issued.map((u) => Isbt128.readable(u.donationNumber)).join(', ')}.';
    }
    _select(match);
    return null;
  }

  /// Resolves a scanned badge to a person. A badge is only a number and a
  /// token until badge-auth says whose it is, so this asks - and refuses the
  /// nurse's own badge, because a second check by the same pair of hands is
  /// not a second check.
  Future<String?> _scanWitness(String value) async {
    final credential = BadgeCredential.tryParseScan(value);
    if (credential == null) {
      return 'That is not a staff badge.';
    }
    // Who is giving it. The controller is the usual source; the service is
    // the fallback, because failing to identify the nurse must not quietly
    // turn off the check that their own badge is not a second check.
    final me = (Get.isRegistered<AuthController>()
            ? Get.find<AuthController>().user.value?.uid
            : null) ??
        (Get.isRegistered<AuthService>()
            ? Get.find<AuthService>().currentUser?.uid
            : null);
    try {
      final who = await Get.find<BadgeAuthClient>().resolve(
        credential,
        deviceId: Get.isRegistered<DeviceSettings>()
            ? Get.find<DeviceSettings>().deviceId.value
            : '',
      );
      if (me != null && who.userId == me) {
        return 'That is your own badge. The second check must be by another nurse.';
      }
      setState(() {
        _scannedWitness = who;
        _witness = null;
      });
      return null;
    } on BadgeAuthException catch (e) {
      return e.message;
    } catch (e) {
      return 'That badge could not be checked: $e';
    }
  }

  Future<void> _select(BloodUnit unit) async {
    setState(() {
      _selected = unit;
      _refusal = null;
      _checking = true;
    });
    String? refusal;
    try {
      refusal = await Get.find<DatabaseService>().transfusionStartRefusal(
        bloodUnitId: unit.id,
        patientId: widget.order.patientId,
      );
    } catch (e) {
      refusal = 'Could not verify this unit: $e';
    }
    if (!mounted) return;
    setState(() {
      _refusal = refusal;
      _checking = false;
    });
  }

  @override
  void dispose() {
    _notes.dispose();
    _vitals.dispose();
    super.dispose();
  }

  void _save() {
    final String? error;
    if (_selected == null) {
      error = 'Select the unit that was issued for this patient.';
    } else if (_checking) {
      error = 'Still verifying the unit.';
    } else if (_refusal != null) {
      error = _refusal;
    } else if (_checked.contains(false)) {
      error = 'Both nurses must confirm every check.';
    } else if (_scannedWitness == null && _witness == null) {
      error = 'Scan the second nurse\'s badge, or choose them from the list.';
    } else {
      error = _vitals.missing;
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final notes = _notes.text.trim();
    Navigator.of(context).pop(TransfusionStart(
        _selected!.donationNumber,
        _selected!.id,
        _scannedWitness?.userId ?? _witness!,
        _vitals.entry,
        notes.isEmpty ? null : notes));
  }

  /// The unit, chosen from what the blood bank issued for this patient, and
  /// the server's verdict on it. A free-text box used to sit here; it could
  /// not be checked against anything, which is exactly how the wrong bag gets
  /// hung.
  Widget _unitPicker() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          SizedBox(
              width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 10),
          Text('Looking up the units issued for this patient…',
              style: TextStyle(fontSize: 13)),
        ]),
      );
    }
    if (_issued.isEmpty) {
      return Container(
        key: const Key('tx-no-units'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
        ),
        child: const Row(children: [
          Icon(LucideIcons.triangleAlert, size: 16, color: Color(0xFFB45309)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'No unit has been issued for this patient. The blood bank must '
              'crossmatch and issue one before it can be started.',
              style: TextStyle(fontSize: 13),
            ),
          ),
        ]),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: const Key('tx-unit'),
          initialValue: _selected?.id,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Unit issued for this patient *',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            for (final u in _issued)
              DropdownMenuItem(
                value: u.id,
                child: Text(
                  '${Isbt128.readable(u.donationNumber)} · ${u.groupLabel} · '
                  '${u.component.displayName}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) {
            final unit = _issued.firstWhere((u) => u.id == v);
            _select(unit);
          },
        ),
        if (_selected != null) ...[
          const SizedBox(height: 8),
          _verdict(),
        ],
      ],
    );
  }

  Widget _verdict() {
    if (_checking) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          SizedBox(
              width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 8),
          Text('Verifying the unit…', style: TextStyle(fontSize: 12)),
        ]),
      );
    }
    final failed = _refusal != null;
    final colour = failed ? const Color(0xFFDC2626) : const Color(0xFF059669);
    return Container(
      key: Key(failed ? 'tx-unit-refused' : 'tx-unit-verified'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colour.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(failed ? LucideIcons.circleX : LucideIcons.circleCheck,
              size: 16, color: colour),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _refusal ??
                  'Issued for this patient, in date, screened, and compatible.',
              style: TextStyle(
                  fontSize: 12, color: colour, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final blood = widget.order.fluidProfile?.blood;
    return AlertDialog(
      title: Text('Check & start - ${widget.order.medicationName}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (blood != null)
                Text(
                  [
                    blood.component.displayName,
                    if (blood.volumeMlPerUnit != null) '${_fmt(blood.volumeMlPerUnit!)} mL a unit',
                    'no more than ${blood.maxDurationMinutes} min',
                    if (blood.filterRequired) 'blood giving set (170-200 µm filter)',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
              const SizedBox(height: 12),
              ScanField(
                key: const Key('tx-scan-wristband'),
                label: 'Patient wristband',
                helperText: 'Scan the band, or type the patient or national id',
                confirmation: _wristbandConfirmed == null
                    ? null
                    : 'Wristband matches $_wristbandConfirmed',
                onSubmitted: _scanWristband,
              ),
              const SizedBox(height: 10),
              if (_issued.isNotEmpty)
                ScanField(
                  key: const Key('tx-scan-unit'),
                  label: 'Unit',
                  helperText: 'Scan the bag, or pick it below',
                  onSubmitted: _scanUnit,
                ),
              if (_issued.isNotEmpty) const SizedBox(height: 10),
              _unitPicker(),
              const SizedBox(height: 8),
              for (var i = 0; i < _checks.length; i++)
                CheckboxListTile(
                  key: Key('tx-check-$i'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(_checks[i], style: const TextStyle(fontSize: 13)),
                  value: _checked[i],
                  onChanged: (v) => setState(() => _checked[i] = v ?? false),
                ),
              const SizedBox(height: 8),
              ScanField(
                key: const Key('tx-scan-witness'),
                label: "Second nurse's badge",
                helperText: 'Scan their badge, or choose them below',
                confirmation: _scannedWitness == null
                    ? null
                    : 'Checked by ${_scannedWitness!.name}'
                        '${_scannedWitness!.roleName == null ? "" : " · ${_scannedWitness!.roleName}"}',
                onSubmitted: _scanWitness,
              ),
              if (_scannedWitness != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const Key('tx-clear-witness'),
                    onPressed: () => setState(() => _scannedWitness = null),
                    child: const Text('Use the list instead'),
                  ),
                ),
              if (_scannedWitness == null) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: const Key('tx-witness'),
                  initialValue: _witness,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Second nurse who checked *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final e in widget.witnesses.entries)
                      DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _witness = v),
                ),
              ],
              const SizedBox(height: 16),
              _vitals.fields('Baseline vitals'),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder(), isDense: true),
              ),
              _errorText(_error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Start unit')),
      ],
    );
  }
}

/// What [TransfusionVitalsDialog] records. [reactionSuspected] means the
/// nurse saw signs of a reaction: record it as one instead.
class TransfusionVitals {
  final VitalEntry? vitals;
  final double? volumeMl;
  final String? notes;
  final bool reactionSuspected;

  const TransfusionVitals({this.vitals, this.volumeMl, this.notes, this.reactionSuspected = false});
}

/// The 15-minute check of a running unit, or its completion with the
/// volume given.
class TransfusionVitalsDialog extends StatefulWidget {
  final MedicationOrder order;
  final TransfusionUnit unit;
  final bool completion;
  final int maxMinutes;
  final DateTime? now;

  const TransfusionVitalsDialog({
    super.key,
    required this.order,
    required this.unit,
    required this.completion,
    this.maxMinutes = 240,
    this.now,
  });

  @override
  State<TransfusionVitalsDialog> createState() => _TransfusionVitalsDialogState();
}

class _TransfusionVitalsDialogState extends State<TransfusionVitalsDialog> {
  final _vitals = _UnitVitals();
  final _notes = TextEditingController();
  late final TextEditingController _volume;
  bool _reaction = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final perUnit = widget.order.fluidProfile?.blood?.volumeMlPerUnit;
    _volume = TextEditingController(text: perUnit != null ? _fmt(perUnit) : '');
  }

  @override
  void dispose() {
    _vitals.dispose();
    _notes.dispose();
    _volume.dispose();
    super.dispose();
  }

  void _save() {
    if (_reaction) {
      Navigator.of(context).pop(const TransfusionVitals(reactionSuspected: true));
      return;
    }
    final volume = double.tryParse(_volume.text.trim());
    final String? error = widget.completion && (volume == null || volume <= 0)
        ? 'Enter the volume given, in mL.'
        : _vitals.missing;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final notes = _notes.text.trim();
    Navigator.of(context).pop(TransfusionVitals(
      vitals: _vitals.entry,
      volumeMl: widget.completion ? volume : null,
      notes: notes.isEmpty ? null : notes,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final minutes = widget.unit.runTime(widget.now ?? DateTime.now()).inMinutes;
    final over = minutes > widget.maxMinutes;
    return AlertDialog(
      title: Text(widget.completion
          ? 'Complete unit ${widget.unit.unitNumber}'
          : '15-minute check - unit ${widget.unit.unitNumber}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Running $minutes min${over ? ' - over the ${widget.maxMinutes}-minute limit' : ''}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: over ? const Color(0xFFDC2626) : Colors.grey.shade700,
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                key: const Key('tx-reaction-signs'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Signs of a reaction (fever, rigors, rash, breathlessness, pain, falling BP)',
                  style: TextStyle(fontSize: 13),
                ),
                value: _reaction,
                onChanged: (v) => setState(() => _reaction = v ?? false),
              ),
              if (!_reaction) ...[
                if (widget.completion) ...[
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('tx-volume'),
                    controller: _volume,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    decoration: const InputDecoration(
                      labelText: 'Volume given *',
                      suffixText: 'mL',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _vitals.fields(widget.completion ? 'Completion vitals' : 'Vitals at 15 minutes'),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder(), isDense: true),
                ),
              ],
              _errorText(_error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          style: _reaction ? FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)) : null,
          onPressed: _save,
          child: Text(_reaction ? 'Stop - record reaction' : 'Record'),
        ),
      ],
    );
  }
}

/// What [TransfusionReactionDialog] records.
class TransfusionReactionRecord {
  final TransfusionReaction reaction;
  final double volumeMl;
  final VitalEntry vitals;

  const TransfusionReactionRecord(this.reaction, this.volumeMl, this.vitals);
}

/// Stops a unit for a reaction: what it was, what was done, what ran in,
/// and the vitals.
class TransfusionReactionDialog extends StatefulWidget {
  final MedicationOrder order;
  final TransfusionUnit unit;

  const TransfusionReactionDialog({super.key, required this.order, required this.unit});

  @override
  State<TransfusionReactionDialog> createState() => _TransfusionReactionDialogState();
}

class _TransfusionReactionDialogState extends State<TransfusionReactionDialog> {
  final _vitals = _UnitVitals();
  final _symptoms = TextEditingController();
  final _actions = TextEditingController(
    text: 'Unit stopped; line kept open with 0.9% saline; doctor informed; unit and samples sent to the lab',
  );
  final _volume = TextEditingController();
  TransfusionReactionType? _type;
  String? _error;

  @override
  void dispose() {
    _vitals.dispose();
    _symptoms.dispose();
    _actions.dispose();
    _volume.dispose();
    super.dispose();
  }

  void _save() {
    final volume = double.tryParse(_volume.text.trim());
    final String? error;
    if (_type == null) {
      error = 'Choose the kind of reaction.';
    } else if (volume == null || volume < 0) {
      error = 'Enter the volume that ran in before the unit was stopped, in mL (0 if none).';
    } else {
      error = _vitals.missing;
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    Navigator.of(context).pop(TransfusionReactionRecord(
      TransfusionReaction(type: _type!, symptoms: text(_symptoms), actionsTaken: text(_actions)),
      volume!,
      _vitals.entry,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Transfusion reaction - unit ${widget.unit.unitNumber}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Stop the unit now. Keep the line open with 0.9% saline and call the doctor.',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final t in TransfusionReactionType.values)
                    ChoiceChip(
                      label: Text(t.displayName),
                      selected: _type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _symptoms,
                decoration: const InputDecoration(labelText: 'Signs and symptoms', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _actions,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Actions taken', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('tx-reaction-volume'),
                controller: _volume,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(
                  labelText: 'Volume that ran in *',
                  suffixText: 'mL',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              _vitals.fields('Vitals now'),
              _errorText(_error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
          onPressed: _save,
          child: const Text('Record reaction'),
        ),
      ],
    );
  }
}

/// What [AlbuminStartDialog] records.
class AlbuminStart {
  final String lotNumber;
  final String? witnessId;

  const AlbuminStart(this.lotNumber, this.witnessId);
}

/// Starts albumin: its batch, required, and - by ward policy - a second
/// nurse. [witnesses] are the other staff (uid -> name).
class AlbuminStartDialog extends StatefulWidget {
  final MedicationOrder order;
  final Map<String, String> witnesses;

  const AlbuminStartDialog({super.key, required this.order, this.witnesses = const {}});

  @override
  State<AlbuminStartDialog> createState() => _AlbuminStartDialogState();
}

class _AlbuminStartDialogState extends State<AlbuminStartDialog> {
  final _lot = TextEditingController();
  String? _witness;
  String? _error;

  @override
  void dispose() {
    _lot.dispose();
    super.dispose();
  }

  void _save() {
    final lot = _lot.text.trim();
    if (lot.isEmpty) {
      setState(() => _error = 'Enter the batch number from the bottle.');
      return;
    }
    Navigator.of(context).pop(AlbuminStart(lot, _witness));
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final minutes = order.fluidProfile?.bolusDurationMinutes;
    return AlertDialog(
      title: Text('Start ${order.medicationName}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Give ${order.dose} ${order.unit}${minutes != null ? ' over $minutes min' : ''}.',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('albumin-lot'),
              controller: _lot,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Batch number *',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: const Key('albumin-witness'),
              initialValue: _witness,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Second nurse (if ward policy asks)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('None')),
                for (final e in widget.witnesses.entries)
                  DropdownMenuItem<String?>(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _witness = v),
            ),
            _errorText(_error),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Start')),
      ],
    );
  }
}
