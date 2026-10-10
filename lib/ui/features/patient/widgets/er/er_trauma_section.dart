import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/trauma_orders.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../trauma/injury_save.dart';
import '../trauma/primary_survey_card.dart';

/// The ER Trauma section: a summary of the resuscitation beside the
/// trauma assessment. The primary surveys (recorded, timed, repeatable,
/// with the tourniquet clock), the injuries (edited in the injury map,
/// saved as records), and where the trauma orders stand - TXA, tetanus,
/// blood - which are placed from the STAT orders. Nothing here is saved by
/// a button of its own: each record saves as it is made.
class ErTraumaSection extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  /// The visit's orders, which the trauma orders are read from.
  final List<ClinicalAction> actions;

  const ErTraumaSection({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
    this.actions = const [],
  });

  @override
  State<ErTraumaSection> createState() => _ErTraumaSectionState();
}

class _ErTraumaSectionState extends State<ErTraumaSection> {
  late List<AnatomicalInjury> _injuries;

  @override
  void initState() {
    super.initState();
    _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
  }

  @override
  void didUpdateWidget(covariant ErTraumaSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The encounter row carries the list kept from the injury rows; a
    // change made elsewhere arrives with it.
    if (oldWidget.encounter.id != widget.encounter.id ||
        oldWidget.encounter.anatomicalInjuries !=
            widget.encounter.anatomicalInjuries) {
      _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
    }
  }

  Future<void> _edit() async {
    final saved = await editEncounterInjuries(
      context,
      encounterId: widget.encounter.id,
      injuries: _injuries,
    );
    if (saved != null && mounted) {
      setState(() => _injuries = saved);
      AppToast.success('Injuries saved', '${saved.length} on the chart');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final standings = traumaOrderStandings(widget.actions);
    final mayEdit = widget.canEdit && !widget.encounter.isClosed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrimarySurveyCard(encounter: widget.encounter, canEdit: widget.canEdit),
        const SizedBox(height: AppSpacing.lg),
        AppCard(
          key: const Key('er-trauma-injuries'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeader(
                title: 'Injuries (${_injuries.length})',
                subtitle: _injuries.isEmpty
                    ? 'None recorded on this visit yet.'
                    : 'Where the patient is injured, and what was found',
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
                    for (final inj in _injuries)
                      AppBadge(
                        label: inj.label,
                        color: colors.dangerStrong,
                        icon: LucideIcons.triangleAlert,
                      ),
                  ],
                ),
              ],
              if (mayEdit) ...[
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    key: const Key('er-trauma-edit-injuries'),
                    onPressed: _edit,
                    icon: const Icon(
                      LucideIcons.crosshair,
                      size: AppDimensions.iconSm,
                    ),
                    label: const Text('Edit injuries'),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Text('Trauma orders', style: context.text.label),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                key: const Key('er-trauma-orders'),
                spacing: AppSpacing.xsPlus,
                runSpacing: AppSpacing.xsPlus,
                children: [
                  for (final order in TraumaOrder.values)
                    _orderBadge(context, order, standings[order]),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Placed from the STAT orders; given on the MAR.',
                style: context.text.caption,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _orderBadge(
    BuildContext context,
    TraumaOrder order,
    ActionStanding? standing,
  ) {
    final colors = context.colors;
    return switch (standing) {
      null => AppBadge.neutral(context, '${order.label}: not ordered'),
      ActionStanding.done => AppBadge(
        key: ValueKey('trauma-order-${order.name}-done'),
        label: '${order.label}: given',
        color: colors.successStrong,
        icon: LucideIcons.check,
      ),
      _ => AppBadge(
        key: ValueKey('trauma-order-${order.name}-ordered'),
        label: '${order.label}: ordered',
        color: colors.warningStrong,
        icon: LucideIcons.clock,
      ),
    };
  }
}
