import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/trauma_orders.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../trauma/injury_list_card.dart';
import '../trauma/primary_survey_card.dart';

/// The ER Trauma section: a summary of the resuscitation beside the
/// trauma assessment. The primary surveys (recorded, timed, repeatable,
/// with the tourniquet clock), the injuries (edited in the injury map,
/// saved as records), and where the trauma orders stand - TXA, tetanus,
/// blood - which are placed from the STAT orders. Nothing here is saved by
/// a button of its own: each record saves as it is made.
class ErTraumaSection extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final standings = traumaOrderStandings(actions);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrimarySurveyCard(encounter: encounter, canEdit: canEdit),
        const SizedBox(height: AppSpacing.lg),
        InjuryListCard(
          key: const Key('er-trauma-injuries'),
          encounter: encounter,
          canEdit: canEdit,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
