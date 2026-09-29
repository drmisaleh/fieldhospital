import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../encounter_arrival_info_dialog.dart';
import '../../../../../../app/theme/app_theme.dart';

/// Arrival facts as a card of their own: referral source, mode of arrival,
/// mobility, and whether anyone came with the patient.
///
/// Superseded on the overview by the metadata strip, which says the same
/// things in one line. Kept because the card is the only presentation that
/// shows all four when they are all filled in.

Widget buildEncounterArrivalInfoCard(
  BuildContext context,
  ClinicalService encounter,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final referral = encounter.referralSource;
  final mode = encounter.arrivalMode;
  final mobility = encounter.arrivalMobility;
  final accompanied = encounter.accompaniedBy;

  final hasInfo =
      (referral != null && referral.isNotEmpty) ||
      (mode != null && mode.isNotEmpty) ||
      (mobility != null && mobility.isNotEmpty) ||
      (accompanied != null && accompanied.isNotEmpty);

  return InkWell(
    onTap: () => showEncounterEditArrivalInfoDialog(context, encounter),
    borderRadius: BorderRadius.circular(16),
    child: Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppTheme.actionBright.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              LucideIcons.truck,
              size: 16,
              color: AppTheme.actionBright,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'Arrival:',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12,
              color: isDark
                  ? const Color(0xFFF1F5F9)
                  : const Color(0xFF1E293B),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: hasInfo
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      children: [
                        if (referral != null && referral.isNotEmpty) ...[
                          _buildArrivalChip(
                            context,
                            LucideIcons.mapPin,
                            'Referral',
                            referral,
                            const Color(0xFF3B82F6),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (mode != null && mode.isNotEmpty) ...[
                          _buildArrivalChip(
                            context,
                            LucideIcons.ambulance,
                            'Mode',
                            mode,
                            const Color(0xFF0D9488),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (mobility != null && mobility.isNotEmpty) ...[
                          _buildArrivalChip(
                            context,
                            LucideIcons.userCheck,
                            'Mobility',
                            mobility,
                            const Color(0xFF8B5CF6),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (accompanied != null &&
                            accompanied.isNotEmpty) ...[
                          _buildArrivalChip(
                            context,
                            LucideIcons.users,
                            'Accompanied',
                            accompanied,
                            const Color(0xFFE11D48),
                          ),
                        ],
                      ],
                    ),
                  )
                : Text(
                    'No arrival data logged — Click to specify',
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
          ),
          const SizedBox(width: 8),
          Icon(
            LucideIcons.pencil,
            size: 14,
            color: isDark ? Colors.grey[400] : Colors.grey[600],
          ),
        ],
      ),
    ),
  );
}

Widget _buildArrivalChip(
  BuildContext context,
  IconData icon,
  String label,
  String value,
  Color color,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: isDark ? 0.18 : 0.08),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 4),
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[400] : Colors.grey[600],
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : Colors.grey[900],
            ),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
          ),
        ),
      ],
    ),
  );
}

