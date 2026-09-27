import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../data/models/patient.dart';
import '../../data/models/patient_allergy.dart';
import '../../data/services/legacy_allergy_parser.dart';

/// The allergy state of a patient at a glance, wherever the patient is
/// named (docs/allergy-design.md). Drawn from the patient row alone - the
/// status, the high-risk flag and the summary the database keeps - so it
/// works on any list without loading the allergy rows.
///
/// - not recorded: amber outline, "Allergies not recorded"
/// - NKDA: green
/// - allergies: red when any is high risk, amber otherwise; the first two
///   named, then "+n"; a "?" while any is unverified
class AllergyBannerChip extends StatelessWidget {
  final Patient patient;
  final VoidCallback? onTap;

  /// For tight rows: the icon and the first allergy only.
  final bool compact;

  const AllergyBannerChip({super.key, required this.patient, this.onTap, this.compact = false});

  /// The entries of a summary, without its [unverified]/[intolerance] tags
  /// and without NKDA.
  static List<String> entriesOf(String? summary) => [
        for (final raw in (summary ?? '').split(LegacyAllergyParser.entrySplit))
          if (raw.trim().isNotEmpty && !LegacyAllergyParser.isNegative(raw))
            raw.replaceAll(RegExp(r'\s*\[[^\]]*\]'), '').replaceAll(RegExp(r'\s*\([^)]*\)$'), '').trim(),
      ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final summary = patient.allergies;
    final entries = entriesOf(summary);
    final unverified = (summary ?? '').contains('[unverified]');
    final status = entries.isEmpty && patient.allergyStatus == PatientAllergyStatus.hasAllergies
        ? PatientAllergyStatus.unknown
        : patient.allergyStatus;

    late final Color color;
    late final IconData icon;
    late final String label;
    var filled = false;
    switch (status) {
      case PatientAllergyStatus.unknown:
        color = const Color(0xFFD97706);
        icon = LucideIcons.circleHelp;
        label = compact ? 'Allergies ?' : 'Allergies not recorded';
      case PatientAllergyStatus.nkda:
        color = const Color(0xFF059669);
        icon = LucideIcons.shieldCheck;
        label = entries.isEmpty ? 'NKDA' : 'NKDA · ${entries.first}${entries.length > 1 ? ' +${entries.length - 1}' : ''}';
      case PatientAllergyStatus.hasAllergies:
        color = patient.allergyHighRisk ? const Color(0xFFDC2626) : const Color(0xFFD97706);
        filled = patient.allergyHighRisk;
        icon = LucideIcons.shieldAlert;
        final shown = entries.take(compact ? 1 : 2).join(', ');
        final more = entries.length - (compact ? 1 : 2);
        label = '${compact ? '' : 'Allergy: '}$shown${more > 0 ? ' +$more' : ''}';
    }

    final chip = Container(
      key: const Key('allergy-banner-chip'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: filled ? 1 : 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: filled ? Colors.white : color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: filled ? Colors.white : color,
              ),
            ),
          ),
          if (unverified) ...[
            const SizedBox(width: 3),
            Text(
              '?',
              key: const Key('allergy-banner-unverified'),
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: filled ? Colors.white : color),
            ),
          ],
        ],
      ),
    );

    final tip = switch (status) {
      PatientAllergyStatus.unknown => 'Allergy status not recorded. Ask before prescribing.',
      _ => [
          summary ?? status.displayName,
          if (unverified) 'Entries marked unverified have not been confirmed.',
          if (patient.allergyReviewedAt == null) 'Never reviewed with the patient.',
        ].join('\n'),
    };
    return Tooltip(
      message: tip,
      child: onTap == null
          ? chip
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(onTap: onTap, child: chip),
            ),
    );
  }
}
