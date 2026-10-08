import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:get/get.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/models/isbt128.dart';
import '../../../../data/models/medical_record_number.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/models/staff_credentials.dart';
import '../../common/widgets/scan_field.dart';
import 'witness_badge_check.dart';
import '../controllers/patient_controller.dart';
import '../../../../data/models/fluid_mar.dart';
import '../../../../data/models/fluid_record.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/transfusion.dart';
import '../../../../data/models/vital_entry.dart';
import '../../../design_system/design_system.dart';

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
      return (pack != null ? 'MTP pack $pack' : 'Transfusion', LucideIcons.droplet, AppPalette.red600);
    }
    if (profile.fluidClass == FluidClass.albumin) {
      final percent = AlbuminDose.concentrationPercentOf(order);
      return (percent != null ? 'Albumin ${_fmt(percent)}%' : 'Albumin', LucideIcons.flaskConical,
          AppPalette.amber600);
    }
    // Purpose hues: they tell kinds of fluid apart, so they live here with
    // what they mean rather than in the theme (docs/design_system.md).
    return switch (profile.purpose) {
      FluidPurpose.bolus => ('Fluid Bolus', LucideIcons.zap, AppPalette.orange600),
      FluidPurpose.replacement => ('Replacement', LucideIcons.repeat, AppPalette.violet600),
      FluidPurpose.deficit => ('Deficit Correction', LucideIcons.droplets, AppPalette.cyan600),
      FluidPurpose.linePatency => ('Line Patency', LucideIcons.droplets, AppPalette.slate500),
      FluidPurpose.volumeExpansion => ('Colloid', LucideIcons.flaskConical, AppPalette.amber600),
      // Green 600: the palette has emerald, which is the success hue.
      FluidPurpose.nutrition => ('Parenteral Nutrition', LucideIcons.droplets, const Color(0xFF16A34A)),
      FluidPurpose.transfusion => ('Transfusion', LucideIcons.droplet, AppPalette.red600),
      FluidPurpose.maintenance => ('Maintenance Fluid', LucideIcons.droplets, AppPalette.cyan600),
      FluidPurpose.burnResuscitation =>
        ('Burn Resuscitation', LucideIcons.flame, AppPalette.orange600),
    };
  }

  @override
  Widget build(BuildContext context) {
    final d = describe(order);
    if (d == null) return const SizedBox.shrink();
    final (label, icon, colour) = d;
    return AppBadge(label: label, color: colour, icon: icon, outlined: true);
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

  /// Every blood order of the encounter, finished ones too, for the
  /// massive-transfusion totals: counted over the live orders only, "PRBC
  /// 6" fell to "PRBC 2" as each pack completed. Defaults to [orders].
  final List<MedicationOrder>? bloodOrders;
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
    this.bloodOrders,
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
    final given = TransfusionProgress.unitsGiven(bloodOrders ?? orders, administrations);
    final packs = {for (final o in bloodOrders ?? orders) ?o.fluidProfile?.blood?.mtpPack};

    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: AppCard(
        padding: EdgeInsets.zero,
        radius: AppRadius.inset,
        borderColor: AppColors.tintBorder(AppPalette.cyan600),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.mdPlus, AppSpacing.lg, AppSpacing.sm),
              child: Row(
                children: [
                  const Icon(LucideIcons.droplets, size: AppDimensions.iconMd, color: AppPalette.cyan600),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(child: Text('Fluids', style: context.text.sectionTitle)),
                ],
              ),
            ),
            const Divider(height: 1),
            for (final (order, bag) in bags) _bagRow(context, order, bag, at),
            for (final (order, bolus) in boluses) _bolusRow(context, order, bolus, at),
            for (final (order, dose) in replacements) _replacementRow(context, order, dose, at),
            if (pastReaction != null) _pastReactionBanner(context, pastReaction),
            for (final (order, progress) in transfusions) _transfusionRow(context, order, progress, at),
            if (transfusions.isNotEmpty && packs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xs),
                child: Text(
                  'Massive transfusion: ${packs.length} pack${packs.length == 1 ? '' : 's'} released',
                  style: context.text.bodySmall.copyWith(color: colors.dangerStrong, fontWeight: FontWeight.w600),
                ),
              ),
            if (transfusions.isNotEmpty && given.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                child: Text(
                  'Blood given: ${[for (final e in given.entries) '${_componentShort(e.key)} ${e.value}'].join(' · ')}',
                  style: context.text.bodySmall.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The order's name, its purpose pill and a detail (the rate, the plan).
  /// They wrap onto further lines rather than squeeze, so the name and the
  /// detail are never cut at a large text size.
  Widget _title(BuildContext context, MedicationOrder order, String detail) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          order.medicationName,
          style: context.text.body.copyWith(fontWeight: FontWeight.w600, color: context.colors.textPrimary),
        ),
        FluidPurposeBadge(order: order),
        if (detail.isNotEmpty)
          Text(detail, style: context.text.bodySmall.copyWith(color: context.colors.textMuted)),
      ],
    );
  }

  /// Tells the nurse when a burn order's rate is due to step, and to what.
  ///
  /// It does not change the rate. Parkland is a starting estimate titrated
  /// against urine output, so a rate that moved on its own would both
  /// overwrite a deliberate clinical decision and land on the administration
  /// record with nobody's name against it.
  List<Widget> _burnPhaseBanner(BuildContext context, MedicationOrder order, DateTime at) {
    final change = BurnSchedule.forOrder(order, at);
    if (change == null) return const [];
    final colour = change.windowClosed ? context.colors.dangerStrong : AppPalette.orange600;
    final running = change.runningRateMlPerHr;
    final indicated = change.indicatedRateMlPerHr;
    return [
      const SizedBox(height: AppSpacing.sm),
      Container(
        key: ValueKey('burn-phase-${order.id}'),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smPlus, vertical: AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.tint(colour),
          borderRadius: AppRadius.buttonAll,
          border: Border.all(color: AppColors.tintBorder(colour)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(LucideIcons.flame, size: AppDimensions.iconSm, color: colour),
            const SizedBox(width: AppSpacing.sm),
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
                style: context.text.bodySmall.copyWith(color: colour, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _bagRow(BuildContext context, MedicationOrder order, BagProgress bag, DateTime at) {
    final colors = context.colors;
    final running = order.infusionState?.status == 'running';
    final dueSoon = running && bag.isDueSoon(at);
    final colour = bag.isEmpty
        ? colors.dangerStrong
        : dueSoon
            ? colors.warningStrong
            : AppPalette.cyan600;
    final status = !running
        ? 'Paused'
        : bag.isEmpty
            ? 'Bag should be empty - change or stop it'
            : bag.emptyAt != null
                ? '${dueSoon ? 'Bag due' : 'Empty'} about ${DateFormat('HH:mm').format(bag.emptyAt!)}'
                : 'Running';
    return Padding(
      key: ValueKey('fluid-bag-${order.id}'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(context, order, bag.rateMlPerHr != null ? '${_fmt(bag.rateMlPerHr!)} mL/hr' : ''),
          ..._burnPhaseBanner(context, order, at),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(AppRadius.xs)),
            child: LinearProgressIndicator(
              value: bag.fraction,
              minHeight: AppSpacing.sm,
              color: colour,
              backgroundColor: AppColors.tint(colour),
            ),
          ),
          const SizedBox(height: AppSpacing.xsPlus),
          _ContentWithActions(
            content: Text(
              '${_fmt(bag.infusedMl.clamp(0, bag.bagVolumeMl).roundToDouble())} of '
              '${_fmt(bag.bagVolumeMl)} mL · $status',
              style: context.text.bodySmall.copyWith(color: colour, fontWeight: FontWeight.w600),
            ),
            actions: [
              if (onPumpReading != null)
                TextButton.icon(
                  icon: const Icon(LucideIcons.gauge, size: AppDimensions.iconXs),
                  label: const Text('Pump reading'),
                  onPressed: () => onPumpReading!(order),
                ),
              if (running && (dueSoon || bag.isEmpty))
                TextButton.icon(
                  icon: const Icon(LucideIcons.refreshCw, size: AppDimensions.iconXs),
                  label: const Text('Change bag'),
                  onPressed: () => onChangeBag(order),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bolusRow(BuildContext context, MedicationOrder order, BolusProgress bolus, DateTime at) {
    final colors = context.colors;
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
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
      child: _ContentWithActions(
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(context, order, planned),
            const SizedBox(height: AppSpacing.xs),
            Text(status,
                style: context.text.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: start != null ? AppPalette.orange600 : colors.textSecondary,
                )),
          ],
        ),
        actions: [
          if (bolus.isRunning)
            FilledButton.icon(
              icon: const Icon(LucideIcons.check, size: AppDimensions.iconXs),
              label: const Text('Record completed'),
              onPressed: () => onCompleteBolus(order),
            )
          else if (bolus.canStart)
            OutlinedButton.icon(
              icon: const Icon(LucideIcons.play, size: AppDimensions.iconXs),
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

  Widget _pastReactionBanner(BuildContext context, TransfusionObservation o) {
    final colors = context.colors;
    return Container(
      key: const ValueKey('fluid-past-reaction'),
      margin: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
      padding: const EdgeInsets.all(AppSpacing.smPlus),
      decoration: BoxDecoration(
        color: AppColors.tint(colors.danger),
        borderRadius: AppRadius.buttonAll,
        border: Border.all(color: AppColors.tintBorder(colors.danger)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.triangleAlert, size: AppDimensions.iconSm, color: colors.dangerStrong),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Previous transfusion reaction: ${o.reaction!.type.displayName} '
              '(${DateFormat('d MMM HH:mm').format(o.observedAt)})',
              style: context.text.bodySmall.copyWith(fontWeight: FontWeight.w600, color: colors.dangerStrong),
            ),
          ),
        ],
      ),
    );
  }

  Widget _transfusionRow(BuildContext context, MedicationOrder order, TransfusionProgress p, DateTime at) {
    final colors = context.colors;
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
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(context, order, detail),
          const SizedBox(height: AppSpacing.xs),
          Text(status,
              style: context.text.bodySmall.copyWith(
                fontWeight: FontWeight.w600,
                color: alert
                    ? colors.dangerStrong
                    : (running != null ? colors.warningStrong : colors.textSecondary),
              )),
          const SizedBox(height: AppSpacing.xsPlus),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              if (running != null && !held) ...[
                if (running.fifteenMinuteCheck == null && onUnitCheck != null)
                  OutlinedButton.icon(
                    icon: const Icon(LucideIcons.activity, size: AppDimensions.iconXs),
                    label: const Text('15-min check'),
                    onPressed: () => onUnitCheck!(order, running),
                  ),
                if (onCompleteUnit != null)
                  FilledButton.icon(
                    icon: const Icon(LucideIcons.check, size: AppDimensions.iconXs),
                    label: const Text('Complete unit'),
                    onPressed: () => onCompleteUnit!(order, running),
                  ),
                if (onReaction != null)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: colors.dangerStrong),
                    icon: const Icon(LucideIcons.octagonAlert, size: AppDimensions.iconXs),
                    label: const Text('Reaction'),
                    onPressed: () => onReaction!(order, running),
                  ),
              ] else if (p.canStart && !held && onStartUnit != null)
                FilledButton.icon(
                  icon: const Icon(LucideIcons.shieldCheck, size: AppDimensions.iconXs),
                  label: const Text('Check & start unit'),
                  onPressed: () => onStartUnit!(order),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _replacementRow(BuildContext context, MedicationOrder order, ReplacementDose dose, DateTime at) {
    final due = dose.isDue(at);
    final time = DateFormat('HH:mm').format(dose.windowTo);
    final window = '${DateFormat('HH:mm').format(dose.windowFrom)}-$time';
    final losses = '${dose.output.displayName} ${_fmt(dose.lostMl)} mL ($window)';
    final status = due
        ? 'Due $time: $losses → give ${_fmt(dose.volumeMl)} mL'
        : 'Next $time: $losses so far';
    return Padding(
      key: ValueKey('fluid-replacement-${order.id}'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
      child: _ContentWithActions(
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(context, order, 'every ${ReplacementDose.windowHoursOf(order)} h, ${_fmt(dose.ratio)}:1'),
            const SizedBox(height: AppSpacing.xs),
            Text(status,
                style: context.text.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: due ? AppPalette.violet600 : context.colors.textSecondary,
                )),
          ],
        ),
        actions: [
          if (due && onGiveReplacement != null)
            FilledButton.icon(
              icon: const Icon(LucideIcons.repeat, size: AppDimensions.iconXs),
              label: const Text('Give replacement'),
              onPressed: () => onGiveReplacement!(order, dose),
            ),
        ],
      ),
    );
  }
}

/// A MAR row's text and its buttons: side by side while there is room, and
/// the buttons on a line of their own (wrapping) when the width - read at the
/// user's text size - is short. The text is never squeezed out by them.
class _ContentWithActions extends StatelessWidget {
  final Widget content;
  final List<Widget> actions;

  const _ContentWithActions({required this.content, required this.actions});

  /// Below this width (in pixels at 100% text) the buttons go underneath.
  static const double _sideBySideWidth = 400;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return content;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth / AppDimensions.textFactor(context) < _sideBySideWidth;
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              content,
              const SizedBox(height: AppSpacing.xs),
              Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.xs, children: actions),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: content),
            const SizedBox(width: AppSpacing.sm),
            ...actions,
          ],
        );
      },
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
    final colors = context.colors;
    return AlertDialog(
      scrollable: true,
      title: Text('Pump reading - ${widget.order.medicationName}'),
      content: SizedBox(
        width: AppDimensions.dialogSmall,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (bag != null)
              Text(
                'Estimated from the rate: ${_fmt(bag.infusedMl.roundToDouble())} of '
                '${_fmt(bag.bagVolumeMl)} mL from this bag.',
                style: context.text.body.copyWith(color: colors.textSecondary),
              ),
            const SizedBox(height: AppSpacing.md),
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
              const SizedBox(height: AppSpacing.sm),
              Text(
                'The balance will be corrected by ${difference >= 0 ? '+' : ''}${_fmt(difference.roundToDouble())} mL.',
                style: context.text.bodySmall.copyWith(fontWeight: FontWeight.w600, color: colors.textPrimary),
              ),
            ],
            if (overBag) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'That is more than the bag holds - check the reading.',
                style: context.text.bodySmall.copyWith(color: colors.warningStrong),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Notes',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(_error!, style: context.text.error),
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
      scrollable: true,
      title: Text('Replacement - ${widget.order.medicationName}'),
      content: SizedBox(
        width: AppDimensions.dialogSmall,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${dose.output.displayName} losses charted $window: ${_fmt(dose.lostMl)} mL.\n'
              'Replace ${_fmt(dose.ratio)}:1 → ${_fmt(dose.volumeMl)} mL.',
              style: context.text.body,
            ),
            const SizedBox(height: AppSpacing.md),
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
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Notes',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(_error!, style: context.text.error),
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
      scrollable: true,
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
    // What went in is measured, not assumed to be what was ordered: the
    // ordered volume, written in, was charted as given unless changed.
    _volume = TextEditingController();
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
              _number(_volume, 'Volume actually given * (ordered ${widget.order.dose} ${widget.order.unit})', 'mL',
                  key: const Key('bolus-volume')),
              const SizedBox(height: AppSpacing.lg),
              Text('Reassessment${criteria != null ? ' ($criteria)' : ''}',
                  style: context.text.label.copyWith(fontWeight: FontWeight.bold, color: context.colors.textPrimary)),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final r in _responses)
                    ChoiceChip(
                      label: Text(r),
                      selected: _response == r,
                      onSelected: (_) => setState(() => _response = r),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _VitalsRow(children: [
                _number(_map, widget.requireVitals ? 'MAP *' : 'MAP', 'mmHg', key: const Key('bolus-map')),
                _number(_hr, widget.requireVitals ? 'Heart rate *' : 'Heart rate', '/min',
                    key: const Key('bolus-hr')),
                _number(_crt, 'CRT', 's'),
              ]),
              if (widget.requireVitals) ...[
                const SizedBox(height: AppSpacing.sm),
                _VitalsRow(children: [
                  _number(_rr, 'Resp. rate', '/min'),
                  _number(_spo2, 'SpO2', '%'),
                  const SizedBox.shrink(),
                ]),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Concentrated albumin draws fluid into the circulation - watch for overload.',
                  style: context.text.bodySmall.copyWith(color: context.colors.warningStrong),
                ),
              ],
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text('New lung crackles', style: context.text.body),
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
                const SizedBox(height: AppSpacing.md),
                Text(_error!, style: context.text.error),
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

