import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../encounter_detail_shared.dart';
import '../disposition/encounter_discharge_card.dart';

/// The discharge card as the Overview shows it: under its own heading.
///
/// The card itself is shared with the disposition tab, which supplies its own
/// framing — so the heading lives here rather than inside the card.
Widget buildEncounterDischargeSummaryCard(
  BuildContext context,
  ClinicalService encounter,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      buildEncounterSectionHeader(
        context,
        title: 'Discharge & Disposition Summary',
        icon: LucideIcons.doorOpen,
        color: const Color(0xFF10B981),
      ),
      const SizedBox(height: 12),
      buildEncounterDischargeCard(context, encounter),
    ],
  );
}
