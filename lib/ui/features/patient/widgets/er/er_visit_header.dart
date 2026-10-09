import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/er_board.dart';
import '../../../../design_system/design_system.dart';

/// What an ER visit adds to the chart's header (EncounterAppBarTitle), beside
/// the patient's status and bed: how long the patient has been in the ER,
/// and the mass-casualty tag. Triage, allergies, the consulting teams and the
/// modules are the header's own, as on an admission's chart.
///
/// [now] is when the time in the ER is measured to.
List<Widget> erVisitBadges(
  BuildContext context,
  ClinicalService encounter,
  DateTime now,
) {
  final colors = context.colors;
  final stay = ErBoard.stay(encounter, now);
  // ErBoard's bands, as the board's cards show them.
  final stayColor = switch (ErBoard.stayBand(stay)) {
    ErStayBand.overLimit => colors.danger,
    ErStayBand.long => colors.warning,
    ErStayBand.short => colors.success,
  };
  final tag = encounter.casualtyTag?.trim();

  return [
    AppBadge(
      key: const Key('er-stay-badge'),
      label: 'In ER ${ErBoard.formatStay(stay)}',
      color: stayColor,
      icon: LucideIcons.clock,
      outlined: true,
    ),
    if (tag != null && tag.isNotEmpty)
      AppBadge(
        key: const Key('er-casualty-tag'),
        label: 'Tag $tag',
        color: colors.dangerStrong,
        icon: LucideIcons.tag,
        outlined: true,
      ),
  ];
}