/// Three vitals fields side by side, or one under another when the dialog is
/// narrow at the user's text size, so a typed value is never squeezed out of
/// its box.
class _VitalsRow extends StatelessWidget {
  final List<Widget> children;

  const _VitalsRow({required this.children});

  /// Below this width (in pixels at 100% text) the fields stack.
  static const double _sideBySideWidth = 360;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth / AppDimensions.textFactor(context) < _sideBySideWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, child) in children.indexed) ...[
                if (i > 0 && child is! SizedBox) const SizedBox(height: AppSpacing.sm),
                child,
              ],
            ],
          );
        }
        return Row(
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0) const SizedBox(width: AppSpacing.sm),
              Expanded(child: child),
            ],
          ],
        );
      },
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

  Widget _field(BuildContext context, TextEditingController c, String label, String suffix, String key,
          {String pattern = r'[0-9.]'}) =>
      SizedBox(
        // Grows with the text, so the reading and its unit stay readable.
        width: AppDimensions.scaled(context, 120),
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

  Widget fields(BuildContext context, String title) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: context.text.label.copyWith(fontWeight: FontWeight.bold, color: context.colors.textPrimary)),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _field(context, bp, 'BP *', 'mmHg', 'tx-bp', pattern: r'[0-9/]'),
              _field(context, hr, 'HR *', '/min', 'tx-hr'),
              _field(context, temp, 'Temp *', '°C', 'tx-temp'),
              _field(context, rr, 'RR', '/min', 'tx-rr'),
              _field(context, spo2, 'SpO2', '%', 'tx-spo2'),
            ],
          ),
        ],
      );
}

