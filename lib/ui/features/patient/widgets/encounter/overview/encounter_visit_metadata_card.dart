import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../design_system/design_system.dart';
import '../encounter_detail_shared.dart';
import '../encounter_arrival_info_dialog.dart';
import '../encounter_attending_line.dart';

/// The one-line strip of things that are true of the whole visit: when it
/// started, what the patient is allergic to, how they arrived.
///
/// Allergies sit here rather than only in the clinical status band because this
/// strip stays put whatever else the clinician rearranges around it.

Widget buildEncounterVisitMetadataCard(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  bool canEdit,
) {
  final colors = context.colors;
  final accentColor = encounterAccentColor(encounter);

  final arrivalSummary = [
    if (encounter.referralSource != null &&
        encounter.referralSource!.isNotEmpty)
      encounter.referralSource,
    if (encounter.arrivalMode != null && encounter.arrivalMode!.isNotEmpty)
      encounter.arrivalMode,
    if (encounter.arrivalMobility != null &&
        encounter.arrivalMobility!.isNotEmpty)
      encounter.arrivalMobility,
    if (encounter.accompaniedBy != null &&
        encounter.accompaniedBy!.isNotEmpty)
      encounter.accompaniedBy,
  ].join(' • ');

  final separator = Text('•', style: TextStyle(color: colors.textFaint));

  return AppCard(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.lg,
      vertical: AppSpacing.smPlus,
    ),
    child: Row(
      children: [
        Icon(LucideIcons.info, size: AppDimensions.iconSm, color: accentColor),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Visit: ${DateFormat('MMM dd, yyyy • HH:mm').format(encounter.admissionDateTime ?? encounter.timestamp)}',
                style: AppTypography.label.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                ),
              ),
              separator,
              // No allergy chip here: the header carries it on every tab,
              // and the clinical status card above asks for a missing record.
              EncounterAttendingLine(encounter: encounter),
              if (arrivalSummary.isNotEmpty) ...[
                separator,
                Text(
                  'Arrival: $arrivalSummary',
                  style: context.text.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (canEdit && encounter.type == ServiceType.er)
          IconButton(
            icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconXs),
            tooltip: 'Edit Arrival Information',
            onPressed: () => showEncounterEditArrivalInfoDialog(context, encounter),
          ),
      ],
    ),
  );
}
