import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../encounter_detail_shared.dart';
import '../encounter_arrival_info_dialog.dart';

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
  final isDark = Theme.of(context).brightness == Brightness.dark;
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

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Row(
      children: [
        Icon(LucideIcons.info, size: 16, color: accentColor),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Visit: ${DateFormat('MMM dd, yyyy • HH:mm').format(encounter.admissionDateTime ?? encounter.timestamp)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                '•',
                style: TextStyle(
                  color: isDark ? Colors.grey[600] : Colors.grey[400],
                ),
              ),
              Text(
                'Allergies: ${patient.allergiesDisplay}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: patient.hasKnownAllergies
                      ? FontWeight.bold
                      : FontWeight.normal,
                  color: patient.hasKnownAllergies
                      ? const Color(0xFFEF4444)
                      : (isDark ? Colors.grey[300] : Colors.grey[700]),
                ),
              ),
              if (arrivalSummary.isNotEmpty) ...[
                Text(
                  '•',
                  style: TextStyle(
                    color: isDark ? Colors.grey[600] : Colors.grey[400],
                  ),
                ),
                Text(
                  'Arrival: $arrivalSummary',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[300] : Colors.grey[700],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (canEdit && encounter.type == ServiceType.er)
          IconButton(
            icon: const Icon(LucideIcons.pencil, size: 14),
            tooltip: 'Edit Arrival Information',
            onPressed: () => showEncounterEditArrivalInfoDialog(context, encounter),
          ),
      ],
    ),
  );
}