Widget _errorText(BuildContext context, String? error) => error == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: Text(error, style: context.text.error),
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

  /// The second nurse's badge-and-PIN check, which the database takes the
  /// witness from (attest_witness); [witnessId] is who it named.
  final String? witnessAttestationId;

  const TransfusionStart(
      this.unitNumber, this.bloodUnitId, this.witnessId, this.baseline, this.notes,
      {this.witnessAttestationId});
}

/// The two-nurse bedside check and baseline vitals before a blood unit
/// starts. The second nurse proves who they are with their badge and PIN
/// on this device; nobody is signed out.
class TransfusionStartDialog extends StatefulWidget {
  final MedicationOrder order;

  const TransfusionStartDialog({super.key, required this.order});

  @override
  State<TransfusionStartDialog> createState() => _TransfusionStartDialogState();
}

class _TransfusionStartDialogState extends State<TransfusionStartDialog> {
  final _notes = TextEditingController();
  final _vitals = _UnitVitals();
  late final List<String> _checks;
  late final List<bool> _checked;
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

  /// The second nurse, established by their badge and PIN rather than
  /// chosen from a list or read from a badge alone - and who may be someone
  /// the staff cache has never loaded, which is the realistic case at 03:00.
  WitnessAttestation? _witness;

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
  /// record number the printed band's barcode carries, or on the patient's
  /// own id or national id, for a band printed before it had one.
  Future<String?> _scanWristband(String value) async {
    final needle = value.trim().toLowerCase();
    final patient = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
            .patients
            .firstWhereOrNull((p) => p.id == widget.order.patientId)
        : null;
    final mrn = patient?.mrn;
    final accepted = needle == widget.order.patientId.toLowerCase() ||
        (mrn != null && MedicalRecordNumber.digitsOf(needle) == mrn) ||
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
    } else if (_witness == null) {
      error = 'The second nurse scans their badge and enters their PIN.';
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
        _witness!.witnessId,
        _vitals.entry,
        notes.isEmpty ? null : notes,
        witnessAttestationId: _witness!.id));
  }

  /// The unit, chosen from what the blood bank issued for this patient, and
  /// the server's verdict on it. A free-text box used to sit here; it could
  /// not be checked against anything, which is exactly how the wrong bag gets
  /// hung.
  Widget _unitPicker() {
    final colors = context.colors;
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(children: [
          const SizedBox(
              width: AppDimensions.iconSm,
              height: AppDimensions.iconSm,
              child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: AppSpacing.smPlus),
          Expanded(
            child: Text('Looking up the units issued for this patient…', style: context.text.body),
          ),
        ]),
      );
    }
    if (_issued.isEmpty) {
      return Container(
        key: const Key('tx-no-units'),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.tint(colors.warning),
          borderRadius: AppRadius.buttonAll,
          border: Border.all(color: AppColors.tintBorder(colors.warning)),
        ),
        child: Row(children: [
          Icon(LucideIcons.triangleAlert, size: AppDimensions.iconSm, color: colors.warningStrong),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'No unit has been issued for this patient. The blood bank must '
              'crossmatch and issue one before it can be started.',
              style: context.text.body,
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
          const SizedBox(height: AppSpacing.sm),
          _verdict(),
        ],
      ],
    );
  }

  Widget _verdict() {
    if (_checking) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xsPlus),
        child: Row(children: [
          const SizedBox(
              width: AppDimensions.iconXs,
              height: AppDimensions.iconXs,
              child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text('Verifying the unit…', style: context.text.bodySmall)),
        ]),
      );
    }
    final failed = _refusal != null;
    final colour = failed ? context.colors.dangerStrong : context.colors.successStrong;
    return Container(
      key: Key(failed ? 'tx-unit-refused' : 'tx-unit-verified'),
      padding: const EdgeInsets.all(AppSpacing.smPlus),
      decoration: BoxDecoration(
        color: AppColors.tint(colour),
        borderRadius: AppRadius.buttonAll,
        border: Border.all(color: AppColors.tintBorder(colour)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(failed ? LucideIcons.circleX : LucideIcons.circleCheck,
              size: AppDimensions.iconSm, color: colour),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              _refusal ??
                  'Issued for this patient, in date, screened, and compatible.',
              style: context.text.bodySmall.copyWith(color: colour, fontWeight: FontWeight.w600),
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
                  style: context.text.bodySmall,
                ),
              const SizedBox(height: AppSpacing.md),
              ScanField(
                key: const Key('tx-scan-wristband'),
                label: 'Patient wristband',
                helperText: 'Scan the band, or type the patient or national id',
                confirmation: _wristbandConfirmed == null
                    ? null
                    : 'Wristband matches $_wristbandConfirmed',
                onSubmitted: _scanWristband,
              ),
              const SizedBox(height: AppSpacing.smPlus),
              if (_issued.isNotEmpty)
                ScanField(
                  key: const Key('tx-scan-unit'),
                  label: 'Unit',
                  helperText: 'Scan the bag, or pick it below',
                  onSubmitted: _scanUnit,
                ),
              if (_issued.isNotEmpty) const SizedBox(height: AppSpacing.smPlus),
              _unitPicker(),
              const SizedBox(height: AppSpacing.sm),
              for (var i = 0; i < _checks.length; i++)
                CheckboxListTile(
                  key: Key('tx-check-$i'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(_checks[i], style: context.text.body),
                  value: _checked[i],
                  onChanged: (v) => setState(() => _checked[i] = v ?? false),
                ),
              const SizedBox(height: AppSpacing.sm),
              WitnessBadgeCheck(
                key: const Key('tx-witness'),
                orderId: widget.order.id,
                purpose: 'transfusion',
                required: true,
                label: "Second nurse's check",
                onChanged: (w) => setState(() => _witness = w),
              ),
              const SizedBox(height: AppSpacing.lg),
              _vitals.fields(context, 'Baseline vitals'),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _notes,
                decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder(), isDense: true),
              ),
              _errorText(context, _error),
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
    // Measured, not written in from the unit's nominal volume.
    _volume = TextEditingController();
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
        width: AppDimensions.dialogMedium,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Running $minutes min${over ? ' - over the ${widget.maxMinutes}-minute limit' : ''}',
                style: context.text.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: over ? context.colors.dangerStrong : context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              CheckboxListTile(
                key: const Key('tx-reaction-signs'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  'Signs of a reaction (fever, rigors, rash, breathlessness, pain, falling BP)',
                  style: context.text.body,
                ),
                value: _reaction,
                onChanged: (v) => setState(() => _reaction = v ?? false),
              ),
              if (!_reaction) ...[
                if (widget.completion) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    key: const Key('tx-volume'),
                    controller: _volume,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    decoration: InputDecoration(
                      labelText: 'Volume given *',
                      helperText: widget.order.fluidProfile?.blood?.volumeMlPerUnit == null
                          ? null
                          : 'The unit holds about ${_fmt(widget.order.fluidProfile!.blood!.volumeMlPerUnit!)} mL',
                      suffixText: 'mL',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                _vitals.fields(context, widget.completion ? 'Completion vitals' : 'Vitals at 15 minutes'),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder(), isDense: true),
                ),
              ],
              _errorText(context, _error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          style: _reaction ? AppButtonStyles.destructive(context) : null,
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
  // What was done, said by whoever did it: a sentence written in claimed a
  // doctor was told and samples sent whether or not they were.
  final _actions = TextEditingController();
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
    } else if (_actions.text.trim().isEmpty) {
      error = 'Say what was done: unit stopped, line kept open, doctor informed, unit and samples sent.';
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
              Text(
                'Stop the unit now. Keep the line open with 0.9% saline and call the doctor.',
                style: context.text.body.copyWith(fontWeight: FontWeight.bold, color: context.colors.dangerStrong),
              ),
              const SizedBox(height: AppSpacing.md),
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
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _symptoms,
                decoration: const InputDecoration(labelText: 'Signs and symptoms', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('tx-reaction-actions'),
                controller: _actions,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Actions taken *',
                  hintText: 'Unit stopped; line kept open with 0.9% saline; doctor informed; unit and samples sent',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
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
              const SizedBox(height: AppSpacing.md),
              _vitals.fields(context, 'Vitals now'),
              _errorText(context, _error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          style: AppButtonStyles.destructive(context),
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

  /// The second nurse's badge-and-PIN check, when ward policy asked for one.
  final String? witnessAttestationId;

  const AlbuminStart(this.lotNumber, this.witnessId, {this.witnessAttestationId});
}

/// Starts albumin: its batch, required, and - by ward policy - a second
/// nurse, who checks with their badge and PIN.
class AlbuminStartDialog extends StatefulWidget {
  final MedicationOrder order;

  const AlbuminStartDialog({super.key, required this.order});

  @override
  State<AlbuminStartDialog> createState() => _AlbuminStartDialogState();
}

class _AlbuminStartDialogState extends State<AlbuminStartDialog> {
  final _lot = TextEditingController();
  WitnessAttestation? _witness;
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
    Navigator.of(context).pop(AlbuminStart(lot, _witness?.witnessId, witnessAttestationId: _witness?.id));
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final minutes = order.fluidProfile?.bolusDurationMinutes;
    return AlertDialog(
      scrollable: true,
      title: Text('Start ${order.medicationName}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Give ${order.dose} ${order.unit}${minutes != null ? ' over $minutes min' : ''}.',
              style: context.text.body,
            ),
            const SizedBox(height: AppSpacing.md),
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
            const SizedBox(height: AppSpacing.md),
            WitnessBadgeCheck(
              key: const Key('albumin-witness'),
              orderId: widget.order.id,
              label: 'Second nurse (if ward policy asks)',
              onChanged: (w) => setState(() => _witness = w),
            ),
            _errorText(context, _error),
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
